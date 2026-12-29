//! The whole path, against a real Ente server started for the test.
//!
//! Needs Go, and downloads Postgres on first use:
//! `cargo test --no-default-features --test server -- --ignored`

use std::{cell::Cell, io::Cursor, path::Path, sync::Arc};

use ente_core::{Session, crypto::Key};
use ente_photos::{
    ml_commit::{Indexed, IndexedFace, Upload, commit},
    ml_store::MlStore,
};
use ente_test_support::{
    Museum, TestResult,
    account_fixture::{TestAccount, create_account},
    photos_fixture::{create_album, upload_file},
};
use people_game::{
    account::{Login, NextStep},
    engine::{Applied, Change, Engine, Target},
    error::{AppError, ErrorKind},
};

const FACE_VALUES: usize = 192;
const CLIP_VALUES: usize = 512;
const SERVER_ATTEMPTS: usize = 4;
/// Somebody who looks a little like person 0.
const LIKE_ANN: usize = 5;

fn jpeg() -> Vec<u8> {
    let mut bytes = Vec::new();
    image::RgbImage::from_fn(800, 600, |x, y| {
        image::Rgb([(x % 256) as u8, (y % 256) as u8, 90])
    })
    .write_to(&mut Cursor::new(&mut bytes), image::ImageFormat::Jpeg)
    .unwrap();
    bytes
}

/// A unit vector for somebody's face; `wobble` makes photos differ slightly.
fn face_of(person: usize, wobble: f32) -> Vec<f32> {
    let mut values = vec![0.0; FACE_VALUES];
    values[person] = (1.0 - wobble * wobble).sqrt();
    values[100 + person] = wobble;
    if person == LIKE_ANN {
        // Close to person 0, though not close enough to share a group.
        values[person] *= 0.8;
        values[0] = 0.6 * (1.0 - wobble * wobble).sqrt();
    }
    values
}

/// Uploads a picture together with the face data an Ente app would have made.
async fn add_photo(
    session: &Session,
    store: &MlStore,
    album: i64,
    album_key: &Key,
    title: &str,
    people: &[usize],
) -> TestResult<i64> {
    let (id, key) = upload_file(session, album, album_key, &jpeg(), title, None).await?;
    let faces = people
        .iter()
        .enumerate()
        .map(|(at, person)| {
            let left = 0.1 + 0.4 * at as f32;
            IndexedFace {
                face_id: format!("{id}_{at}_{person}_0_0"),
                box_xyxy: [left, 0.2, left + 0.25, 0.6],
                landmarks: vec![
                    [left + 0.05, 0.3],
                    [left + 0.2, 0.3],
                    [left + 0.12, 0.4],
                    [left + 0.07, 0.5],
                    [left + 0.18, 0.5],
                ],
                score: 0.95,
                blur: 200.0,
                embedding: face_of(*person, 0.02 * (id % 5) as f32),
            }
        })
        .collect();
    let mut clip = vec![0.0; CLIP_VALUES];
    clip[0] = 1.0;
    let indexed = Indexed {
        file_id: id,
        width: 800,
        height: 600,
        faces: Some(faces),
        clip: Some(clip),
    };
    let upload = Upload {
        key: &key,
        existing: None,
        client: "test",
        flags: 0,
    };
    commit(session, store, &indexed, &upload).await?;
    Ok(id)
}

/// Logs in the way the app does, with the password.
async fn device(endpoint: &str, account: &TestAccount, home: &Path) -> TestResult<Arc<Engine>> {
    let (mut login, step) = Login::start(endpoint, &account.email).await?;
    assert_eq!(step, NextStep::Password);
    let wrong: AppError = login.submit_password("not it").await.unwrap_err().into();
    assert_eq!(wrong.kind, ErrorKind::WrongPassword);
    let NextStep::Done { account } = login.submit_password(&account.password).await? else {
        panic!("the account has no second factor");
    };
    Ok(Engine::open(
        &account,
        &home.join("data"),
        &home.join("cache"),
    )?)
}

fn change(target: Target, groups: &[&str]) -> Change {
    Change {
        target,
        group_ids: groups.iter().map(|id| (*id).to_owned()).collect(),
    }
}

/// Runs a test against its own server. Postgres gets only five seconds to set itself
/// up, which a busy machine may not manage at first. So a server that does not come up
/// is started again; a test that has begun never is.
fn with_server(test: impl AsyncFn(String) -> TestResult) -> TestResult {
    let mut attempts = 0;
    loop {
        attempts += 1;
        let begun = Cell::new(false);
        let result = Museum::run_async(|endpoint| {
            begun.set(true);
            test(endpoint)
        });
        match result {
            Err(error) if !begun.get() && attempts < SERVER_ATTEMPTS => {
                eprintln!("the server did not start, trying again: {error}");
            }
            result => return result,
        }
    }
}

