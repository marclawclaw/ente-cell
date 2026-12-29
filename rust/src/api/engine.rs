use std::{path::Path, sync::Arc};

use crate::{
    engine, error::AppResult, frb_generated::StreamSink, indexing::Progress, photos::blocking,
};
pub use crate::{
    engine::{Applied, Change, FaceBounds, FaceGroup, PersonInfo, SyncStage, Target},
    error::{AppError, ErrorKind},
    library::MediaKind,
};

/// One logged in account.
#[flutter_rust_bridge::frb(opaque)]
pub struct GameEngine {
    inner: Arc<engine::Engine>,
}

pub struct EngineStatus {
    pub files: u32,
    pub files_with_face_data: u32,
    pub files_missing_face_data: u32,
    pub files_to_download: u32,
    pub files_failed: u32,
    pub unsorted_groups: u32,
    pub people: u32,
    pub ignored: u32,
    pub models_ready: bool,
    pub picture_cache_bytes: u64,
    pub face_data_bytes: u64,
    pub model_bytes: u64,
}

pub struct Photo {
    pub file_id: i64,
    pub name: String,
    pub kind: MediaKind,
    pub taken_at_micros: i64,
    pub caption: Option<String>,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub albums: Vec<String>,
    pub faces: Vec<FaceBounds>,
    /// Whether it belongs to this user, and was not shared by somebody else.
    pub owned: bool,
    pub favourite: bool,
    /// Only if hidden pictures are included.
    pub hidden: bool,
}

/// The last event of a sync is `Done` or `Failed`.
pub enum SyncEvent {
    Progress {
        stage: SyncStage,
        done: u32,
        total: u32,
    },
    Done,
    Failed {
        error: AppError,
    },
}

/// The last event of an indexing run is `Done` or `Failed`.
pub enum IndexEvent {
    Models { downloaded: u64, total: Option<u64> },
    Files { done: u32, total: u32 },
    Done { processed: u32 },
    Failed { error: AppError },
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Runs database work off the async threads.
async fn read<T: Send + 'static>(
    engine: &Arc<engine::Engine>,
    work: impl FnOnce(&engine::Engine) -> anyhow::Result<T> + Send + 'static,
) -> AppResult<T> {
    let engine = engine.clone();
    Ok(blocking(move || work(&engine)).await?)
}

fn text(path: impl AsRef<Path>) -> String {
    path.as_ref().to_string_lossy().into_owned()
}

