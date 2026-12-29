//! Pictures: downloading, decrypting, cropping faces, and the cache of all that.

use std::{
    fs, io,
    path::{Path, PathBuf},
    time::SystemTime,
};

use anyhow::{Context, Result};
use ente_core::{
    Session,
    crypto::{blob, stream::DecryptingWriter},
    http,
};
use ente_image::{BoundedDecodeOptions, ImageInput, decode_bounded, image_compression};
use ente_ml::face::thumbnail::{FaceBox, generate_face_thumbnails};
use futures_util::StreamExt;
use serde::Deserialize;

use crate::{
    connection::{Attempt, Transfer},
    error::is_offline,
    library::{MediaKind, Source},
};

const THUMBNAILS: &str = "thumbnails";
const PHOTOS: &str = "photos";
const FACES: &str = "faces";
/// Decrypted originals and half written pictures. Emptied on opening, as Android
/// may end the app before it has tidied up.
const TEMPORARY: &str = "temporary";

/// Large enough to zoom into, small enough for a phone to hold.
const PHOTO_MAX_SIDE: u32 = 3000;
const PHOTO_JPEG_QUALITY: u8 = 88;

/// Below this many pixels in the thumbnail, a face is cut from the original.
const MIN_FACE_SIDE_IN_THUMBNAIL: f32 = 64.0;

pub struct PhotoCache {
    directory: PathBuf,
}

impl PhotoCache {
    pub fn open(directory: PathBuf) -> Result<Self> {
        for name in [THUMBNAILS, PHOTOS, FACES] {
            fs::create_dir_all(directory.join(name))?;
        }
        empty(&directory.join(TEMPORARY))?;
        Ok(Self { directory })
    }

    fn path(&self, folder: &str, name: &str) -> PathBuf {
        self.directory.join(folder).join(format!("{name}.jpg"))
    }

    pub async fn thumbnail(&self, attempt: &Attempt<Session>, source: &Source) -> Result<PathBuf> {
        let path = self.path(THUMBNAILS, &source.id.to_string());
        if !touch(&path) {
            store(
                &path,
                &download_thumbnail(&attempt.with, source, &attempt.progress).await?,
            )?;
        }
        Ok(path)
    }

    /// A JPEG of the picture itself. Videos only have their thumbnail.
    pub async fn photo(&self, attempt: &Attempt<Session>, source: &Source) -> Result<PathBuf> {
        if source.kind == MediaKind::Video {
            return self.thumbnail(attempt, source).await;
        }
        let path = self.path(PHOTOS, &source.id.to_string());
        if !touch(&path) {
            let original = Original::download(
                &attempt.with,
                source,
                &self.directory.join(TEMPORARY),
                &attempt.progress,
            )
            .await?;
            let encode = blocking(move || {
                let decoded = decode(original.path())?;
                Ok(image_compression::compress_decoded_to_jpeg(
                    &decoded,
                    PHOTO_MAX_SIDE,
                    PHOTO_JPEG_QUALITY,
                )?)
            });
            let jpeg = attempt.progress.working(encode).await?;
            store(&path, &jpeg)?;
        }
        Ok(path)
    }

    pub fn cached_thumbnail(&self, file_id: i64) -> Option<PathBuf> {
        let path = self.path(THUMBNAILS, &file_id.to_string());
        touch(&path).then_some(path)
    }

    pub fn cached_photo(&self, file_id: i64, kind: MediaKind) -> Option<PathBuf> {
        if kind == MediaKind::Video {
            return self.cached_thumbnail(file_id);
        }
        let path = self.path(PHOTOS, &file_id.to_string());
        touch(&path).then_some(path)
    }

    pub fn cached_face(&self, face_id: &str) -> Option<PathBuf> {
        let path = self.path(FACES, face_id);
        touch(&path).then_some(path)
    }

