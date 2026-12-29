//! Running Ente's face recognition on this device, for files no Ente app has
//! processed yet. Results are uploaded encrypted, like Ente's own apps do, so
//! every other device gets them too.

use std::{
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
    time::Duration,
};

use anyhow::{Context, Result, bail};
use ente_assets::AssetStore;
use ente_core::{Session, crypto, http};
use ente_ml::{
    assets::{self, ModelFormat},
    error::MlError,
    indexing::{AnalyzeImageRequest, AnalyzeImageResult, ImageSource, analyze_image},
};
use ente_photos::{
    files,
    ml_commit::{self, Indexed, IndexedFace, Upload},
    ml_data::{self, FETCH_LIMIT, Hydrated, Wanted},
    ml_db::FACE_ML_VERSION,
    ml_store::MlStore,
};
use futures_util::future::{Either, select};
use rusqlite::params;

use crate::{
    account::USER_AGENT,
    connection::Transfer,
    library::{Library, MediaKind, Source},
    photos::{self, Original, blocking},
};

/// So many files in a row that cannot be fetched mean that something else is wrong.
const MAX_SKIPPED_IN_A_ROW: usize = 20;

/// What the user sees while indexing runs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Progress {
    Models { downloaded: u64, total: Option<u64> },
    Files { done: usize, total: usize },
}

pub struct Indexer<'a> {
    pub session: &'a Session,
    pub library: &'a Library,
    pub store: &'a MlStore,
    pub models: &'a Path,
    pub temporary: &'a Path,
    pub cancelled: &'a AtomicBool,
}

pub fn models_ready(models: &Path) -> bool {
    assets::mobile_model_readiness(&AssetStore::new(models), false, ModelFormat::Onnx).indexing
}

/// Files of this user that still need face recognition, newest first.
pub fn missing(library: &Library, store: &MlStore, user_id: i64) -> Result<Vec<i64>> {
    let faces = store.db().face_indexed_file_ids(FACE_ML_VERSION)?;
    Ok(library
        .indexable(user_id)?
        .into_iter()
        .filter(|id| !faces.contains_key(id))
        .collect())
}

impl Indexer<'_> {
    /// Returns how many files were processed. Stops early when cancelled.
    pub async fn run(&self, progress: impl Fn(Progress) + Send + Sync) -> Result<usize> {
        let files = missing(self.library, self.store, self.session.user_id)?;
        let total = files.len();
        if total == 0 {
            return Ok(0);
        }
        let models = AssetStore::new(self.models);
        let download = Box::pin(assets::download_mobile_models(
            &models,
            self.models,
            true,
            false,
            false,
            ModelFormat::Onnx,
            |update| {
                progress(Progress::Models {
                    downloaded: update.downloaded_bytes,
                    total: update.total_bytes,
                });
            },
        ));
        match select(download, Box::pin(self.stopped())).await {
            Either::Left((result, _)) => {
                result.context("the face recognition models could not be downloaded")?;
            }
            Either::Right(_) => return Ok(0),
        }

        let mut done = 0;
        let mut processed = 0;
        let mut skipped_in_a_row = 0;
        progress(Progress::Files { done, total });
        for batch in files.chunks(FETCH_LIMIT.min(50)) {
            for (id, remote) in self.check_server(batch).await? {
                if self.cancelled.load(Ordering::Relaxed) {
                    return Ok(processed);
                }
                let existing = match remote {
                    // Another device got there first; `hydrate` has stored it.
                    Hydrated::Found {
                        stored_faces: true, ..
                    }
                    | Hydrated::Unavailable
                    | Hydrated::Unreadable(_) => None,
                    Hydrated::Found { json, .. } => Some(json),
                    Hydrated::Absent => Some(None),
                };
                if let Some(existing) = existing {
                    match self.index(id, existing).await {
                        Ok(indexed) => {
                            processed += usize::from(indexed);
                            skipped_in_a_row = 0;
                        }
                        // Must not keep the files after it from their turn. The
                        // next run tries it again.
                        Err(error)
                            if is_about_the_file(&error)
                                && skipped_in_a_row < MAX_SKIPPED_IN_A_ROW =>
                        {
                            log::warn!("file {id} is skipped this time: {error:#}");
                            skipped_in_a_row += 1;
                        }
                        Err(error) => return Err(error),
                    }
                }
                done += 1;
                progress(Progress::Files { done, total });
            }
        }
        Ok(processed)
    }

    async fn stopped(&self) {
        while !self.cancelled.load(Ordering::Relaxed) {
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
    }

    async fn check_server(&self, ids: &[i64]) -> Result<Vec<(i64, Hydrated)>> {
        let keys = self.library.keys(ids)?;
        let wanted: Vec<Wanted<'_>> = ids
            .iter()
            .map(|id| Wanted {
                file_id: *id,
                key: keys.get(id),
                faces: true,
                clip: true,
            })
            .collect();
        Ok(ml_data::hydrate(self.session, self.store, &wanted).await?)
    }

    /// Whether the file was processed. A file that can never be is noted and
    /// skipped from now on; anything else is an error.
    async fn index(&self, id: i64, existing: Option<Vec<u8>>) -> Result<bool> {
        let Some(source) = self.library.source(id)? else {
            return Ok(false);
        };
        let analysis = match self.analyse(&source).await {
            Ok(analysis) => analysis,
            Err(error) if is_about_the_picture(&error) => {
                log::warn!("file {id} cannot be processed: {error:#}");
                self.library.write(|tx| {
                    tx.execute(
                        "INSERT OR REPLACE INTO index_failures VALUES(?1,?2)",
                        params![id, format!("{error:#}")],
                    )?;
                    Ok(())
                })?;
                return Ok(false);
            }
            Err(error) => return Err(error),
        };
        ml_commit::commit(
            self.session,
            self.store,
            &indexed(analysis),
            &Upload {
                key: &source.key,
                existing: existing.as_deref(),
                client: USER_AGENT,
                flags: 0,
            },
        )
        .await?;
        Ok(true)
    }

    async fn analyse(&self, source: &Source) -> Result<AnalyzeImageResult> {
        // Kept until the analysis is over: dropping it deletes the file.
        let mut original = None;
        let image = if source.kind == MediaKind::Video {
            ImageSource::Bytes(
                photos::download_thumbnail(self.session, source, &Transfer::default()).await?,
            )
        } else {
            let file =
                Original::download(self.session, source, self.temporary, &Transfer::default())
                    .await?;
            let path = file
                .path()
                .to_str()
                .context("the cache path is not UTF-8")?;
            let image = ImageSource::Path(path.to_owned());
            original = Some(file);
            image
        };
        let request = AnalyzeImageRequest {
            file_id: source.id,
            source: image,
            run_faces: true,
            // Ente stores both results together and rejects one without the other.
            run_clip: true,
            run_pets: false,
            generate_face_crops: false,
            model_paths: assets::indexing_model_paths(
                &AssetStore::new(self.models),
                true,
                true,
                false,
                ModelFormat::Onnx,
            ),
        };
        let result = blocking(move || Ok(analyze_image(request)?)).await;
        drop(original);
        result
    }
}