#[test]
#[ignore = "starts an Ente server"]
fn sorting_faces_end_to_end() -> TestResult {
    with_server(async |endpoint| {
        let account = create_account(&endpoint, "game").await?;
        let session = account.session(&endpoint, "test")?;
        let home = tempfile::tempdir()?;
        let store = MlStore::open(home.path().join("fixture.db"))?;
        let (album, key) = create_album(&session, "Beach").await?;
        let mut both = 0;
        // Person 0 is in four pictures, 1 in three, 2 in two and 3 in one.
        for (at, people) in [&[0, 1][..], &[0, 1], &[0, 2], &[0], &[1, 2], &[3]]
            .iter()
            .enumerate()
        {
            let id = add_photo(&session, &store, album, &key, &format!("{at}.jpg"), people).await?;
            if at == 0 {
                both = id;
            }
        }

        let phone = device(&endpoint, &account, &home.path().join("phone")).await?;
        let refused: AppError = phone.sync(|_, _, _| {}).await.unwrap_err().into();
        assert_eq!(refused.kind, ErrorKind::ConsentRequired);
        phone.give_consent().await?;
        phone.sync(|_, _, _| {}).await?;

        let mut groups = phone.groups(1)?;
        groups.sort_by_key(|group| std::cmp::Reverse(group.photos));
        let sizes: Vec<usize> = groups.iter().map(|group| group.photos).collect();
        assert_eq!(sizes, [4, 3, 2, 1]);
        assert_eq!(phone.groups(2)?.len(), 3);
        let ids: Vec<&str> = groups.iter().map(|group| group.id.as_str()).collect();

        let status = phone.status()?;
        assert_eq!(status.files, 6);
        assert_eq!(status.files_with_face_data, 6);
        assert_eq!(status.files_missing_face_data, 0);
        assert_eq!(status.unsorted_groups, 4);

        // One group circles one face per picture, merged groups circle both.
        let photos = phone.group_photos(&[ids[0].into()])?;
        assert_eq!(photos.len(), 4);
        assert!(photos.iter().all(|photo| photo.faces.len() == 1));
        assert_eq!(photos[0].file.albums, ["Beach"]);
        let merged = phone.group_photos(&[ids[0].into(), ids[1].into()])?;
        let shared = merged.iter().find(|photo| photo.file.id == both).unwrap();
        assert_eq!(shared.faces.len(), 2);

        // The fixture's thumbnail is not a picture, so this uses the original.
        assert!(phone.group_face(ids[0], true).await.is_err());
        let face = phone.group_face(ids[0], false).await?;
        assert!(image::open(face)?.width() > 0);
        let photo = image::open(phone.photo(both).await?)?;
        assert_eq!((photo.width(), photo.height()), (800, 600));

        // A second device, synced before the first one saves anything.
        let tablet = device(&endpoint, &account, &home.path().join("tablet")).await?;
        tablet.sync(|_, _, _| {}).await?;
        assert_eq!(tablet.groups(1)?.len(), 4);
        assert_eq!(
            phone.people(&[])?.len(),
            0,
            "nothing is sent before the review"
        );

        let ann = Target::NewPerson {
            name: "Ann ".into(),
        };
        let first = change(ann, &ids[..1]);
        assert_eq!(phone.apply(&first).await?, Applied::Saved);
        assert_eq!(phone.apply(&first).await?, Applied::AlreadySorted);
        assert_eq!(
            phone.apply(&change(Target::Ignore, &ids[3..])).await?,
            Applied::Saved
        );

        let people = phone.people(&[])?;
        assert_eq!(people.len(), 1);
        assert_eq!((people[0].name.as_str(), people[0].photos), ("Ann", 4));
        assert_eq!(phone.status()?.ignored, 1);
        assert!(phone.person_face(&people[0].id).await?.exists());
        assert_eq!(phone.groups(1)?.len(), 2);

        // The tablet finds out while saving: it adds to the same person, and
        // cannot sort faces again that the phone has already sorted.
        let mut stale = tablet.groups(1)?;
        stale.sort_by_key(|group| std::cmp::Reverse(group.photos));
        let stale: Vec<String> = stale.into_iter().map(|group| group.id).collect();
        let ann = Target::ExistingPerson {
            id: people[0].id.clone(),
        };
        assert_eq!(
            tablet.apply(&change(ann.clone(), &[&stale[0]])).await?,
            Applied::AlreadySorted
        );
        assert_eq!(
            tablet.apply(&change(ann, &[&stale[1]])).await?,
            Applied::Saved
        );

        phone.sync(|_, _, _| {}).await?;
        assert_eq!(phone.people(&[])?[0].photos, 5);
        assert_eq!(phone.groups(1)?.len(), 1);

        // Somebody who looks a little like Ann, and Bob, who does not. Bob is in
        // more pictures than the others together.
        let mut added = Vec::new();
        for (at, person) in [
            (0, LIKE_ANN),
            (1, 6),
            (2, 6),
            (3, 6),
            (4, 6),
            (5, 6),
            (6, 6),
        ] {
            let title = format!("later {at}.jpg");
            let id = add_photo(&session, &store, album, &key, &title, &[person]).await?;
            added.push(id);
        }
        phone.sync(|_, _, _| {}).await?;
        let groups = phone.groups(1)?;
        let group_of = |id: i64| -> TestResult<String> {
            for group in &groups {
                let photos = phone.group_photos(std::slice::from_ref(&group.id))?;
                if photos.iter().any(|photo| photo.file.id == id) {
                    return Ok(group.id.clone());
                }
            }
            panic!("no group has file {id}")
        };
        let (like_ann, bob) = (group_of(added[0])?, group_of(added[1])?);
        let named = Target::NewPerson { name: "Bob".into() };
        assert_eq!(phone.apply(&change(named, &[&bob])).await?, Applied::Saved);
        let order = |like: &[String]| -> TestResult<Vec<String>> {
            Ok(phone.people(like)?.into_iter().map(|p| p.name).collect())
        };
        assert_eq!(order(&[])?, ["Bob", "Ann"]);
        assert_eq!(order(std::slice::from_ref(&like_ann))?, ["Ann", "Bob"]);
        // It is among the first faces.
        let deck = phone.groups(1)?;
        assert!(deck.iter().take(4).any(|group| group.id == like_ann));
        assert!(phone.groups(100)?.is_empty());
        // A device that only knows Ann and Bob from the server agrees.
        let laptop = device(&endpoint, &account, &home.path().join("laptop")).await?;
        laptop.sync(|_, _, _| {}).await?;
        let same = laptop.groups(1)?.into_iter().find(|group| {
            laptop
                .group_photos(std::slice::from_ref(&group.id))
                .is_ok_and(|photos| photos.iter().any(|photo| photo.file.id == added[0]))
        });
        let names: Vec<String> = laptop
            .people(&[same.unwrap().id])?
            .into_iter()
            .map(|person| person.name)
            .collect();
        assert_eq!(names, ["Ann", "Bob"]);
        phone.apply(&change(Target::Ignore, &[&like_ann])).await?;

        // Clearing the caches loses nothing that is on the server.
        phone.regroup().await?;
        assert_eq!(phone.groups(1)?.len(), 1);
        phone.clear_pictures()?;
        phone.reset_face_data().await?;
        assert_eq!(phone.groups(1)?.len(), 0);
        phone.sync(|_, _, _| {}).await?;
        assert_eq!(phone.groups(1)?.len(), 1);
        let photos: Vec<usize> = phone.people(&[])?.iter().map(|p| p.photos).collect();
        assert_eq!(photos, [6, 5]);

        phone.logout().await?;
        assert!(
            !home
                .path()
                .join("phone/data/accounts")
                .join(account.user_id.to_string())
                .exists()
        );
        let expired: AppError = phone.consent().await.unwrap_err().into();
        assert_eq!(expired.kind, ErrorKind::SessionExpired);
        Ok(())
    })
}

