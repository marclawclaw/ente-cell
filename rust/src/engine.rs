//! Ties everything together for one logged in account.

use std::{
    cmp::Reverse,
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
};

use anyhow::{Context, Result, bail};
use ente_core::Session;
use ente_ml::face::thumbnail::FaceBox;
use ente_photos::{
    ml_consent,
    ml_db::{FACE_ML_VERSION, FaceRow},
    ml_store::MlStore,
    people::Cluster,
};
use serde_json::json;
use tokio::sync::{Mutex, Semaphore};

use crate::{
    account::StoredAccount,
    connection::Renewable,
    error::{ConsentRequired, is_offline},
    favourites,
    indexing::{self, Indexer},
    library::{FileInfo, Library},
    ml, people,
    photos::{PhotoCache, blocking, delete_directory, directory_size, empty},
};

/// Pictures handled at once. Each can take a lot of memory while decoding.
const PARALLEL_PICTURES: usize = 3;
/// Thumbnails are small. They have places of their own, so that they never wait
/// for the originals.
const PARALLEL_THUMBNAILS: usize = 4;
/// How many faces of a group to try before giving up on showing it.
const COVER_ATTEMPTS: usize = 5;
const UPDATE_ATTEMPTS: usize = 3;

pub struct Engine {
    account: StoredAccount,
    session: Session,
    /// The same, for pictures.
    connection: Renewable<Session>,
    library: Library,
    store: MlStore,
    pictures: PhotoCache,
    data: PathBuf,
    /// Decrypted originals while faces are looked for. Emptied on opening.
    temporary: PathBuf,
    models: PathBuf,
    /// Held by anything that changes local data, so that they do not interleave.
    busy: Mutex<()>,
    cancelled: AtomicBool,
    downloads: Semaphore,
    thumbnails: Semaphore,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SyncStage {
    Albums,
    FaceData,
    People,
    Grouping,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Status {
    /// Visible pictures and videos of this user.
    pub files: usize,
    pub files_with_face_data: usize,
    pub files_missing_face_data: usize,
    /// Known to have face data that is still to be downloaded.
    pub files_to_download: usize,
    pub files_failed: usize,
    pub unsorted_groups: usize,
    pub people: usize,
    pub ignored: usize,
    pub models_ready: bool,
    pub picture_cache_bytes: u64,
    pub face_data_bytes: u64,
    pub model_bytes: u64,
}

/// Faces that belong together but have no person yet.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FaceGroup {
    pub id: String,
    pub faces: usize,
    pub photos: usize,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PersonInfo {
    pub id: String,
    pub name: String,
    pub photos: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub struct GroupPhoto {
    pub file: FileInfo,
    /// Where the faces of the asked for groups are. Usually one per picture, but
    /// merged groups can share a picture.
    pub faces: Vec<FaceBounds>,
}

/// Fractions of the picture's width and height.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FaceBounds {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Target {
    NewPerson { name: String },
    ExistingPerson { id: String },
    Ignore,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Change {
    pub target: Target,
    pub group_ids: Vec<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Applied {
    Saved,
    /// Nothing was left to do: it was done meanwhile, on another device or by an
    /// earlier attempt whose answer got lost.
    AlreadySorted,
}

impl Engine {
    pub fn open(account_json: &str, data: &Path, cache: &Path) -> Result<Arc<Self>> {
        let account = StoredAccount::from_json(account_json)?;
        let session = account.session()?;
        let user = account.user_id.to_string();
        let data_root = data.to_owned();
        let data = data.join("accounts").join(&user);
        fs::create_dir_all(&data)?;
        // Not in the cache, which Android may clear while a picture is analysed.
        let temporary = data.join("temporary");
        empty(&temporary)?;
        Ok(Arc::new(Self {
            session,
            connection: Renewable::new(account.session()?),
            library: Library::open(&data.join("library.db"))?,
            store: MlStore::open(data.join("faces.db"))?,
            pictures: PhotoCache::open(cache.join("pictures").join(&user))?,
            models: indexing::models_directory(&data_root),
            data,
            temporary,
            account,
            busy: Mutex::new(()),
            cancelled: AtomicBool::new(false),
            downloads: Semaphore::new(PARALLEL_PICTURES),
            thumbnails: Semaphore::new(PARALLEL_THUMBNAILS),
        }))
    }

    /// Lets pictures that hang start again, on new connections.
    pub fn returned(&self) -> Result<()> {
        self.connection.renew(self.account.session()?);
        Ok(())
    }

    pub fn include_hidden(&self, include: bool) {
        self.library.include_hidden(include);
    }

    pub fn email(&self) -> &str {
        &self.account.email
    }

    /// Whether the user turned on face recognition, in this or an Ente app.
    pub async fn consent(&self) -> Result<bool> {
        Ok(ml_consent::granted(&self.session).await?)
    }

    pub async fn give_consent(&self) -> Result<()> {
        self.session
            .api
            .post("/remote-store/update")
            .json(&json!({"key": "faceSearchEnabled", "value": "true"}))
            .send()
            .await?
            .error_for_code()
            .await?;
        Ok(())
    }

    pub async fn sync(
        self: &Arc<Self>,
        progress: impl Fn(SyncStage, usize, usize) + Send + Sync + 'static,
    ) -> Result<()> {
        let _busy = self.busy.lock().await;
        if !self.consent().await? {
            bail!(ConsentRequired {});
        }
        let progress = Arc::new(progress);
        progress(SyncStage::Albums, 0, 0);
        self.library
            .sync(&self.session, |done, total| {
                progress(SyncStage::Albums, done, total);
            })
            .await?;
        progress(SyncStage::FaceData, 0, 0);
        ml::pull_status(&self.session, &self.library, &self.store).await?;
        ml::download(&self.session, &self.library, &self.store, |done, total| {
            progress(SyncStage::FaceData, done, total);
        })
        .await?;
        progress(SyncStage::People, 0, 0);
        people::sync(&self.session, &self.library).await?;
        progress(SyncStage::Grouping, 0, 0);
        let engine = self.clone();
        blocking(move || {
            engine.link_people()?;
            engine.group(&*progress)
        })
        .await
    }

    /// Makes the local groups agree with the people last read from the server.
    fn link_people(&self) -> Result<()> {
        let records = people::records(&self.library)?;
        let db = self.store.db();
        let links = ml::merge_links(
            db.get_all_cluster_id_to_face_ids()?,
            &db.get_cluster_id_to_person_id()?,
            people::links(&records),
            &people::rejected(&records),
        );
        Ok(self.store.replace_person_links(&links)?)
    }

    fn group(&self, progress: &(dyn Fn(SyncStage, usize, usize) + Send + Sync)) -> Result<()> {
        let rejected = people::rejected(&people::records(&self.library)?);
        ml::cluster(&self.library, &self.store, rejected, |done, total| {
            progress(SyncStage::Grouping, done, total);
        })?;
        // Only the order of people in the review depends on it.
        if let Err(error) = ml::refresh_averages(&self.store) {
            log::warn!("average faces: {error:#}");
        }
        Ok(())
    }

    /// Runs face recognition here for files that have none. Returns how many were
    /// processed; new faces are grouped before it returns.
    pub async fn index(
        self: &Arc<Self>,
        progress: impl Fn(indexing::Progress) + Send + Sync,
    ) -> Result<usize> {
        // Before anything that takes time, so that stopping early is not forgotten.
        self.cancelled.store(false, Ordering::Relaxed);
        let _busy = self.busy.lock().await;
        if !self.consent().await? {
            bail!(ConsentRequired {});
        }
        let result = Indexer {
            session: &self.session,
            library: &self.library,
            store: &self.store,
            models: &self.models,
            temporary: &self.temporary,
            cancelled: &self.cancelled,
        }
        .run(progress)
        .await;
        // Also after a failure: what was done until then counts.
        let engine = self.clone();
        blocking(move || engine.group(&|_, _, _| {})).await?;
        result
    }

    pub fn cancel_indexing(&self) {
        self.cancelled.store(true, Ordering::Relaxed);
    }

    pub fn status(&self) -> Result<Status> {
        let visible = self.library.visible_ids()?;
        let missing = indexing::missing(&self.library, &self.store, self.account.user_id)?;
        let with_faces = self
            .store
            .db()
            .face_indexed_file_ids(FACE_ML_VERSION)?
            .into_keys()
            .filter(|id| visible.contains(id))
            .count();
        let records = people::records(&self.library)?;
        let ignored = records.iter().filter(|record| record.person.hidden).count();
        let to_download =
            self.library
                .db()
                .query_row("SELECT count(*) FROM ml_pending", [], |row| {
                    row.get::<_, i64>(0)
                })? as usize;
        Ok(Status {
            files: self.library.count_owned(self.account.user_id)?,
            files_with_face_data: with_faces,
            files_missing_face_data: missing.len(),
            files_to_download: to_download,
            files_failed: self.library.count_failures()?,
            unsorted_groups: self.unnamed()?.len(),
            people: records.len() - ignored,
            ignored,
            models_ready: indexing::models_ready(&self.models),
            picture_cache_bytes: self.pictures.size(),
            face_data_bytes: directory_size(&self.data),
            model_bytes: directory_size(&self.models),
        })
    }

    /// Unsorted groups seen in at least `min_photos` visible pictures, in the order
    /// to sort them. Those that look like somebody with a name come first, so that
    /// they can be merged: `IN_PLAY` people at a time, the ones in most pictures
    /// first. Then follow the others, biggest first.
    pub fn groups(&self, min_photos: usize) -> Result<Vec<FaceGroup>> {
        let mut unnamed = self.unnamed()?;
        unnamed.retain(|(group, _)| group.photos >= min_photos);
        // The game works without, only in a less useful order.
        let similar = self.resemblances(&unnamed).unwrap_or_else(|error| {
            log::warn!("similar people: {error:#}");
            HashMap::new()
        });
        let ranks: HashMap<String, usize> = self
            .people(&[])?
            .into_iter()
            .enumerate()
            .map(|(rank, person)| (person.id, rank))
            .collect();
        let mut alike: HashMap<String, Vec<(f64, FaceGroup)>> = HashMap::new();
        let mut others = Vec::new();
        for (group, _) in unnamed {
            match similar.get(&group.id) {
                Some(like) => alike
                    .entry(like.person_id.clone())
                    .or_default()
                    .push((like.distance, group)),
                None => others.push(group),
            }
        }
        let bigger = |a: &FaceGroup, b: &FaceGroup| {
            (Reverse(a.photos), &a.id).cmp(&(Reverse(b.photos), &b.id))
        };
        others.sort_by(bigger);
        let mut people: Vec<_> = alike.into_iter().collect();
        people.sort_by_key(|(id, _)| (ranks.get(id).copied().unwrap_or(usize::MAX), id.clone()));
        let people = people.into_iter().map(|(_, mut groups)| {
            groups.sort_by(|(x, a), (y, b)| x.total_cmp(y).then_with(|| bigger(a, b)));
            groups.into_iter().map(|(_, group)| group).collect()
        });
        Ok(deal(people.collect(), others))
    }

    fn resemblances(
        &self,
        unnamed: &[(FaceGroup, HashSet<i64>)],
    ) -> Result<HashMap<String, ml::Resemblance>> {
        let records = people::records(&self.library)?;
        let person_files = records
            .iter()
            .filter(|record| !record.person.hidden && record.person.is_named())
            .map(|record| {
                let files = record.person.file_ids().into_iter().collect();
                (record.id.clone(), files)
            })
            .collect();
        let groups = unnamed
            .iter()
            .map(|(group, files)| (group.id.clone(), files.clone()))
            .collect();
        ml::resemblances(
            &self.store,
            &groups,
            &person_files,
            &people::rejected(&records),
        )
    }

    /// Unsorted groups with the visible pictures they are in, in no order.
    fn unnamed(&self) -> Result<Vec<(FaceGroup, HashSet<i64>)>> {
        let db = self.store.db();
        let named = db.get_cluster_id_to_person_id()?;
        // A lone face too blurry to recognise. Ente's app hides these as well.
        let bad = db.get_bad_face_singleton_cluster_ids()?;
        let visible = self.library.visible_ids()?;
        Ok(db
            .get_all_cluster_id_to_face_ids()?
            .into_iter()
            .filter(|(id, _)| !named.contains_key(id) && !bad.contains(id))
            .filter_map(|(id, face_ids)| {
                let files: Vec<i64> = face_ids
                    .iter()
                    .filter_map(|face_id| file_id_of(face_id))
                    .filter(|file_id| visible.contains(file_id))
                    .collect();
                let faces = files.len();
                let files: HashSet<i64> = files.into_iter().collect();
                let group = FaceGroup {
                    id,
                    faces,
                    photos: files.len(),
                };
                (group.photos > 0).then_some((group, files))
            })
            .collect())
    }

    /// People that can be picked in the review: those who look most like the faces
    /// of the given groups first, then those in most pictures.
    pub fn people(&self, like_group_ids: &[String]) -> Result<Vec<PersonInfo>> {
        let visible = self.library.visible_ids()?;
        let mut people: Vec<PersonInfo> = people::records(&self.library)?
            .into_iter()
            .filter(|record| !record.person.hidden && record.person.is_named())
            .map(|record| PersonInfo {
                photos: record
                    .person
                    .file_ids()
                    .iter()
                    .filter(|id| visible.contains(id))
                    .count(),
                id: record.id,
                name: record.person.name,
            })
            .collect();
        let ids = people.iter().map(|person| person.id.clone()).collect();
        let likeness = ml::likeness(&self.store, like_group_ids, &ids)?;
        let like = |person: &PersonInfo| likeness.get(&person.id).copied().unwrap_or(-1.0);
        people.sort_by(|a, b| {
            like(b).total_cmp(&like(a)).then_with(|| {
                (b.photos, a.name.to_lowercase(), &a.id).cmp(&(
                    a.photos,
                    b.name.to_lowercase(),
                    &b.id,
                ))
            })
        });
        Ok(people)
    }

    /// With `quick`, only the thumbnail is fetched, however blurry the face is in it.
    pub async fn group_face(&self, group_id: &str, quick: bool) -> Result<PathBuf> {
        let visible = self.library.visible_ids()?;
        let faces = self.best_faces(group_id, COVER_ATTEMPTS, &visible)?;
        self.first_face(&faces, quick).await
    }

    pub async fn person_face(&self, person_id: &str) -> Result<PathBuf> {
        let record =
            people::record(&self.library, person_id)?.context("this person no longer exists")?;
        let document: serde_json::Value = serde_json::from_str(&record.data)?;
        let visible = self.library.visible_ids()?;
        let mut faces: Vec<String> = document["avatarFaceID"]
            .as_str()
            .filter(|face_id| is_in(face_id, &visible))
            .map(str::to_owned)
            .into_iter()
            .collect();
        for cluster in &record.person.clusters {
            faces.extend(self.best_faces(&cluster.id, 1, &visible)?);
        }
        self.first_face(&faces, false).await
    }

    /// The clearest faces of a group that the player may see.
    fn best_faces(
        &self,
        group_id: &str,
        count: usize,
        visible: &HashSet<i64>,
    ) -> Result<Vec<String>> {
        const ALL: i64 = -1;
        let mut faces = self
            .store
            .db()
            .get_face_ids_for_cluster_ordered_by_score(group_id, ALL)?;
        faces.retain(|face_id| is_in(face_id, visible));
        faces.truncate(count);
        Ok(faces)
    }

    async fn first_face(&self, face_ids: &[String], quick: bool) -> Result<PathBuf> {
        let mut last_error = None;
        for face_id in face_ids {
            match self.face(face_id, quick).await {
                Ok(path) => return Ok(path),
                Err(error) => {
                    log::warn!("face {face_id} cannot be shown: {error:#}");
                    // The other faces would fail as well, only slower, unless one is
                    // here already.
                    if is_offline(&error) {
                        return face_ids
                            .iter()
                            .find_map(|face_id| self.pictures.cached_face(face_id))
                            .ok_or(error);
                    }
                    last_error = Some(error);
                }
            }
        }
        Err(last_error.unwrap_or_else(|| anyhow::anyhow!("there is no face to show")))
    }

    async fn face(&self, face_id: &str, quick: bool) -> Result<PathBuf> {
        if let Some(path) = self.pictures.cached_face(face_id) {
            return Ok(path);
        }
        let file_id = file_id_of(face_id).context("the face has no file")?;
        let row = self
            .faces_in(&[file_id])?
            .into_iter()
            .find(|row| row.face_id == face_id)
            .context("the face is no longer known")?;
        let bounds = row.detection()?.bounds;
        let source = self
            .library
            .source(file_id)?
            .context("the picture no longer exists")?;
        let bounds = FaceBox {
            x: bounds.x as f32,
            y: bounds.y as f32,
            width: bounds.width as f32,
            height: bounds.height as f32,
        };
        if quick {
            let _permit = self.thumbnails.acquire().await?;
            return self
                .connection
                .with(async |attempt| {
                    self.pictures
                        .quick_face(&attempt, &source, face_id, bounds.clone())
                        .await
                })
                .await;
        }
        let _permit = self.downloads.acquire().await?;
        self.connection
            .with(async |attempt| {
                self.pictures
                    .face(&attempt, &source, face_id, bounds.clone())
                    .await
            })
            .await
    }

    fn faces_in(&self, file_ids: &[i64]) -> Result<Vec<FaceRow>> {
        Ok(self
            .store
            .db()
            .get_faces_for_file_ids(file_ids, FACE_ML_VERSION)?)
    }

    /// The pictures of one or more groups, newest first.
    pub fn group_photos(&self, group_ids: &[String]) -> Result<Vec<GroupPhoto>> {
        let mut face_ids = HashSet::new();
        for id in group_ids {
            face_ids.extend(self.store.db().get_face_ids_for_cluster(id)?);
        }
        let file_ids: Vec<i64> = face_ids
            .iter()
            .filter_map(|face_id| file_id_of(face_id))
            .collect::<HashSet<_>>()
            .into_iter()
            .collect();
        let mut boxes: HashMap<i64, Vec<FaceBounds>> = HashMap::new();
        for row in self.faces_in(&file_ids)? {
            if !face_ids.contains(&row.face_id) {
                continue;
            }
            if let Ok(detection) = row.detection() {
                boxes.entry(row.file_id).or_default().push(FaceBounds {
                    x: detection.bounds.x as f32,
                    y: detection.bounds.y as f32,
                    width: detection.bounds.width as f32,
                    height: detection.bounds.height as f32,
                });
            }
        }
        Ok(self
            .library
            .infos(&file_ids, self.account.user_id)?
            .into_iter()
            .map(|file| GroupPhoto {
                faces: boxes.remove(&file.id).unwrap_or_default(),
                file,
            })
            .collect())
    }

    pub async fn thumbnail(&self, file_id: i64) -> Result<PathBuf> {
        let source = self
            .library
            .source(file_id)?
            .context("the picture no longer exists")?;
        // What is there already need not wait for downloads.
        if let Some(path) = self.pictures.cached_thumbnail(source.id) {
            return Ok(path);
        }
        let _permit = self.thumbnails.acquire().await?;
        self.connection
            .with(async |attempt| self.pictures.thumbnail(&attempt, &source).await)
            .await
    }

    pub async fn photo(&self, file_id: i64) -> Result<PathBuf> {
        let source = self
            .library
            .source(file_id)?
            .context("the picture no longer exists")?;
        if let Some(path) = self.pictures.cached_photo(source.id, source.kind) {
            return Ok(path);
        }
        let _permit = self.downloads.acquire().await?;
        self.connection
            .with(async |attempt| self.pictures.photo(&attempt, &source).await)
            .await
    }

    /// Pushes one reviewed decision to Ente. This is the only place that changes
    /// people on the server.
    pub async fn apply(&self, change: &Change) -> Result<Applied> {
        let _busy = self.busy.lock().await;
        for _ in 0..UPDATE_ATTEMPTS {
            people::sync(&self.session, &self.library).await?;
            self.link_people()?;
            let clusters = self.unsorted(&change.group_ids)?;
            if clusters.is_empty() {
                return Ok(Applied::AlreadySorted);
            }
            match &change.target {
                Target::NewPerson { name } => {
                    let name = name.trim();
                    anyhow::ensure!(!name.is_empty(), "a new person needs a name");
                    let person = people::new_person(name, false, &clusters);
                    people::create(&self.session, &person).await?;
                }
                Target::Ignore => {
                    let person = people::new_person("", true, &clusters);
                    people::create(&self.session, &person).await?;
                }
                Target::ExistingPerson { id } => {
                    let record = people::records(&self.library)?
                        .into_iter()
                        .find(|record| record.id == *id)
                        .context("this person was deleted on another device")?;
                    let person = people::with_clusters(&record.data, &clusters)?;
                    if people::update(&self.session, &record, &person).await?
                        == people::Updated::Conflict
                    {
                        continue;
                    }
                }
            }
            // The change is saved. Failing to read it back must not make it look
            // otherwise; the next sync will catch up.
            match people::sync(&self.session, &self.library).await {
                Ok(()) => self.link_people()?,
                Err(error) => log::warn!("saved, but could not read back: {error:#}"),
            }
            return Ok(Applied::Saved);
        }
        bail!("this person keeps changing on another device; try again")
    }

    /// Makes a picture a favourite in Ente, or no longer one.
    pub async fn set_favourite(&self, file_id: i64, favourite: bool) -> Result<Applied> {
        let _busy = self.busy.lock().await;
        // Another device may have changed it, or made the album for favourites.
        self.library.sync(&self.session, |_, _| {}).await?;
        if !favourites::set(&self.session, &self.library, file_id, favourite).await? {
            return Ok(Applied::AlreadySorted);
        }
        // As above: this is saved, whether or not it can be read back now.
        if let Err(error) = self.library.sync(&self.session, |_, _| {}).await {
            log::warn!("saved, but could not read back: {error:#}");
        }
        Ok(Applied::Saved)
    }

    /// The given groups with their faces, without those that have a person.
    fn unsorted(&self, group_ids: &[String]) -> Result<Vec<Cluster>> {
        let db = self.store.db();
        let named = db.get_cluster_id_to_person_id()?;
        let mut clusters = BTreeMap::new();
        for id in group_ids {
            if named.contains_key(id) {
                continue;
            }
            let mut face_ids = db.get_face_ids_for_cluster(id)?;
            if !face_ids.is_empty() {
                face_ids.sort();
                clusters.insert(id.clone(), face_ids);
            }
        }
        Ok(clusters
            .into_iter()
            .map(|(id, face_ids)| Cluster { id, face_ids })
            .collect())
    }

    pub fn prune_pictures(&self, limit_bytes: u64) -> Result<()> {
        self.pictures.prune(limit_bytes)
    }

    pub fn clear_pictures(&self) -> Result<()> {
        self.pictures.clear()
    }

    /// Throws away the groups made here and makes them again. People stay.
    pub async fn regroup(self: &Arc<Self>) -> Result<()> {
        let _busy = self.busy.lock().await;
        let engine = self.clone();
        blocking(move || {
            let records = people::records(&engine.library)?;
            engine
                .store
                .replace_person_links(&people::links(&records))?;
            engine.group(&|_, _, _| {})
        })
        .await
    }

    /// Forgets downloaded face data. The next sync gets it again from Ente.
    pub async fn reset_face_data(&self) -> Result<()> {
        let _busy = self.busy.lock().await;
        ml::reset(&self.library, &self.store)
    }

    pub async fn delete_models(&self) -> Result<()> {
        let _busy = self.busy.lock().await;
        indexing::delete_models(&self.models)
    }

    /// Ends the session on the server if it can be reached, and always deletes
    /// what is stored here. The engine must not be used afterwards.
    pub async fn logout(&self) -> Result<()> {
        self.cancel_indexing();
        let _busy = self.busy.lock().await;
        if let Err(error) = self.account.logout().await {
            log::warn!("the server could not be told about the logout: {error:#}");
        }
        self.pictures.delete()?;
        self.store.clear_all()?;
        self.store.release()?;
        delete_directory(&self.data)
    }
}

/// Face IDs start with the ID of their file.
fn file_id_of(face_id: &str) -> Option<i64> {
    face_id.split_once('_')?.0.parse().ok()
}

fn is_in(face_id: &str, files: &HashSet<i64>) -> bool {
    file_id_of(face_id).is_some_and(|id| files.contains(&id))
}

/// How many people the faces on the grid look like, as far as possible.
const IN_PLAY: usize = 4;

/// Takes turns between the first `IN_PLAY` people, each with the groups that look
/// like them. When one has no more, the next person takes the place, and when there
/// is nobody left for it, `others` do.
fn deal(people: Vec<Vec<FaceGroup>>, others: Vec<FaceGroup>) -> Vec<FaceGroup> {
    let mut waiting = people.into_iter().map(Vec::into_iter);
    let mut others = others.into_iter();
    let mut in_play = Vec::new();
    let mut deck = Vec::new();
    loop {
        in_play.retain(|groups: &std::vec::IntoIter<_>| !groups.as_slice().is_empty());
        in_play.extend(waiting.by_ref().take(IN_PLAY - in_play.len()));
        let mut turn: Vec<FaceGroup> = in_play.iter_mut().filter_map(Iterator::next).collect();
        turn.extend(others.by_ref().take(IN_PLAY - turn.len()));
        if turn.is_empty() {
            return deck;
        }
        // IDs are random. In a fixed order, each column of the grid would be a person.
        turn.sort_by(|a, b| a.id.cmp(&b.id));
        deck.append(&mut turn);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn four_people_take_turns() {
        let groups = |name: &str, count: usize| -> Vec<FaceGroup> {
            (0..count)
                .map(|number| FaceGroup {
                    id: format!("{name}{number}"),
                    faces: 1,
                    photos: 1,
                })
                .collect()
        };
        let people = ["a", "b", "c", "d", "e"].into_iter().zip([9, 3, 1, 3, 2]);
        let people = people.map(|(name, count)| groups(name, count)).collect();
        let deck = deal(people, groups("x", 5));
        let ids: Vec<&str> = deck.iter().map(|group| group.id.as_str()).collect();
        let turns: Vec<String> = ids.chunks(4).map(|turn| turn.join(" ")).collect();
        assert_eq!(
            turns,
            [
                "a0 b0 c0 d0",
                "a1 b1 d1 e0", // Somebody new for c, who has no more.
                "a2 b2 d2 e1",
                "a3 x0 x1 x2", // Nobody is left to take turns with a.
                "a4 x3 x4 a5",
                "a6 a7 a8",
            ]
        );
        assert!(deal(Vec::new(), Vec::new()).is_empty());
    }
}