    /// The face cut out of its picture. Uses the small thumbnail when the face is
    /// big enough in it, which saves most of the downloading.
    pub async fn face(
        &self,
        attempt: &Attempt<Session>,
        source: &Source,
        face_id: &str,
        bounds: FaceBox,
    ) -> Result<PathBuf> {
        if let Some(path) = self.cached_face(face_id) {
            return Ok(path);
        }
        let path = self.path(FACES, face_id);
        // Without a thumbnail there is still the original.
        let from_thumbnail = match self.thumbnail(attempt, source).await {
            Ok(thumbnail) => {
                let bounds = bounds.clone();
                attempt
                    .progress
                    .working(blocking(move || crop(&thumbnail, &bounds)))
                    .await
            }
            // The original would fail as well, after minutes of trying.
            Err(error) if is_offline(&error) => return Err(error),
            Err(error) => Err(error),
        };
        let sharp_enough = matches!(&from_thumbnail,
            Ok((_, side)) if *side >= MIN_FACE_SIDE_IN_THUMBNAIL);
        let jpeg = if sharp_enough || source.kind == MediaKind::Video {
            from_thumbnail?.0
        } else {
            let cut = async {
                let photo = self.photo(attempt, source).await?;
                attempt
                    .progress
                    .working(blocking(move || crop(&photo, &bounds)))
                    .await
            };
            match (cut.await, from_thumbnail) {
                (Ok((jpeg, _)), _) => jpeg,
                // Kept as the face from now on, so only if there is no hope of a
                // better one.
                (Err(error), _) if is_offline(&error) => return Err(error),
                // A blurry face is better than none.
                (Err(_), Ok((jpeg, _))) => jpeg,
                (Err(error), Err(_)) => return Err(error),
            }
        };
        store(&path, &jpeg)?;
        Ok(path)
    }

    /// The face as it is in the thumbnail: soon there, but blurry if it is small.
    pub async fn quick_face(
        &self,
        attempt: &Attempt<Session>,
        source: &Source,
        face_id: &str,
        bounds: FaceBox,
    ) -> Result<PathBuf> {
        let blurry = self.path(FACES, &format!("{face_id}.blurry"));
        if touch(&blurry) {
            return Ok(blurry);
        }
        let thumbnail = self.thumbnail(attempt, source).await?;
        let (jpeg, side) = attempt
            .progress
            .working(blocking(move || crop(&thumbnail, &bounds)))
            .await?;
        let path = if side >= MIN_FACE_SIDE_IN_THUMBNAIL || source.kind == MediaKind::Video {
            self.path(FACES, face_id)
        } else {
            blurry
        };
        store(&path, &jpeg)?;
        Ok(path)
    }

    pub fn size(&self) -> u64 {
        directory_size(&self.directory)
    }

    pub fn clear(&self) -> Result<()> {
        for (path, ..) in self.entries() {
            remove(&path)?;
        }
        Ok(())
    }

    /// Deletes everything, unfinished work included. The cache must not be used
    /// afterwards.
    pub fn delete(&self) -> Result<()> {
        delete_directory(&self.directory)
    }

    /// Deletes the least recently used pictures until the cache fits.
    pub fn prune(&self, limit: u64) -> Result<()> {
        let mut entries = self.entries();
        let mut total: u64 = entries.iter().map(|(_, size, _)| size).sum();
        entries.sort_by_key(|(_, _, used)| *used);
        for (path, size, _) in entries {
            if total <= limit {
                break;
            }
            remove(&path)?;
            total -= size;
        }
        Ok(())
    }

    fn entries(&self) -> Vec<(PathBuf, u64, SystemTime)> {
        [THUMBNAILS, PHOTOS, FACES]
            .iter()
            .filter_map(|name| fs::read_dir(self.directory.join(name)).ok())
            .flatten()
            .filter_map(|entry| {
                let entry = entry.ok()?;
                let metadata = entry.metadata().ok()?;
                let used = metadata.modified().unwrap_or(SystemTime::UNIX_EPOCH);
                Some((entry.path(), metadata.len(), used))
            })
            .collect()
    }
}