#[test]
#[ignore = "starts an Ente server"]
fn favourites_end_to_end() -> TestResult {
    with_server(async |endpoint| {
        let account = create_account(&endpoint, "stars").await?;
        let session = account.session(&endpoint, "test")?;
        let home = tempfile::tempdir()?;
        let store = MlStore::open(home.path().join("fixture.db"))?;
        let (album, key) = create_album(&session, "Beach").await?;
        let first = add_photo(&session, &store, album, &key, "1.jpg", &[0]).await?;
        let second = add_photo(&session, &store, album, &key, "2.jpg", &[0]).await?;

        let phone = device(&endpoint, &account, &home.path().join("phone")).await?;
        let tablet = device(&endpoint, &account, &home.path().join("tablet")).await?;
        phone.give_consent().await?;
        for device in [&phone, &tablet] {
            device.sync(|_, _, _| {}).await?;
        }
        // The favourites and the albums of both pictures, as a device sees them.
        let seen = |device: &Engine| -> TestResult<Vec<(i64, bool, Vec<String>)>> {
            let group = device.groups(1)?.remove(0);
            let mut photos: Vec<_> = device
                .group_photos(&[group.id])?
                .into_iter()
                .inspect(|photo| assert!(photo.file.owned))
                .map(|photo| (photo.file.id, photo.file.favourite, photo.file.albums))
                .collect();
            photos.sort();
            Ok(photos)
        };
        let beach = || vec!["Beach".to_owned()];
        let none = vec![(first, false, beach()), (second, false, beach())];
        assert_eq!(seen(&phone)?, none);

        // The first one makes the album. The tablet, which has not heard of that,
        // uses the same one.
        assert_eq!(phone.set_favourite(first, true).await?, Applied::Saved);
        assert_eq!(
            phone.set_favourite(first, true).await?,
            Applied::AlreadySorted
        );
        assert_eq!(tablet.set_favourite(second, true).await?, Applied::Saved);
        phone.sync(|_, _, _| {}).await?;
        let both = vec![(first, true, beach()), (second, true, beach())];
        assert_eq!(seen(&phone)?, both);
        assert_eq!(seen(&tablet)?, both);
        let special = |remote: &ente_collections::client::Collection| remote.kind == "favorites";
        let albums = ente_collections::client::diff(&session, 0).await?;
        assert_eq!(albums.collections.iter().filter(|a| special(a)).count(), 1);

        // Out again. The picture stays in its album.
        assert_eq!(tablet.set_favourite(first, false).await?, Applied::Saved);
        assert_eq!(
            phone.set_favourite(first, false).await?,
            Applied::AlreadySorted
        );
        let one = vec![(first, false, beach()), (second, true, beach())];
        assert_eq!(seen(&phone)?, one);

        // A picture that is a favourite and nothing else must not get lost.
        let favourites = albums.collections.iter().find(|a| special(a)).unwrap();
        let favourites_key = favourites.open_key(&session)?;
        let only = add_photo(
            &session,
            &store,
            favourites.id,
            &favourites_key,
            "3.jpg",
            &[0],
        )
        .await?;
        phone.sync(|_, _, _| {}).await?;
        assert_eq!(phone.set_favourite(only, false).await?, Applied::Saved);
        tablet.sync(|_, _, _| {}).await?;
        for device in [&phone, &tablet] {
            let now = (only, false, vec!["Uncategorized".to_owned()]);
            assert!(seen(device)?.contains(&now));
        }
        Ok(())
    })
}

