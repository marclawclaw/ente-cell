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
