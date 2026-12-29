//! Face data: pulling what Ente apps already computed, and grouping it.
//!
//! The results of face recognition are stored encrypted on the user's Ente
//! account. Groups ("clusters") are worked out on each device, except for those
//! already given to a person, which travel with the person.

use std::collections::{HashMap, HashSet};

use anyhow::Result;
use ente_core::Session;
use ente_photos::{
    ml_data::{self, Outcome},
    ml_store::{self, MlStore},
    people::PersonLinks,
};
use rusqlite::params;

use crate::library::{Library, set_cursor};

const ML_CURSOR: &str = "ml_cursor";

/// The distance Ente's mobile app uses for grouping faces.
const CLUSTER_DISTANCE: f64 = 0.24;

/// Notes which files have new or removed face data on the server.
pub async fn pull_status(session: &Session, library: &Library, store: &MlStore) -> Result<()> {
    let synced_before = library.cursor(ML_CURSOR)?;
    let mut since = synced_before.unwrap_or(0);
    loop {
        let page = ml_data::diff(session, since).await?;
        let deleted: Vec<i64> = page
            .changes
            .iter()
            .filter(|change| change.deleted)
            .map(|change| change.file_id)
            .collect();
        if !deleted.is_empty() {
            stored(store.delete_clip(&deleted))?;
            stored(store.delete_face_index_for_files(&deleted))?;
        }
        library.write(|tx| {
            for change in &page.changes {
                if change.deleted {
                    tx.execute("DELETE FROM ml_pending WHERE id=?1", [change.file_id])?;
                } else {
                    tx.execute(
                        "INSERT OR REPLACE INTO ml_pending VALUES(?1,?2)",
                        params![change.file_id, change.size as i64],
                    )?;
                }
            }
            // The first pull is not in time order until it has completed, so an
            // interrupted one starts over.
            if synced_before.is_some() || !page.has_more {
                set_cursor(tx, ML_CURSOR, page.cursor)?;
            }
            Ok(())
        })?;
        if !page.has_more {
            return Ok(());
        }
        since = page.cursor;
    }
}

/// Downloads the face data noted by `pull_status`. `progress` gets (done, total).
pub async fn download(
    session: &Session,
    library: &Library,
    store: &MlStore,
    mut progress: impl FnMut(usize, usize) + Send,
) -> Result<()> {
    let mut pending: Vec<(i64, u64)> = {
        let db = library.db();
        let mut statement = db.prepare("SELECT id,size FROM ml_pending ORDER BY id")?;
        statement
            .query_map([], |row| Ok((row.get(0)?, row.get::<_, i64>(1)? as u64)))?
            .collect::<rusqlite::Result<_>>()?
    };
    let ids: Vec<i64> = pending.iter().map(|(id, _)| *id).collect();
    let keys = library.keys(&ids)?;
    pending.retain(|(id, _)| keys.contains_key(id));

    let total = pending.len();
    let mut done = 0;
    progress(done, total);
    for batch in ml_data::batches(&pending) {
        let files: Vec<_> = batch.iter().map(|(id, _)| (*id, &keys[id])).collect();
        let mut opened = Vec::new();
        let mut settled = Vec::new();
        for (id, outcome) in ml_data::download(session, &files).await? {
            match outcome {
                Outcome::Downloaded(data) => {
                    opened.push(data);
                    settled.push(id);
                }
                Outcome::Absent => settled.push(id),
                Outcome::Unavailable => log::warn!("file {id}: face data is unavailable"),
                Outcome::Unreadable(error) => log::warn!("file {id}: {error}"),
            }
        }
        stored(store.put_ml_data(&opened))?;
        library.write(|tx| {
            for id in &settled {
                tx.execute("DELETE FROM ml_pending WHERE id=?1", [id])?;
            }
            Ok(())
        })?;
        done += batch.len();
        progress(done, total);
    }
    Ok(())
}