/// Finds faces with Ente's real models. Set `GAME_TEST_PICTURE` to a JPEG in
/// which faces are easy to see.
#[test]
#[ignore = "starts an Ente server and downloads the recognition models"]
fn recognising_faces_on_the_device() -> TestResult {
    let Ok(picture) = std::env::var("GAME_TEST_PICTURE") else {
        return Err("GAME_TEST_PICTURE is not set".into());
    };
    let picture = std::fs::read(picture)?;
    with_server(async |endpoint| {
        let account = create_account(&endpoint, "index").await?;
        let session = account.session(&endpoint, "test")?;
        let home = tempfile::tempdir()?;
        let (album, key) = create_album(&session, "Beach").await?;
        for title in ["1.jpg", "2.jpg"] {
            upload_file(&session, album, &key, &picture, title, None).await?;
        }
        let phone = device(&endpoint, &account, home.path()).await?;
        phone.give_consent().await?;
        phone.sync(|_, _, _| {}).await?;
        assert_eq!(phone.status()?.files_missing_face_data, 2);
        assert!(phone.groups(1)?.is_empty());

        assert_eq!(phone.index(|_| {}).await?, 2);
        phone.sync(|_, _, _| {}).await?;
        let status = phone.status()?;
        assert_eq!((status.files_with_face_data, status.files_failed), (2, 0));
        assert!(status.models_ready);

        // The same picture twice: every face is in both, and forms a group.
        let groups = phone.groups(2)?;
        println!("{} people found twice", groups.len());
        assert!(!groups.is_empty());
        for photo in phone.group_photos(&[groups[0].id.clone()])? {
            println!("{:?}", photo.faces);
            assert_eq!(photo.faces.len(), 1);
        }
        assert!(phone.group_face(&groups[0].id, false).await?.exists());

        // Another device gets the result without doing the work again.
        let tablet = device(&endpoint, &account, &home.path().join("tablet")).await?;
        tablet.sync(|_, _, _| {}).await?;
        assert_eq!(tablet.status()?.files_missing_face_data, 0);
        assert_eq!(tablet.groups(2)?.len(), groups.len());
        Ok(())
    })
}
