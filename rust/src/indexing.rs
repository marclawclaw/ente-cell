//! Running Ente's face recognition on this device, for files no Ente app has
//! processed yet. Results are uploaded encrypted, like Ente's own apps do, so
//! every other device gets them too.

use std::{
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};

use anyhow::{Context, Result, bail};
use ente_assets::AssetStore;
use ente_core::Session;
use ente_ml::{
    assets::{self, ModelFormat},
    error::MlError,
    indexing::{AnalyzeImageRequest, AnalyzeImageResult, ImageSource, analyze_image},
};
use ente_photos::{
    ml_commit::{self, Indexed, IndexedFace, Upload},
    ml_data::{self, FETCH_LIMIT, Hydrated, Wanted},
    ml_db::FACE_ML_VERSION,
    ml_store::MlStore,
};
use rusqlite::params;

use crate::{
    account::USER_AGENT,
    library::{Library, MediaKind, Source},
    photos::{self, Original, blocking},
};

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
        assets::download_mobile_models(
            &AssetStore::new(self.models),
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
        )
        .await
        .context("the face recognition models could not be downloaded")?;

        let mut done = 0;
        let mut processed = 0;
        progress(Progress::Files { done, total });
        for batch in files.chunks(FETCH_LIMIT.min(50)) {
            for (id, remote) in self.check_server(batch).await? {
                if self.cancelled.load(Ordering::Relaxed) {
                    return Ok(processed);
                }
                match remote {
                    // Another device got there first; `hydrate` has stored it.
                    Hydrated::Found {
                        stored_faces: true, ..
                    }
                    | Hydrated::Unavailable
                    | Hydrated::Unreadable(_) => {}
                    Hydrated::Found { json, .. } => {
                        processed += usize::from(self.index(id, json).await?);
                    }
                    Hydrated::Absent => processed += usize::from(self.index(id, None).await?),
                }
                done += 1;
                progress(Progress::Files { done, total });
            }
        }
        Ok(processed)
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
    /// skipped from now on; anything else is an error that stops the run.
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
            ImageSource::Bytes(photos::download_thumbnail(self.session, source).await?)
        } else {
            let file = Original::download(self.session, source, self.temporary).await?;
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