/// Puts faces that have no group yet into groups. `progress` gets (done, total).
pub fn cluster(
    library: &Library,
    store: &MlStore,
    rejected_cluster_ids: HashMap<String, HashSet<String>>,
    mut progress: impl FnMut(usize, usize),
) -> Result<()> {
    let mut run = store.start_face_clustering(ml_store::FaceClusteringRequest {
        file_creation_times: library.creation_times()?,
        rejected_cluster_ids,
        distance_threshold: CLUSTER_DISTANCE,
        expected_epoch: None,
    })?;
    let total = run.plan().faces;
    loop {
        match store.cluster_next_bucket(&mut run) {
            Ok(Some(bucket)) => progress(bucket.processed_faces, total),
            Ok(None) => return Ok(()),
            // The groups are saved; only the search index over them is behind.
            Err(ml_store::Error::Index(error)) => log::warn!("group index: {error}"),
            Err(error) => return Err(error.into()),
        }
    }
}

/// Works out the average face of every group that has none yet, or an old one.
/// Groups that came with a person from the server start without.
pub fn refresh_averages(store: &MlStore) -> Result<()> {
    let ids: HashSet<String> = store
        .db()
        .get_all_cluster_id_to_face_ids()?
        .into_keys()
        .collect();
    // Only faces whose data is here can count. Others would make a group look out
    // of date for ever.
    let mut left: HashMap<String, i64> = store
        .db()
        .get_cluster_to_indexed_face_ids(&ids)?
        .into_iter()
        .map(|(id, face_ids)| (id, face_ids.len() as i64))
        .collect();
    // Each call does a limited amount.
    while !left.is_empty() {
        let done = store.refresh_cluster_averages(&left, &HashSet::new(), 1)?;
        let before = left.len();
        left.retain(|id, _| !done.contains(id));
        if left.len() == before {
            break;
        }
    }
    Ok(())
}

/// How much each person looks like the closest of the given groups, worked out
/// as in Ente's app. People it cannot tell about are left out.
pub fn likeness(
    store: &MlStore,
    group_ids: &[String],
    person_ids: &HashSet<String>,
) -> Result<HashMap<String, f64>> {
    let mut best: HashMap<String, f64> = HashMap::new();
    for group_id in group_ids {
        for (person_id, value) in store.max_similarities_to_persons(group_id, person_ids)? {
            best.entry(person_id)
                .and_modify(|known| *known = known.max(value))
                .or_insert(value);
        }
    }
    Ok(best)
}

/// Merges the people known to the server into the locally computed groups.
///
/// Groups the user has not named exist only here, so they have to survive.
pub fn merge_links(
    local: HashMap<String, Vec<String>>,
    previously_named: &HashMap<String, String>,
    remote: PersonLinks,
    rejected: &HashMap<String, HashSet<String>>,
) -> PersonLinks {
    let mut face_clusters = HashMap::new();
    for (cluster_id, face_ids) in local {
        let belongs_to_person = remote.cluster_people.contains_key(&cluster_id);
        // The person was deleted or the group taken off them elsewhere: let the
        // faces be grouped afresh, as Ente's app does.
        if previously_named.contains_key(&cluster_id) && !belongs_to_person {
            continue;
        }
        for face_id in face_ids {
            let is_rejected = rejected
                .get(&face_id)
                .is_some_and(|clusters| clusters.contains(&cluster_id));
            if !is_rejected {
                face_clusters.insert(face_id, cluster_id.clone());
            }
        }
    }
    face_clusters.extend(remote.face_clusters);
    PersonLinks {
        face_clusters,
        cluster_people: remote.cluster_people,
    }
}

/// Forgets all face data, so the next sync downloads it again.
pub fn reset(library: &Library, store: &MlStore) -> Result<()> {
    store.clear_all()?;
    library.write(|tx| {
        tx.execute("DELETE FROM meta WHERE name=?1", [ML_CURSOR])?;
        tx.execute("DELETE FROM ml_pending", [])?;
        tx.execute("DELETE FROM index_failures", [])?;
        Ok(())
    })
}

/// The search indexes are derived data that Ente's store rebuilds by itself, so
/// a failure there does not lose anything.
fn stored(result: ml_store::Result<()>) -> Result<()> {
    match result {
        Err(ml_store::Error::Index(error)) => {
            log::warn!("face index: {error}");
            Ok(())
        }
        result => Ok(result?),
    }
}

#[cfg(test)]
mod tests {
    use ente_photos::ml_db::{FACE_ML_VERSION, FaceRow};

    use super::*;