/// A decrypted original on disk, deleted when dropped.
pub struct Original {
    _directory: tempfile::TempDir,
    path: PathBuf,
}

impl Original {
    pub async fn download(
        session: &Session,
        source: &Source,
        parent: &Path,
        progress: &Transfer,
    ) -> Result<Self> {
        let directory = tempfile::tempdir_in(parent)?;
        let path = directory.path().join("original");
        // As Ente's crate does it, but that does not tell what has arrived.
        http::retry_if(
            http::RetryProfile::Background,
            || async {
                let output = fs::File::create(&path)?;
                let mut output = DecryptingWriter::new(&source.file_header, &source.key, output);
                let address = format!("/files/download/v3/{}", source.id);
                fetch(
                    session,
                    &address,
                    progress,
                    |bytes| Ok(output.write(bytes)?),
                )
                .await?;
                output.finish()?;
                Ok(())
            },
            is_retryable,
        )
        .await?;
        let path = if source.kind == MediaKind::LivePhoto {
            ente_live_photo::extract_to_directory(&path, directory.path())?
                .image
                .path
        } else {
            path
        };
        Ok(Self {
            _directory: directory,
            path,
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }
}

#[derive(Debug)]
pub struct NoThumbnail;

impl std::fmt::Display for NoThumbnail {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("the file has no thumbnail")
    }
}

impl std::error::Error for NoThumbnail {}

pub async fn download_thumbnail(
    session: &Session,
    source: &Source,
    progress: &Transfer,
) -> Result<Vec<u8>> {
    let header = source.thumbnail_header.as_ref().ok_or(NoThumbnail)?;
    let encrypted = http::retry_if(
        http::RetryProfile::Interactive,
        || async {
            let mut encrypted = Vec::new();
            let address = format!("/files/thumbnail/v3/{}", source.id);
            fetch(session, &address, progress, |bytes| {
                encrypted.extend_from_slice(bytes);
                Ok(())
            })
            .await?;
            Ok(encrypted)
        },
        is_retryable,
    )
    .await?;
    Ok(blob::decrypt(&encrypted, header, &source.key)?)
}

fn is_retryable(error: &anyhow::Error) -> bool {
    error
        .downcast_ref::<http::Error>()
        .is_some_and(http::Error::is_retryable)
}

/// Passes on what is stored at the signed address that the server gives out.
async fn fetch(
    session: &Session,
    address: &str,
    progress: &Transfer,
    mut take: impl FnMut(&[u8]) -> Result<()>,
) -> Result<()> {
    #[derive(Deserialize)]
    struct Signed {
        url: String,
    }
    let answer = session.api.get(address).send().await?;
    let signed: Signed = answer.error_for_code().await?.json().await?;
    // The signed address belongs to the storage provider, so it must not get the
    // account's token: use the bare client.
    let stored = session.api.http().get(&signed.url).send().await?;
    let mut body = std::pin::pin!(stored.error_for_status()?.bytes_stream());
    while let Some(bytes) = body.next().await {
        let bytes = bytes?;
        progress.arrived(bytes.len());
        take(&bytes)?;
    }
    Ok(())
}

fn decode(path: &Path) -> Result<ente_image::DecodedImage> {
    let path = path.to_str().context("the cache path is not UTF-8")?;
    Ok(decode_bounded(ImageInput::Path(path), BoundedDecodeOptions::default())?.image)
}

/// The cropped face as JPEG, and how many source pixels its shorter side has.
fn crop(image: &Path, bounds: &FaceBox) -> Result<(Vec<u8>, f32)> {
    let decoded = decode(image)?;
    let side = (bounds.width * decoded.dimensions.width as f32)
        .min(bounds.height * decoded.dimensions.height as f32);
    let jpeg = generate_face_thumbnails(&decoded, std::slice::from_ref(bounds))?
        .pop()
        .context("no face was cut out")?;
    Ok((jpeg, side))
}

pub async fn blocking<T: Send + 'static>(
    work: impl FnOnce() -> Result<T> + Send + 'static,
) -> Result<T> {
    tokio::task::spawn_blocking(work).await?
}