fn is_about_the_picture(error: &anyhow::Error) -> bool {
    error.chain().any(|cause| {
        matches!(
            cause.downcast_ref::<MlError>(),
            Some(
                MlError::Decode(_)
                    | MlError::UnsupportedImage(_)
                    | MlError::ImageTooLarge(_)
                    | MlError::Image(_)
            )
        ) || cause.is::<ente_live_photo::Error>()
    })
}

/// Whether this one file cannot be fetched or decrypted, while others may well be.
fn is_about_the_file(error: &anyhow::Error) -> bool {
    error.chain().any(|cause| {
        if let Some(error) = cause.downcast_ref::<files::Error>() {
            return match error {
                files::Error::Http(error) => is_refused(error),
                files::Error::DownloadApiUnavailable(_)
                | files::Error::Crypto(_)
                | files::Error::Base64(_) => true,
                _ => false,
            };
        }
        cause.is::<crypto::Error>()
            || cause.is::<photos::NoThumbnail>()
            || cause.downcast_ref::<http::Error>().is_some_and(is_refused)
    })
}

fn is_refused(error: &http::Error) -> bool {
    match error {
        http::Error::Http { status, .. } | http::Error::Api { status, .. } => {
            matches!(status, 404 | 410)
        }
        // The storage provider answered, but not with the file.
        http::Error::Network(_) => {
            !error.is_retryable() && !error.is_connect() && !error.is_timeout()
        }
        http::Error::Parse(_) => false,
    }
}

fn indexed(analysis: AnalyzeImageResult) -> Indexed {
    Indexed {
        file_id: analysis.file_id,
        width: i64::from(analysis.decoded_image_size.width),
        height: i64::from(analysis.decoded_image_size.height),
        faces: analysis.faces.map(|faces| {
            faces
                .into_iter()
                .map(|face| IndexedFace {
                    face_id: face.face_id,
                    box_xyxy: face.detection.box_xyxy,
                    landmarks: face.detection.keypoints.to_vec(),
                    score: face.detection.score,
                    blur: face.blur_value,
                    embedding: face.embedding,
                })
                .collect()
        }),
        clip: analysis.clip.map(|clip| clip.embedding),
    }
}

pub fn delete_models(models: &Path) -> Result<()> {
    ente_ml::indexing::release_ml_runtime();
    match std::fs::remove_dir_all(models) {
        Err(error) if error.kind() != std::io::ErrorKind::NotFound => bail!(error),
        _ => Ok(()),
    }
}

pub fn models_directory(data: &Path) -> PathBuf {
    data.join("models")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn status(status: u16) -> http::Error {
        http::Error::Http {
            status,
            path: "/files".into(),
        }
    }

    #[test]
    fn only_errors_of_one_file_are_skipped() {
        for error in [
            files::Error::DownloadApiUnavailable(1).into(),
            files::Error::Http(status(404)).into(),
            status(410).into(),
            anyhow::Error::from(photos::NoThumbnail).context("file 1"),
        ] {
            assert!(is_about_the_file(&error), "{error:#}");
        }
        for error in [
            files::Error::Http(status(401)).into(),
            status(429).into(),
            status(503).into(),
            files::Error::Io(std::io::ErrorKind::StorageFull.into()).into(),
            anyhow::anyhow!("something else"),
        ] {
            assert!(!is_about_the_file(&error), "{error:#}");
        }
    }
}
