//! Logging in to Ente and keeping the login.

use anyhow::{Context, Result};
use ente_accounts::{
    AccountsClient, AccountsClientConfig, AuthenticatedAccount, DEFAULT_API_ORIGIN, KeyAttributes,
    login::{LoginFlow, LoginStep},
};
use ente_core::{
    Session, b64,
    crypto::{Key, SecretKey},
    http::{ApiConfig, Auth},
};
use serde::{Deserialize, Serialize};

/// Ente's server picks the product (Photos, Auth, Locker) from this header, and
/// this app works on the user's Photos library.
pub const CLIENT_PACKAGE: &str = "io.ente.photos";
pub const CLIENT_VERSION: &str = env!("CARGO_PKG_VERSION");
pub const USER_AGENT: &str = concat!("PeopleGameForEnte/", env!("CARGO_PKG_VERSION"));

/// Ente's passkey page only redirects to schemes it knows. We watch the result
/// from the server, so the redirect merely brings the user back to the app.
const PASSKEY_REDIRECT: &str = "ente-cli://passkey";

/// Everything needed to reopen the session. Kept by Dart in the Android Keystore
/// backed secure storage, never in our own files.
#[derive(Clone, Serialize, Deserialize)]
pub struct StoredAccount {
    pub origin: String,
    pub email: String,
    pub user_id: i64,
    token: String,
    master_key: String,
    secret_key: String,
    recovery_key: String,
    key_attributes: KeyAttributes,
}

impl StoredAccount {
    pub fn new(origin: String, email: String, account: &AuthenticatedAccount) -> Self {
        Self {
            origin,
            email,
            user_id: account.user_id,
            token: b64::encode_url_safe(&account.secrets.token),
            master_key: b64::encode(&account.secrets.master_key),
            secret_key: b64::encode(&account.secrets.secret_key),
            recovery_key: account.recovery_key.clone(),
            key_attributes: account.key_attributes.clone(),
        }
    }

    pub fn from_json(json: &str) -> Result<Self> {
        serde_json::from_str(json).context("the saved login is not readable")
    }

    pub fn to_json(&self) -> Result<String> {
        Ok(serde_json::to_string(self)?)
    }

    pub fn session(&self) -> Result<Session> {
        let master_key = Key::try_from_slice(&b64::decode(&self.master_key)?)?;
        let pq_secret_key = self
            .key_attributes
            .pq_key_attributes
            .as_ref()
            .map(|attributes| attributes.unlock(&master_key))
            .transpose()?;
        Ok(Session::new(
            ApiConfig {
                origin: self.origin.clone(),
                client_package: Some(CLIENT_PACKAGE.into()),
                client_version: Some(CLIENT_VERSION.into()),
                user_agent: Some(USER_AGENT.into()),
                auth: Some(Auth::User(self.token.clone())),
            },
            self.user_id,
            master_key,
            Key::try_from_slice(&decode_hex(&self.recovery_key)?)?,
            SecretKey::try_from_slice(&b64::decode(&self.secret_key)?)?,
            pq_secret_key,
        )?)
    }

    pub async fn logout(&self) -> Result<()> {
        client(&self.origin)?
            .with_auth_token(self.token.clone())
            .logout()
            .await?;
        Ok(())
    }
}

fn decode_hex(text: &str) -> Result<Vec<u8>> {
    anyhow::ensure!(
        text.len().is_multiple_of(2) && text.is_ascii(),
        "the saved recovery key is not readable"
    );
    (0..text.len())
        .step_by(2)
        .map(|at| Ok(u8::from_str_radix(&text[at..at + 2], 16)?))
        .collect()
}

fn client(origin: &str) -> Result<AccountsClient> {
    Ok(AccountsClient::new(
        AccountsClientConfig::new(CLIENT_PACKAGE)
            .with_origin(origin)
            .with_client_version(CLIENT_VERSION)
            .with_user_agent(USER_AGENT),
    )?)
}

/// Turns what the user typed into an API origin. Empty means Ente's own cloud.
pub fn normalise_origin(input: &str) -> Result<String> {
    let input = input.trim();
    if input.is_empty() {
        return Ok(DEFAULT_API_ORIGIN.to_owned());
    }
    let origin = if input.contains("://") {
        input.to_owned()
    } else {
        format!("https://{input}")
    };
    let host = origin
        .strip_prefix("https://")
        .or_else(|| origin.strip_prefix("http://"))
        .context("The server address has to start with https:// or http://")?
        .trim_end_matches('/');
    anyhow::ensure!(
        !host.is_empty() && !host.contains(char::is_whitespace),
        "The server address is not valid"
    );
    Ok(origin.trim_end_matches('/').to_owned())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NextStep {
    EmailCode,
    Password,
    SecondFactor {
        totp: bool,
        passkey: bool,
    },
    /// Logged in. `account` goes to secure storage and to `Engine::open`.
    Done {
        account: String,
    },
}

/// One login attempt, from the email address to an unlocked account.
pub struct Login {
    client: AccountsClient,
    origin: String,
    email: String,
    flow: LoginFlow,
}

impl Login {
    pub async fn start(server: &str, email: &str) -> Result<(Self, NextStep)> {
        let origin = normalise_origin(server)?;
        let email = email.trim().to_lowercase();
        let client = client(&origin)?;
        let (flow, step) = LoginFlow::start(&client, email.clone()).await?;
        let login = Self {
            client,
            origin,
            email,
            flow,
        };
        let step = login.next(step)?;
        Ok((login, step))
    }

    pub async fn submit_password(&mut self, password: &str) -> Result<NextStep> {
        let step = self.flow.submit_password(&self.client, password).await?;
        self.next(step)
    }

    pub async fn submit_code(&mut self, code: &str) -> Result<NextStep> {
        let step = self.flow.submit_code(&self.client, code.trim()).await?;
        self.next(step)
    }

    pub async fn resend_code(&self) -> Result<()> {
        Ok(self.flow.resend_code(&self.client).await?)
    }

    pub fn passkey_url(&self) -> Result<String> {
        Ok(self.flow.passkey_url(&self.client, PASSKEY_REDIRECT)?)
    }

    /// `None` while the user has not finished in the browser.
    pub async fn check_passkey(&mut self) -> Result<Option<NextStep>> {
        match self.flow.poll_passkey(&self.client).await? {
            Some(step) => Ok(Some(self.next(step)?)),
            None => Ok(None),
        }
    }

    fn next(&self, step: LoginStep) -> Result<NextStep> {
        Ok(match step {
            LoginStep::EmailCode => NextStep::EmailCode,
            LoginStep::Password => NextStep::Password,
            LoginStep::SecondFactor { totp, passkey } => NextStep::SecondFactor { totp, passkey },
            LoginStep::Complete(account) => NextStep::Done {
                account: StoredAccount::new(self.origin.clone(), self.email.clone(), &account)
                    .to_json()?,
            },
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn origins() {
        assert_eq!(normalise_origin("  ").unwrap(), DEFAULT_API_ORIGIN);
        assert_eq!(
            normalise_origin("photos.example.org/").unwrap(),
            "https://photos.example.org"
        );
        assert_eq!(
            normalise_origin("http://192.168.1.5:8080").unwrap(),
            "http://192.168.1.5:8080"
        );
        assert!(normalise_origin("ftp://example.org").is_err());
        assert!(normalise_origin("https://").is_err());
        assert!(normalise_origin("not a host").is_err());
    }

    #[test]
    fn hex() {
        assert_eq!(decode_hex("00ff10").unwrap(), [0, 255, 16]);
        assert!(decode_hex("0").is_err());
        assert!(decode_hex("zz").is_err());
    }
}
