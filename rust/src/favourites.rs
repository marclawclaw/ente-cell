//! Favourites, as Ente's apps keep them: the files in one special album.

use anyhow::{Context, Result};
use ente_collections::client::Collection as RemoteCollection;
use ente_core::{
    Session, b64,
    crypto::{Key, secretbox},
};
use ente_photos::collections::{self, Kind};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::library::{Album, Library};

/// Makes a file of this user a favourite, or no longer one. Returns whether there
/// was anything to do. The library must be up to date.
pub async fn set(
    session: &Session,
    library: &Library,
    file_id: i64,
    favourite: bool,
) -> Result<bool> {
    let user = session.user_id;
    let Some(owner) = library.owner_of(file_id)? else {
        return Ok(false); // Deleted meanwhile.
    };
    anyhow::ensure!(
        owner == user,
        "only your own pictures can be favourites here"
    );
    let favourites = library.own_album(user, Kind::Favorites)?;
    let is_favourite = match &favourites {
        Some(album) => library.is_in(album.id, file_id)?,
        None => false,
    };
    if is_favourite == favourite {
        return Ok(false);
    }
    // Hidden since the player starred it: the album would show it again.
    if favourite && !library.is_visible(file_id)? {
        return Ok(false);
    }
    let file_key = library
        .keys(&[file_id])?
        .remove(&file_id)
        .context("the picture no longer exists")?;
    match favourites {
        Some(favourites) if is_favourite => {
            // The server does not let its owner's files just be taken out: a file
            // must be in some album. Ente's apps move them in the same way.
            let home = match library.other_album_of(user, file_id)? {
                Some(album) => album,
                None => special_album(session, library, Kind::Uncategorized).await?,
            };
            let request = json!({
                "fromCollectionID": favourites.id,
                "toCollectionID": home.id,
                "files": [item(file_id, &file_key, &home.key)],
            });
            post(session, "/collections/move-files", &request).await?;
        }
        favourites => {
            let album = match favourites {
                Some(album) => album,
                None => special_album(session, library, Kind::Favorites).await?,
            };
            let request = json!({
                "collectionID": album.id,
                "files": [item(file_id, &file_key, &album.key)],
            });
            post(session, "/collections/add-files", &request).await?;
        }
    }
    Ok(true)
}

/// The key of a file, locked with that of an album it goes into.
fn item(file_id: i64, file_key: &Key, album_key: &Key) -> Value {
    let locked = secretbox::encrypt(file_key.as_bytes(), album_key);
    json!({
        "id": file_id,
        "encryptedKey": b64::encode(&locked.encrypted_data),
        "keyDecryptionNonce": b64::encode(locked.nonce.as_bytes()),
    })
}

/// Finds the only album of this kind, or makes it.
async fn special_album(session: &Session, library: &Library, kind: Kind) -> Result<Album> {
    if let Some(album) = library.own_album(session.user_id, kind)? {
        return Ok(album);
    }
    #[derive(Deserialize)]
    struct Response {
        collection: RemoteCollection,
    }
    // Spelled as in Ente's apps, which translate it when they show it.
    let name = match kind {
        Kind::Favorites => "Favorites",
        _ => "Uncategorized",
    };
    let key = Key::generate();
    let locked = ente_collections::lock_collection_key(session, &key)?;
    let name = secretbox::encrypt(name.as_bytes(), &key);
    let response: Response = session
        .api
        .post("/collections")
        .json(&json!({
            "encryptedKey": locked.encrypted_key,
            "keyDecryptionNonce": locked.key_decryption_nonce,
            "kekEncryptedKey": locked.kek_encrypted_key,
            "kekKeyDecryptionNonce": locked.kek_key_decryption_nonce,
            "encryptedName": b64::encode(&name.encrypted_data),
            "nameDecryptionNonce": b64::encode(name.nonce.as_bytes()),
            "type": kind.name(),
            "attributes": {"version": 1},
        }))
        .send()
        .await?
        .error_for_code()
        .await?
        .json()
        .await?;
    // If another device was faster, this is its album, with another key.
    let (key, _) = collections::decrypt(&response.collection, session)?;
    Ok(Album {
        id: response.collection.id,
        key,
    })
}

async fn post(session: &Session, path: &str, body: &Value) -> Result<()> {
    session
        .api
        .post(path)
        .json(body)
        .send()
        .await?
        .error_for_code()
        .await?;
    Ok(())
}
