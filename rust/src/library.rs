//! A local copy of the album and file metadata the game needs, kept up to date
//! with Ente's incremental diffs.

use std::{
    collections::{HashMap, HashSet},
    path::Path,
    sync::{
        Mutex, MutexGuard, PoisonError,
        atomic::{AtomicBool, Ordering},
    },
};

use anyhow::Result;
use ente_core::{
    Session, b64,
    crypto::{Header, Key},
};
use ente_photos::{
    collections::{self, Collection, Kind as AlbumKind, Visibility},
    files::{self, File, Kind, RemoteFile},
};
use rusqlite::{Connection, OptionalExtension, Params, Transaction, params, params_from_iter};

const SCHEMA: &str = "
    CREATE TABLE IF NOT EXISTS meta (name TEXT PRIMARY KEY, value INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS albums (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        key TEXT NOT NULL,
        hidden INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        files_cursor INTEGER NOT NULL DEFAULT 0,
        files_synced_to INTEGER NOT NULL DEFAULT -1,
        owner_id INTEGER,
        kind TEXT
    );
    CREATE TABLE IF NOT EXISTS files (
        album_id INTEGER NOT NULL,
        id INTEGER NOT NULL,
        owner_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        kind INTEGER NOT NULL,
        taken_at INTEGER NOT NULL,
        caption TEXT,
        latitude REAL,
        longitude REAL,
        hidden INTEGER NOT NULL,
        key TEXT NOT NULL,
        file_header TEXT NOT NULL,
        thumbnail_header TEXT,
        PRIMARY KEY (album_id, id)
    ) WITHOUT ROWID;
    CREATE INDEX IF NOT EXISTS files_by_id ON files(id);
    CREATE TABLE IF NOT EXISTS ml_pending (id INTEGER PRIMARY KEY, size INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS index_failures (id INTEGER PRIMARY KEY, reason TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS people (
        id TEXT PRIMARY KEY,
        updated_at INTEGER NOT NULL,
        data TEXT NOT NULL
    );
";

const ALBUMS_CURSOR: &str = "albums_cursor";
const ID_BATCH: usize = 500;

/// A file counts as hidden if it is itself hidden or sits in any hidden album.
const NOT_HIDDEN: &str = "NOT EXISTS (
    SELECT 1 FROM files h LEFT JOIN albums a ON a.id = h.album_id
    WHERE h.id = f.id AND (h.hidden OR a.hidden))";

pub struct Library {
    connection: Mutex<Connection>,
    include_hidden: AtomicBool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MediaKind {
    Image,
    Video,
    LivePhoto,
}

/// What is needed to download and decrypt one file.
pub struct Source {
    pub id: i64,
    pub kind: MediaKind,
    pub key: Key,
    pub file_header: Header,
    pub thumbnail_header: Option<Header>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct FileInfo {
    pub id: i64,
    pub name: String,
    pub kind: MediaKind,
    pub taken_at: i64,
    pub caption: Option<String>,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    /// Without that of the favourites.
    pub albums: Vec<String>,
    /// Whether it belongs to this user, and was not shared by somebody else.
    pub owned: bool,
    pub favourite: bool,
    /// Only if hidden files are included.
    pub hidden: bool,
}

/// What is needed to put files into an album.
pub struct Album {
    pub id: i64,
    pub key: Key,
}

impl Library {
    pub fn open(path: &Path) -> Result<Self> {
        let connection = Connection::open(path)?;
        connection.pragma_update(None, "journal_mode", "WAL")?;
        connection.pragma_update(None, "synchronous", "NORMAL")?;
        connection.execute_batch(SCHEMA)?;
        add_album_kinds(&connection)?;
        Ok(Self {
            connection: Mutex::new(connection),
            include_hidden: AtomicBool::new(false),
        })
    }

    /// Whether hidden files count as visible. They do not at first.
    pub fn include_hidden(&self, include: bool) {
        self.include_hidden.store(include, Ordering::Relaxed);
    }

    /// The condition for a file `f` to be visible to the player.
    fn visible(&self) -> &'static str {
        if self.include_hidden.load(Ordering::Relaxed) {
            "TRUE"
        } else {
            NOT_HIDDEN
        }
    }

    pub fn db(&self) -> MutexGuard<'_, Connection> {
        self.connection
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    pub fn cursor(&self, name: &str) -> Result<Option<i64>> {
        Ok(self
            .db()
            .query_row("SELECT value FROM meta WHERE name=?1", [name], |row| {
                row.get(0)
            })
            .optional()?)
    }

    pub fn write<T>(&self, work: impl FnOnce(&Transaction<'_>) -> Result<T>) -> Result<T> {
        let mut db = self.db();
        let transaction = db.transaction()?;
        let result = work(&transaction)?;
        transaction.commit()?;
        Ok(result)
    }

    /// Brings albums and files up to date. `progress` gets (albums done, albums to do).
    pub async fn sync(
        &self,
        session: &Session,
        mut progress: impl FnMut(usize, usize) + Send,
    ) -> Result<()> {
        let since = self.cursor(ALBUMS_CURSOR)?.unwrap_or(0);
        self.sync_albums(session, since).await?;
        if self.lacks_album_kinds()? {
            // Only after the changes: a full list does not say what was deleted.
            self.sync_albums(session, 0).await?;
            self.db()
                .execute("UPDATE albums SET kind='' WHERE kind IS NULL", [])?;
        }
        let due = self.albums_to_sync()?;
        for (done, album) in due.iter().enumerate() {
            progress(done, due.len());
            self.sync_files(session, album).await?;
        }
        progress(due.len(), due.len());
        Ok(())
    }

    /// Whether some albums were read by a version that did not keep their kind.
    fn lacks_album_kinds(&self) -> Result<bool> {
        Ok(self.db().query_row(
            "SELECT EXISTS (SELECT 1 FROM albums WHERE kind IS NULL)",
            [],
            |row| row.get(0),
        )?)
    }

    async fn sync_albums(&self, session: &Session, since: i64) -> Result<()> {
        let page = ente_collections::client::diff(session, since).await?;
        let mut opened = Vec::new();
        let mut deleted = Vec::new();
        for remote in &page.collections {
            if remote.is_deleted() {
                deleted.push(remote.id);
                continue;
            }
            let album = collections::decrypt(remote, session)
                .map_err(anyhow::Error::from)
                .and_then(|(key, documents)| {
                    Ok(collections::interpret(
                        remote,
                        &key,
                        &documents,
                        session.user_id,
                    )?)
                });
            match album {
                Ok(album) => opened.push(album),
                Err(error) => log::warn!("album {} is not readable: {error:#}", remote.id),
            }
        }
        self.write(|tx| {
            for id in deleted {
                tx.execute("DELETE FROM albums WHERE id=?1", [id])?;
                tx.execute("DELETE FROM files WHERE album_id=?1", [id])?;
            }
            for album in &opened {
                save_album(tx, album)?;
            }
            set_cursor(tx, ALBUMS_CURSOR, page.cursor)
        })
    }

    fn albums_to_sync(&self) -> Result<Vec<DueAlbum>> {
        let db = self.db();
        let mut statement = db.prepare(
            "SELECT id,key,files_cursor,updated_at FROM albums
             WHERE files_synced_to < updated_at ORDER BY id",
        )?;
        let rows = statement
            .query_map([], |row| {
                Ok((
                    row.get(0)?,
                    row.get::<_, String>(1)?,
                    row.get(2)?,
                    row.get(3)?,
                ))
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        rows.into_iter()
            .map(|(id, key, cursor, updated_at)| {
                Ok(DueAlbum {
                    id,
                    key: decode_key(&key)?,
                    cursor,
                    updated_at,
                })
            })
            .collect()
    }

    async fn sync_files(&self, session: &Session, album: &DueAlbum) -> Result<()> {
        let mut pages = ente_collections::client::file_pages(session, album.id, album.cursor);
        while let Some(page) = pages.next().await? {
            self.write(|tx| {
                for remote in &page.files {
                    if remote.is_deleted() {
                        tx.execute(
                            "DELETE FROM files WHERE album_id=?1 AND id=?2",
                            [album.id, remote.id],
                        )?;
                        continue;
                    }
                    let file = files::decrypt(remote, &album.key).and_then(|(key, documents)| {
                        files::interpret(remote, &key, &documents, session.user_id)
                    });
                    match file {
                        Ok(file) => save_file(tx, album.id, remote, &file)?,
                        Err(error) => log::warn!("file {} is not readable: {error}", remote.id),
                    }
                }
                tx.execute(
                    "UPDATE albums SET files_cursor=?1,
                     files_synced_to=CASE WHEN ?2 THEN files_synced_to ELSE ?3 END WHERE id=?4",
                    params![page.cursor, page.has_more, album.updated_at, album.id],
                )?;
                Ok(())
            })?;
        }
        Ok(())
    }

    /// Creation time of every known file, hidden ones included: clustering drops
    /// the faces of files it is not told about.
    pub fn creation_times(&self) -> Result<HashMap<i64, i64>> {
        let db = self.db();
        let mut statement = db.prepare("SELECT id,taken_at FROM files")?;
        Ok(statement
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
            .collect::<rusqlite::Result<_>>()?)
    }

    pub fn visible_ids(&self) -> Result<HashSet<i64>> {
        let db = self.db();
        let mut statement = db.prepare(&format!(
            "SELECT DISTINCT f.id FROM files f WHERE {}",
            self.visible()
        ))?;
        Ok(statement
            .query_map([], |row| row.get(0))?
            .collect::<rusqlite::Result<_>>()?)
    }

    /// Visible files of this user, newest first, that have not failed before.
    pub fn indexable(&self, user_id: i64) -> Result<Vec<i64>> {
        let db = self.db();
        let mut statement = db.prepare(&format!(
            "SELECT f.id FROM files f WHERE f.owner_id=?1 AND {}
             AND f.id NOT IN (SELECT id FROM index_failures)
             AND f.id NOT IN (SELECT id FROM ml_pending)
             GROUP BY f.id ORDER BY max(f.taken_at) DESC",
            self.visible()
        ))?;
        Ok(statement
            .query_map([user_id], |row| row.get(0))?
            .collect::<rusqlite::Result<_>>()?)
    }

    pub fn count_owned(&self, user_id: i64) -> Result<usize> {
        Ok(self.db().query_row(
            &format!(
                "SELECT count(DISTINCT f.id) FROM files f WHERE f.owner_id=?1 AND {}",
                self.visible()
            ),
            [user_id],
            |row| row.get::<_, i64>(0),
        )? as usize)
    }

    pub fn count_failures(&self) -> Result<usize> {
        Ok(self
            .db()
            .query_row("SELECT count(*) FROM index_failures", [], |row| {
                row.get::<_, i64>(0)
            })? as usize)
    }

    pub fn source(&self, id: i64) -> Result<Option<Source>> {
        let row = self
            .db()
            .query_row(
                "SELECT kind,key,file_header,thumbnail_header FROM files WHERE id=?1 LIMIT 1",
                [id],
                |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, Option<String>>(3)?,
                    ))
                },
            )
            .optional()?;
        row.map(|(kind, key, file, thumbnail)| {
            Ok(Source {
                id,
                kind: kind_from(kind),
                key: decode_key(&key)?,
                file_header: decode_header(&file)?,
                thumbnail_header: thumbnail.as_deref().map(decode_header).transpose()?,
            })
        })
        .transpose()
    }

    pub fn keys(&self, ids: &[i64]) -> Result<HashMap<i64, Key>> {
        let db = self.db();
        let mut keys = HashMap::with_capacity(ids.len());
        for batch in ids.chunks(ID_BATCH) {
            let mut statement = db.prepare(&format!(
                "SELECT id,key FROM files WHERE id IN ({}) GROUP BY id",
                placeholders(batch.len())
            ))?;
            for row in statement.query_map(params_from_iter(batch), |row| {
                Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
            })? {
                let (id, key) = row?;
                keys.insert(id, decode_key(&key)?);
            }
        }
        Ok(keys)
    }

    /// The album of a kind that a user has only one of.
    pub fn own_album(&self, user_id: i64, kind: AlbumKind) -> Result<Option<Album>> {
        self.album(
            "SELECT id,key FROM albums WHERE owner_id=?1 AND kind=?2 LIMIT 1",
            params![user_id, kind.name()],
        )
    }

    /// An ordinary album of this user that has the file, if there is one.
    pub fn other_album_of(&self, user_id: i64, file_id: i64) -> Result<Option<Album>> {
        self.album(
            "SELECT a.id,a.key FROM albums a JOIN files f ON f.album_id=a.id
             WHERE a.owner_id=?1 AND f.id=?2 AND a.kind NOT IN ('favorites','uncategorized')
             ORDER BY a.id LIMIT 1",
            params![user_id, file_id],
        )
    }

    fn album(&self, query: &str, values: impl Params) -> Result<Option<Album>> {
        self.db()
            .query_row(query, values, |row| {
                Ok((row.get(0)?, row.get::<_, String>(1)?))
            })
            .optional()?
            .map(|(id, key)| {
                Ok(Album {
                    id,
                    key: decode_key(&key)?,
                })
            })
            .transpose()
    }

    pub fn is_in(&self, album_id: i64, file_id: i64) -> Result<bool> {
        Ok(self.db().query_row(
            "SELECT EXISTS (SELECT 1 FROM files WHERE album_id=?1 AND id=?2)",
            [album_id, file_id],
            |row| row.get(0),
        )?)
    }

    pub fn is_hidden(&self, file_id: i64) -> Result<bool> {
        Ok(self.db().query_row(
            &format!("SELECT EXISTS (SELECT 1 FROM files f WHERE f.id=?1 AND NOT {NOT_HIDDEN})"),
            [file_id],
            |row| row.get(0),
        )?)
    }

    pub fn owner_of(&self, file_id: i64) -> Result<Option<i64>> {
        Ok(self
            .db()
            .query_row(
                "SELECT owner_id FROM files WHERE id=?1 LIMIT 1",
                [file_id],
                |row| row.get(0),
            )
            .optional()?)
    }

    /// Details of the visible files among `ids`, newest first.
    pub fn infos(&self, ids: &[i64], user_id: i64) -> Result<Vec<FileInfo>> {
        let db = self.db();
        let mut infos: HashMap<i64, FileInfo> = HashMap::new();
        for batch in ids.chunks(ID_BATCH) {
            let mut statement = db.prepare(&format!(
                "SELECT f.id,f.name,f.kind,f.taken_at,f.caption,f.latitude,f.longitude,a.name,
                 f.owner_id,a.kind='favorites' AND a.owner_id=f.owner_id,
                 NOT {NOT_HIDDEN}
                 FROM files f LEFT JOIN albums a ON a.id=f.album_id
                 WHERE f.id IN ({}) AND {} ORDER BY a.name",
                placeholders(batch.len()),
                self.visible()
            ))?;
            let mut rows = statement.query(params_from_iter(batch))?;
            while let Some(row) = rows.next()? {
                let id = row.get(0)?;
                let album: Option<String> = row.get(7)?;
                let info = match infos.entry(id) {
                    std::collections::hash_map::Entry::Occupied(entry) => entry.into_mut(),
                    std::collections::hash_map::Entry::Vacant(entry) => entry.insert(FileInfo {
                        id,
                        name: row.get(1)?,
                        kind: kind_from(row.get(2)?),
                        taken_at: row.get(3)?,
                        caption: row.get(4)?,
                        latitude: row.get(5)?,
                        longitude: row.get(6)?,
                        albums: Vec::new(),
                        owned: row.get::<_, i64>(8)? == user_id,
                        favourite: false,
                        hidden: row.get(10)?,
                    }),
                };
                // Those of other users do not count.
                let favourites: Option<bool> = row.get(9)?;
                if info.owned && favourites == Some(true) {
                    info.favourite = true;
                } else {
                    info.albums.extend(album);
                }
            }
        }
        let mut infos: Vec<_> = infos.into_values().collect();
        infos.sort_by_key(|info| (std::cmp::Reverse(info.taken_at), info.id));
        Ok(infos)
    }
}

struct DueAlbum {
    id: i64,
    key: Key,
    cursor: i64,
    updated_at: i64,
}

pub fn set_cursor(tx: &Transaction<'_>, name: &str, value: i64) -> Result<()> {
    tx.execute(
        "INSERT INTO meta VALUES(?1,?2) ON CONFLICT(name) DO UPDATE SET value=excluded.value",
        params![name, value],
    )?;
    Ok(())
}

/// For libraries made before version 0.6.0. The next sync fills them in.
fn add_album_kinds(connection: &Connection) -> Result<()> {
    let known: bool = connection.query_row(
        "SELECT EXISTS (SELECT 1 FROM pragma_table_info('albums') WHERE name='kind')",
        [],
        |row| row.get(0),
    )?;
    if !known {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE albums ADD COLUMN owner_id INTEGER;
             ALTER TABLE albums ADD COLUMN kind TEXT;
             COMMIT;",
        )?;
    }
    Ok(())
}

fn save_album(tx: &Transaction<'_>, album: &Collection) -> Result<()> {
    tx.execute(
        "INSERT INTO albums(id,name,key,hidden,updated_at,owner_id,kind)
         VALUES(?1,?2,?3,?4,?5,?6,?7)
         ON CONFLICT(id) DO UPDATE SET name=excluded.name,key=excluded.key,
         hidden=excluded.hidden,updated_at=excluded.updated_at,
         owner_id=excluded.owner_id,kind=excluded.kind",
        params![
            album.id,
            album.name,
            b64::encode(album.key.as_bytes()),
            matches!(album.visibility, Visibility::Hidden),
            album.updated_at_micros,
            album.owner_id,
            album.kind.name(),
        ],
    )?;
    Ok(())
}

fn save_file(tx: &Transaction<'_>, album: i64, remote: &RemoteFile, file: &File) -> Result<()> {
    let kind = match file.kind {
        Kind::Image => MediaKind::Image,
        Kind::Video => MediaKind::Video,
        Kind::LivePhoto => MediaKind::LivePhoto,
        Kind::Unknown => return Ok(()),
    };
    tx.prepare_cached(
        "INSERT OR REPLACE INTO files VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13)",
    )?
    .execute(params![
        album,
        file.id,
        file.owner_id,
        file.name,
        kind as i64,
        file.created_at_micros,
        file.caption,
        file.location.as_ref().map(|location| location.latitude),
        file.location.as_ref().map(|location| location.longitude),
        matches!(file.visibility, Some(Visibility::Hidden)),
        b64::encode(file.key.as_bytes()),
        b64::encode(file.header.as_bytes()),
        remote.thumbnail_decryption_header(),
    ])?;
    Ok(())
}

fn kind_from(value: i64) -> MediaKind {
    match value {
        1 => MediaKind::Video,
        2 => MediaKind::LivePhoto,
        _ => MediaKind::Image,
    }
}

fn decode_key(text: &str) -> Result<Key> {
    Ok(Key::try_from_slice(&b64::decode(text)?)?)
}

fn decode_header(text: &str) -> Result<Header> {
    Ok(Header::try_from_slice(&b64::decode(text)?)?)
}

fn placeholders(count: usize) -> String {
    vec!["?"; count].join(",")
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    pub(crate) fn library() -> (tempfile::TempDir, Library) {
        let dir = tempfile::tempdir().unwrap();
        let library = Library::open(&dir.path().join("library.db")).unwrap();
        (dir, library)
    }

    pub(crate) fn add_album(library: &Library, id: i64, name: &str, hidden: bool) {
        library
            .db()
            .execute(
                "INSERT INTO albums(id,name,key,hidden,updated_at) VALUES(?1,?2,'',?3,1)",
                params![id, name, hidden],
            )
            .unwrap();
    }

    pub(crate) fn add_file(library: &Library, album: i64, id: i64, taken_at: i64) {
        let key = b64::encode(Key::generate().as_bytes());
        library
            .db()
            .execute(
                "INSERT INTO files VALUES(?1,?2,7,?3,0,?4,NULL,NULL,NULL,0,?5,'',NULL)",
                params![album, id, format!("{id}.jpg"), taken_at, key],
            )
            .unwrap();
    }

    #[test]
    fn a_file_in_any_hidden_album_is_hidden() {
        let (_dir, library) = library();
        add_album(&library, 1, "Beach", false);
        add_album(&library, 2, "Secret", true);
        add_album(&library, 3, "Aunties", false);
        add_file(&library, 1, 10, 5);
        add_file(&library, 3, 10, 5);
        add_file(&library, 1, 11, 9);
        add_file(&library, 1, 12, 1);
        add_file(&library, 2, 12, 1);

        assert_eq!(library.visible_ids().unwrap(), HashSet::from([10, 11]));
        let hidden = [10, 11, 12, 99].map(|id| library.is_hidden(id).unwrap());
        assert_eq!(hidden, [false, false, true, false]);
        assert_eq!(library.indexable(7).unwrap(), [11, 10]);
        assert_eq!(library.count_owned(7).unwrap(), 2);
        assert_eq!(library.creation_times().unwrap().len(), 3);

        let infos = library.infos(&[10, 11, 12, 99], 7).unwrap();
        assert_eq!(
            infos.iter().map(|info| info.id).collect::<Vec<_>>(),
            [11, 10]
        );
        assert_eq!(infos[1].albums, ["Aunties", "Beach"]);

        library.include_hidden(true);
        assert_eq!(library.visible_ids().unwrap(), HashSet::from([10, 11, 12]));
        assert_eq!(library.indexable(7).unwrap(), [11, 10, 12]);
        assert_eq!(library.count_owned(7).unwrap(), 3);
        let infos = library.infos(&[10, 11, 12, 99], 7).unwrap();
        let found: Vec<_> = infos.iter().map(|info| (info.id, info.hidden)).collect();
        assert_eq!(found, [(11, false), (10, false), (12, true)]);
    }

    #[test]
    fn favourites_are_the_files_in_the_users_own_special_album() {
        let (_dir, library) = library();
        let kinds = [
            (1, "Beach", 7, "album"),
            (2, "Favorites", 7, "favorites"),
            (3, "Favorites", 8, "favorites"),
            (4, "Uncategorized", 7, "uncategorized"),
        ];
        let key = b64::encode(Key::generate().as_bytes());
        for (id, name, owner, kind) in kinds {
            add_album(&library, id, name, false);
            library
                .db()
                .execute(
                    "UPDATE albums SET key=?1,owner_id=?2,kind=?3 WHERE id=?4",
                    params![key, owner, kind, id],
                )
                .unwrap();
        }
        for (album, file) in [(1, 10), (2, 10), (2, 11), (4, 11), (3, 12)] {
            add_file(&library, album, file, file);
        }

        let infos = library.infos(&[10, 11, 12], 7).unwrap();
        let found: Vec<_> = infos
            .iter()
            .map(|info| (info.id, info.favourite, info.albums.join(",")))
            .collect();
        assert_eq!(
            found,
            [
                (12, false, "Favorites".into()),
                (11, true, "Uncategorized".into()),
                (10, true, "Beach".into()),
            ]
        );
        // Somebody else sees the same files as shared ones.
        let shared = library.infos(&[10], 8).unwrap();
        assert!(!shared[0].owned && !shared[0].favourite);

        let own = library.own_album(7, AlbumKind::Favorites).unwrap();
        assert_eq!(own.unwrap().id, 2);
        let home = |file| library.other_album_of(7, file).unwrap().map(|a| a.id);
        assert_eq!((home(10), home(11)), (Some(1), None));
    }

    #[test]
    fn libraries_of_older_versions_get_the_kinds_of_albums() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("library.db");
        Connection::open(&path)
            .unwrap()
            .execute_batch(
                "CREATE TABLE albums (
                    id INTEGER PRIMARY KEY, name TEXT NOT NULL, key TEXT NOT NULL,
                    hidden INTEGER NOT NULL, updated_at INTEGER NOT NULL,
                    files_cursor INTEGER NOT NULL DEFAULT 0,
                    files_synced_to INTEGER NOT NULL DEFAULT -1);
                 INSERT INTO albums(id,name,key,hidden,updated_at) VALUES(1,'Beach','',0,5);",
            )
            .unwrap();
        for _ in 0..2 {
            let library = Library::open(&path).unwrap();
            assert!(library.lacks_album_kinds().unwrap());
        }
    }

    #[test]
    fn failed_and_pending_files_are_not_indexed_again() {
        let (_dir, library) = library();
        add_album(&library, 1, "Beach", false);
        for id in 1..=3 {
            add_file(&library, 1, id, id);
        }
        library
            .db()
            .execute_batch(
                "INSERT INTO index_failures VALUES(1,'bad'); INSERT INTO ml_pending VALUES(2,1);",
            )
            .unwrap();
        assert_eq!(library.indexable(7).unwrap(), [3]);
        assert_eq!(library.indexable(8).unwrap(), Vec::<i64>::new());
    }
}