    fn map(pairs: &[(&str, &str)]) -> HashMap<String, String> {
        pairs
            .iter()
            .map(|(a, b)| ((*a).to_owned(), (*b).to_owned()))
            .collect()
    }

    fn groups(pairs: &[(&str, &[&str])]) -> HashMap<String, Vec<String>> {
        pairs
            .iter()
            .map(|(id, faces)| {
                let faces = faces.iter().map(|face| (*face).to_owned()).collect();
                ((*id).to_owned(), faces)
            })
            .collect()
    }

    fn face(file_id: i64, degrees: f64) -> FaceRow {
        let mut embedding = vec![0.0; 192];
        (embedding[1], embedding[0]) = degrees.to_radians().sin_cos();
        FaceRow {
            file_id,
            face_id: format!("{file_id}_face"),
            detection_json: "{}".to_owned(),
            embedding,
            score: 0.95,
            blur: 200.0,
            is_sideways: false,
            image_height: 600,
            image_width: 800,
            ml_version: FACE_ML_VERSION,
        }
    }

    #[test]
    fn people_from_the_server_are_compared_by_their_closest_group() {
        let directory = tempfile::tempdir().unwrap();
        let store = MlStore::open(directory.path().join("faces.db")).unwrap();
        store
            .bulk_insert_faces(&[
                face(1, 0.0),
                face(2, 90.0),
                face(3, 40.0),
                face(4, 10.0),
                face(5, 80.0),
            ])
            .unwrap();
        // None of these groups were made here, so none has an average yet.
        store
            .replace_person_links(&PersonLinks {
                face_clusters: map(&[
                    ("1_face", "ann 1"),
                    ("2_face", "ann 2"),
                    // Known to the person, but its data is not here.
                    ("9_face", "ann 2"),
                    ("3_face", "bob"),
                    ("4_face", "left"),
                    ("5_face", "right"),
                ]),
                cluster_people: map(&[("ann 1", "ann"), ("ann 2", "ann"), ("bob", "bob")]),
            })
            .unwrap();
        let everybody = HashSet::from(["ann".to_owned(), "bob".to_owned()]);
        let like = |groups: &[&str], people: &HashSet<String>| {
            let groups: Vec<String> = groups.iter().map(|id| (*id).to_owned()).collect();
            likeness(&store, &groups, people).unwrap()
        };
        assert!(like(&["left"], &everybody).is_empty());

        refresh_averages(&store).unwrap();
        let near = |value: f64, degrees: f64| (value - degrees.to_radians().cos()).abs() < 0.001;
        let left = like(&["left"], &everybody);
        assert!(near(left["ann"], 10.0) && near(left["bob"], 30.0));
        // Merged groups: the best match of either counts.
        let both = like(&["left", "right"], &everybody);
        assert!(near(both["ann"], 10.0) && near(both["bob"], 30.0));
        let bob = HashSet::from(["bob".to_owned()]);
        assert_eq!(like(&["left"], &bob).len(), 1);
        assert!(like(&["unknown"], &everybody).is_empty());
        assert!(like(&[], &everybody).is_empty());
    }

    #[test]
    fn unnamed_groups_survive_and_the_server_wins() {
        let merged = merge_links(
            groups(&[("local", &["1_a", "1_b"]), ("named", &["2_a", "2_b"])]),
            &map(&[("named", "ann")]),
            PersonLinks {
                face_clusters: map(&[("1_b", "named"), ("2_a", "named")]),
                cluster_people: map(&[("named", "ann")]),
            },
            &HashMap::new(),
        );
        assert_eq!(
            merged.face_clusters,
            map(&[
                ("1_a", "local"),
                ("1_b", "named"),
                ("2_a", "named"),
                ("2_b", "named")
            ])
        );
    }

    #[test]
    fn groups_of_deleted_people_and_rejected_faces_are_released() {
        let merged = merge_links(
            groups(&[("gone", &["1_a"]), ("named", &["2_a", "2_b"])]),
            &map(&[("gone", "bob"), ("named", "ann")]),
            PersonLinks {
                face_clusters: map(&[("2_a", "named")]),
                cluster_people: map(&[("named", "ann")]),
            },
            &HashMap::from([("2_b".to_owned(), HashSet::from(["named".to_owned()]))]),
        );
        assert_eq!(merged.face_clusters, map(&[("2_a", "named")]));
    }
}