/// Whether the file is there; if so, marks it as just used.
fn touch(path: &Path) -> bool {
    match fs::File::open(path) {
        Ok(file) => {
            let _ = file.set_modified(SystemTime::now());
            true
        }
        Err(_) => false,
    }
}

/// Written elsewhere and moved, so that a half written picture is never seen.
fn store(path: &Path, bytes: &[u8]) -> Result<()> {
    let cache = path
        .parent()
        .and_then(Path::parent)
        .context("the cache path has a folder")?;
    let mut file = tempfile::NamedTempFile::new_in(cache.join(TEMPORARY))?;
    io::Write::write_all(&mut file, bytes)?;
    file.persist(path)?;
    Ok(())
}

fn remove(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
        _ => Ok(()),
    }
}

/// Deletes a folder with everything in it, if it is there.
pub fn delete_directory(directory: &Path) -> Result<()> {
    match fs::remove_dir_all(directory) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error.into()),
        _ => Ok(()),
    }
}

/// Makes sure that the folder is there and has nothing in it.
pub fn empty(directory: &Path) -> Result<()> {
    delete_directory(directory)?;
    Ok(fs::create_dir_all(directory)?)
}

pub fn directory_size(directory: &Path) -> u64 {
    let Ok(entries) = fs::read_dir(directory) else {
        return 0;
    };
    entries
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let metadata = entry.metadata().ok()?;
            Some(if metadata.is_dir() {
                directory_size(&entry.path())
            } else {
                metadata.len()
            })
        })
        .sum()
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;

    #[test]
    fn pruning_drops_the_least_recently_used() {
        let dir = tempfile::tempdir().unwrap();
        let cache = PhotoCache::open(dir.path().to_owned()).unwrap();
        for (name, age) in [("old", 300), ("used", 200), ("new", 100)] {
            let path = cache.path(FACES, name);
            store(&path, &[0; 100]).unwrap();
            fs::File::options()
                .write(true)
                .open(&path)
                .unwrap()
                .set_modified(SystemTime::now() - Duration::from_secs(age))
                .unwrap();
        }
        assert_eq!(cache.size(), 300);
        cache.prune(300).unwrap();
        assert!(cache.path(FACES, "old").exists());
        assert!(cache.cached_face("old").is_some());
        cache.prune(150).unwrap();
        assert!(cache.path(FACES, "old").exists(), "it was just used");
        assert!(!cache.path(FACES, "used").exists());
        assert!(!cache.path(FACES, "new").exists());
        cache.clear().unwrap();
        assert_eq!(cache.size(), 0);
    }

    #[test]
    fn leftovers_of_a_killed_app_are_deleted() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().join("pictures");
        let cache = PhotoCache::open(root.clone()).unwrap();
        store(&cache.path(FACES, "kept"), &[0; 100]).unwrap();
        let leftover = root.join(TEMPORARY).join("abc");
        fs::create_dir(&leftover).unwrap();
        fs::write(leftover.join("original"), [0; 100]).unwrap();

        let cache = PhotoCache::open(root.clone()).unwrap();
        assert!(!leftover.exists());
        assert!(cache.cached_face("kept").is_some());
        cache.delete().unwrap();
        cache.delete().unwrap();
        assert!(!root.exists());
    }

    #[test]
    fn crops_report_the_face_size_in_pixels() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("a.jpg");
        image::RgbImage::from_pixel(400, 200, image::Rgb([200, 80, 20]))
            .save(&path)
            .unwrap();
        let bounds = FaceBox {
            x: 0.25,
            y: 0.25,
            width: 0.25,
            height: 0.4,
        };
        let (jpeg, side) = crop(&path, &bounds).unwrap();
        assert!((side - 80.0).abs() < 0.01);
        assert!(image::load_from_memory(&jpeg).is_ok());
    }
}