impl GameEngine {
    pub async fn open(
        account: String,
        data_directory: String,
        cache_directory: String,
    ) -> AppResult<GameEngine> {
        let inner = blocking(move || {
            engine::Engine::open(
                &account,
                Path::new(&data_directory),
                Path::new(&cache_directory),
            )
        })
        .await?;
        Ok(Self { inner })
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn email(&self) -> String {
        self.inner.email().to_owned()
    }

    /// Whether hidden pictures take part. They do not unless this says so.
    #[flutter_rust_bridge::frb(sync)]
    pub fn include_hidden(&self, include: bool) {
        self.inner.include_hidden(include);
    }

    /// To be called when the user comes back to the app.
    #[flutter_rust_bridge::frb(sync)]
    pub fn returned(&self) -> AppResult<()> {
        Ok(self.inner.returned()?)
    }

    pub async fn consent(&self) -> AppResult<bool> {
        Ok(self.inner.consent().await?)
    }

    pub async fn give_consent(&self) -> AppResult<()> {
        Ok(self.inner.give_consent().await?)
    }

    pub async fn sync(&self, events: StreamSink<SyncEvent>) {
        let events = Arc::new(events);
        let progress = {
            let events = events.clone();
            move |stage, done: usize, total: usize| {
                let _ = events.add(SyncEvent::Progress {
                    stage,
                    done: done as u32,
                    total: total as u32,
                });
            }
        };
        let last = match self.inner.sync(progress).await {
            Ok(()) => SyncEvent::Done,
            Err(error) => SyncEvent::Failed {
                error: error.into(),
            },
        };
        let _ = events.add(last);
    }

    pub async fn index(&self, events: StreamSink<IndexEvent>) {
        let progress = |progress| {
            let _ = events.add(match progress {
                Progress::Models { downloaded, total } => IndexEvent::Models { downloaded, total },
                Progress::Files { done, total } => IndexEvent::Files {
                    done: done as u32,
                    total: total as u32,
                },
            });
        };
        let last = match self.inner.index(progress).await {
            Ok(processed) => IndexEvent::Done {
                processed: processed as u32,
            },
            Err(error) => IndexEvent::Failed {
                error: error.into(),
            },
        };
        let _ = events.add(last);
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn cancel_indexing(&self) {
        self.inner.cancel_indexing();
    }

    pub async fn status(&self) -> AppResult<EngineStatus> {
        let status = read(&self.inner, |engine| engine.status()).await?;
        Ok(EngineStatus {
            files: status.files as u32,
            files_with_face_data: status.files_with_face_data as u32,
            files_missing_face_data: status.files_missing_face_data as u32,
            files_to_download: status.files_to_download as u32,
            files_failed: status.files_failed as u32,
            unsorted_groups: status.unsorted_groups as u32,
            people: status.people as u32,
            ignored: status.ignored as u32,
            models_ready: status.models_ready,
            picture_cache_bytes: status.picture_cache_bytes,
            face_data_bytes: status.face_data_bytes,
            model_bytes: status.model_bytes,
        })
    }

    pub async fn groups(&self, min_photos: u32) -> AppResult<Vec<FaceGroup>> {
        read(&self.inner, move |engine| {
            engine.groups(min_photos as usize)
        })
        .await
    }

    /// Those who look most like the faces of the given groups come first.
    pub async fn people(&self, like_group_ids: Vec<String>) -> AppResult<Vec<PersonInfo>> {
        read(&self.inner, move |engine| engine.people(&like_group_ids)).await
    }

    /// Path of a JPEG showing the clearest face of a group. With `quick` it may be
    /// blurry, but does not wait for a big download.
    pub async fn group_face(&self, group_id: String, quick: bool) -> AppResult<String> {
        Ok(text(self.inner.group_face(&group_id, quick).await?))
    }

    pub async fn person_face(&self, person_id: String) -> AppResult<String> {
        Ok(text(self.inner.person_face(&person_id).await?))
    }

    pub async fn group_photos(&self, group_ids: Vec<String>) -> AppResult<Vec<Photo>> {
        let photos = read(&self.inner, move |engine| engine.group_photos(&group_ids)).await?;
        Ok(photos
            .into_iter()
            .map(|photo| Photo {
                file_id: photo.file.id,
                name: photo.file.name,
                kind: photo.file.kind,
                taken_at_micros: photo.file.taken_at,
                caption: photo.file.caption,
                latitude: photo.file.latitude,
                longitude: photo.file.longitude,
                albums: photo.file.albums,
                faces: photo.faces,
                owned: photo.file.owned,
                favourite: photo.file.favourite,
                hidden: photo.file.hidden,
            })
            .collect())
    }

    pub async fn thumbnail(&self, file_id: i64) -> AppResult<String> {
        Ok(text(self.inner.thumbnail(file_id).await?))
    }

    pub async fn photo(&self, file_id: i64) -> AppResult<String> {
        Ok(text(self.inner.photo(file_id).await?))
    }

    pub async fn apply(&self, change: Change) -> AppResult<Applied> {
        Ok(self.inner.apply(&change).await?)
    }

    pub async fn set_favourite(&self, file_id: i64, favourite: bool) -> AppResult<Applied> {
        Ok(self.inner.set_favourite(file_id, favourite).await?)
    }

    pub async fn prune_pictures(&self, limit_bytes: u64) -> AppResult<()> {
        read(&self.inner, move |engine| {
            engine.prune_pictures(limit_bytes)
        })
        .await
    }

    pub async fn clear_pictures(&self) -> AppResult<()> {
        read(&self.inner, |engine| engine.clear_pictures()).await
    }

    pub async fn regroup(&self) -> AppResult<()> {
        Ok(self.inner.regroup().await?)
    }

    pub async fn reset_face_data(&self) -> AppResult<()> {
        Ok(self.inner.reset_face_data().await?)
    }

    pub async fn delete_models(&self) -> AppResult<()> {
        Ok(self.inner.delete_models().await?)
    }

    pub async fn logout(&self) -> AppResult<()> {
        Ok(self.inner.logout().await?)
    }
}
