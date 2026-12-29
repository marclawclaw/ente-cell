//! Reading and writing people. Ente's crates only read them, so writing is ours:
//! a person is a JSON document, gzipped and encrypted with the account's people
//! key, exactly as Ente's mobile app stores it.

use std::{
    collections::{HashMap, HashSet},
    io::Write,
};

use anyhow::{Context, Result};
use ente_core::{
    Session, b64,
    crypto::{Key, Nonce, SecretVec, blob, secretbox},
    http,
};
use ente_photos::people::{self, Cluster, Person, PersonLinks};
use flate2::{Compression, write::GzEncoder};
use rusqlite::params;
use serde::Deserialize;
use serde_json::{Map, Value, json};

use crate::library::{Library, set_cursor};

const ENTITY_TYPE: &str = "cgroup";
const PEOPLE_CURSOR: &str = "people_cursor";

pub struct Record {
    pub id: String,
    pub updated_at: i64,
    /// The raw document, kept so that fields we do not know survive an update.
    pub data: String,
    pub person: Person,
}

pub async fn sync(session: &Session, library: &Library) -> Result<()> {
    let synced_before = library.cursor(PEOPLE_CURSOR)?;
    let mut since = synced_before.unwrap_or(0);
    loop {
        let page = people::diff(session, since).await?;
        library.write(|tx| {
            for id in &page.deleted {
                tx.execute("DELETE FROM people WHERE id=?1", [id])?;
            }
            for person in &page.updated {
                tx.execute(
                    "INSERT OR REPLACE INTO people VALUES(?1,?2,?3)",
                    params![person.id, person.updated_at, person.data],
                )?;
            }
            if synced_before.is_some() || !page.has_more {
                set_cursor(tx, PEOPLE_CURSOR, page.cursor)?;
            }
            Ok(())
        })?;
        if !page.has_more {
            return Ok(());
        }
        since = page.cursor;
    }
}

pub fn records(library: &Library) -> Result<Vec<Record>> {
    read(library, None)
}

pub fn record(library: &Library, id: &str) -> Result<Option<Record>> {
    Ok(read(library, Some(id))?.pop())
}

/// Everybody, or only the person with this ID.
fn read(library: &Library, id: Option<&str>) -> Result<Vec<Record>> {
    let rows: Vec<(String, i64, String)> = {
        let db = library.db();
        let mut statement = db.prepare(
            "SELECT id,updated_at,data FROM people WHERE ?1 IS NULL OR id=?1 ORDER BY id",
        )?;
        statement
            .query_map([id], |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)))?
            .collect::<rusqlite::Result<_>>()?
    };
    Ok(rows
        .into_iter()
        .filter_map(|(id, updated_at, data)| match Person::from_json(&data) {
            Ok(person) => Some(Record {
                id,
                updated_at,
                data,
                person,
            }),
            Err(error) => {
                log::warn!("person {id} is not readable: {error}");
                None
            }
        })
        .collect())
}

pub fn links(records: &[Record]) -> PersonLinks {
    people::person_links(
        records
            .iter()
            .map(|record| (record.id.as_str(), record.updated_at, &record.person)),
    )
}

/// For every face taken off a person, the groups it must not be put back into.
pub fn rejected(records: &[Record]) -> HashMap<String, HashSet<String>> {
    let mut rejected: HashMap<String, HashSet<String>> = HashMap::new();
    for Record { person, .. } in records {
        for face_id in &person.rejected_face_ids {
            rejected
                .entry(face_id.clone())
                .or_default()
                .extend(person.clusters.iter().map(|cluster| cluster.id.clone()));
        }
    }
    rejected
}

/// The document for a new person. An ignored one is hidden and has no name.
pub fn new_person(name: &str, ignored: bool, clusters: &[Cluster]) -> Value {
    json!({
        "name": name,
        "assigned": clusters.iter().map(cluster_json).collect::<Vec<_>>(),
        "rejectedFaceIDs": [],
        "avatarFaceID": null,
        "isHidden": ignored,
        "isPinned": false,
        "hideFromMemories": false,
        "birthDate": null,
        "email": null,
        "userID": null,
        "manuallyAssigned": [],
    })
}

/// Adds groups to an existing person, leaving everything else in place.
pub fn with_clusters(data: &str, clusters: &[Cluster]) -> Result<Value> {
    let mut person: Map<String, Value> = serde_json::from_str(data)?;
    let assigned = person.entry("assigned").or_insert_with(|| json!([]));
    if !assigned.is_array() {
        *assigned = json!([]);
    }
    let assigned = assigned.as_array_mut().context("assigned is an array")?;
    for cluster in clusters {
        let existing = assigned
            .iter_mut()
            .find(|entry| entry["id"].as_str() == Some(&cluster.id))
            .and_then(|entry| entry.get_mut("faces"))
            .and_then(Value::as_array_mut);
        match existing {
            Some(faces) => {
                for face_id in &cluster.face_ids {
                    if !faces.iter().any(|face| face.as_str() == Some(face_id)) {
                        faces.push(face_id.as_str().into());
                    }
                }
            }
            None => assigned.push(cluster_json(cluster)),
        }
    }
    if let Some(rejected) = person
        .get_mut("rejectedFaceIDs")
        .and_then(Value::as_array_mut)
    {
        let added: HashSet<&str> = clusters
            .iter()
            .flat_map(|cluster| cluster.face_ids.iter().map(String::as_str))
            .collect();
        rejected.retain(|face| face.as_str().is_none_or(|face| !added.contains(face)));
    }
    Ok(Value::Object(person))
}

fn cluster_json(cluster: &Cluster) -> Value {
    json!({"id": cluster.id, "faces": cluster.face_ids})
}

/// Not retried: a request that timed out may still have gone through. The caller
/// syncs before trying again, which reveals that.
pub async fn create(session: &Session, person: &Value) -> Result<()> {
    let key = ensure_key(session).await?;
    let (data, header) = seal(person, &key)?;
    session
        .api
        .post("/user-entity/entity")
        .json(&json!({"type": ENTITY_TYPE, "encryptedData": data, "header": header}))
        .send()
        .await?
        .error_for_code()
        .await?;
    Ok(())
}

#[derive(Debug, PartialEq, Eq)]
pub enum Updated {
    Saved,
    /// Somebody changed the person since we last read it.
    Conflict,
}

pub async fn update(session: &Session, record: &Record, person: &Value) -> Result<Updated> {
    let key = ensure_key(session).await?;
    let (data, header) = seal(person, &key)?;
    let result = session
        .api
        .put("/user-entity/entity")
        .json(&json!({
            "id": record.id,
            "type": ENTITY_TYPE,
            "encryptedData": data,
            "header": header,
            "expectedUpdatedAt": record.updated_at,
        }))
        .send()
        .await?
        .error_for_code()
        .await;
    match result {
        Ok(_) => Ok(Updated::Saved),
        Err(http::Error::Http { status: 409, .. } | http::Error::Api { status: 409, .. }) => {
            Ok(Updated::Conflict)
        }
        Err(error) => Err(error.into()),
    }
}

fn seal(person: &Value, key: &Key) -> Result<(String, String)> {
    let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
    encoder.write_all(&serde_json::to_vec(person)?)?;
    let sealed = blob::encrypt(&encoder.finish()?, key)?;
    Ok((
        b64::encode(&sealed.encrypted_data),
        b64::encode(sealed.decryption_header.as_bytes()),
    ))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct WrappedKey {
    encrypted_key: String,
    header: String,
}

/// The key that encrypts people, created if this account has none yet.
async fn ensure_key(session: &Session) -> Result<Key> {
    let wrapped = match fetch_key(session).await? {
        Some(wrapped) => wrapped,
        None => {
            let sealed = secretbox::encrypt(Key::generate().as_bytes(), &session.master_key);
            session
                .api
                .post("/user-entity/key")
                .json(&json!({
                    "type": ENTITY_TYPE,
                    "encryptedKey": b64::encode(&sealed.encrypted_data),
                    "header": b64::encode(sealed.nonce.as_bytes()),
                }))
                .send()
                .await?
                .error_for_code()
                .await?;
            // Read it back rather than trusting ours: another device may have
            // created one at the same moment.
            fetch_key(session)
                .await?
                .context("the people key could not be created")?
        }
    };
    let key = SecretVec::new(secretbox::decrypt(
        &b64::decode(&wrapped.encrypted_key)?,
        &Nonce::try_from_slice(&b64::decode(&wrapped.header)?)?,
        &session.master_key,
    )?);
    Ok(Key::try_from_slice(&key)?)
}

async fn fetch_key(session: &Session) -> Result<Option<WrappedKey>> {
    Ok(http::retry(|| async {
        let response = session
            .api
            .get("/user-entity/key")
            .query(&[("type", ENTITY_TYPE)])
            .send()
            .await?;
        if response.status() == 404 {
            return Ok(None);
        }
        response.error_for_code().await?.json().await.map(Some)
    })
    .await?)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cluster(id: &str, faces: &[&str]) -> Cluster {
        Cluster {
            id: id.into(),
            face_ids: faces.iter().map(|face| (*face).into()).collect(),
        }
    }

    #[test]
    fn a_new_person_reads_back() {
        let json = new_person("Ann", false, &[cluster("c1", &["1_a", "2_b"])]).to_string();
        let person = Person::from_json(&json).unwrap();
        assert_eq!(person.name, "Ann");
        assert!(!person.hidden);
        assert_eq!(person.clusters, [cluster("c1", &["1_a", "2_b"])]);
    }

    #[test]
    fn an_ignored_person_is_hidden_and_nameless() {
        let json = new_person("", true, &[cluster("c1", &["1_a"])]).to_string();
        let person = Person::from_json(&json).unwrap();
        assert!(person.hidden);
        assert!(!person.is_named());
    }

    #[test]
    fn adding_groups_keeps_everything_else() {
        let data = json!({
            "name": "Ann",
            "assigned": [{"id": "c1", "faces": ["1_a"]}],
            "rejectedFaceIDs": ["3_x", "9_z"],
            "birthDate": "1990-01-02",
            "fromTheFuture": {"keep": [1, 2]},
        })
        .to_string();
        let updated = with_clusters(
            &data,
            &[cluster("c1", &["1_a", "2_b"]), cluster("c2", &["3_x"])],
        )
        .unwrap();
        assert_eq!(
            updated,
            json!({
                "name": "Ann",
                "assigned": [
                    {"id": "c1", "faces": ["1_a", "2_b"]},
                    {"id": "c2", "faces": ["3_x"]},
                ],
                "rejectedFaceIDs": ["9_z"],
                "birthDate": "1990-01-02",
                "fromTheFuture": {"keep": [1, 2]},
            })
        );
    }

    #[test]
    fn adding_groups_copes_with_missing_and_null_lists() {
        for data in [
            r#"{"name":"A"}"#,
            r#"{"assigned":null,"rejectedFaceIDs":null}"#,
        ] {
            let updated = with_clusters(data, &[cluster("c", &["1_a"])]).unwrap();
            assert_eq!(updated["assigned"], json!([{"id": "c", "faces": ["1_a"]}]));
        }
    }
}
