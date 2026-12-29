//! Turns the many error types below us into something the UI can act on.

use ente_accounts::Error as AccountError;
use ente_assets::download::Error as DownloadError;
use ente_core::http;
use ente_photos::{files, ml_data, people};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ErrorKind {
    /// No connection, or the server is unreachable. Worth retrying.
    Offline,
    /// The server is there but cannot answer now. Worth retrying later.
    Busy,
    /// The saved login was revoked; the user has to log in again.
    SessionExpired,
    WrongPassword,
    WrongCode,
    NotRegistered,
    /// The user has not agreed to face recognition for this account.
    ConsentRequired,
    Other,
}

#[derive(Clone, Debug)]
pub struct AppError {
    pub kind: ErrorKind,
    pub message: String,
}

pub type AppResult<T> = Result<T, AppError>;

impl std::fmt::Display for AppError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

/// Raised by our own code when face recognition is switched off.
#[derive(Debug)]
pub struct ConsentRequired {}

impl std::fmt::Display for ConsentRequired {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Face recognition is not turned on for this Ente account")
    }
}

impl std::error::Error for ConsentRequired {}

impl From<anyhow::Error> for AppError {
    fn from(error: anyhow::Error) -> Self {
        let kind = kind_of(&error);
        Self {
            kind,
            message: format!("{error:#}"),
        }
    }
}

fn kind_of(error: &anyhow::Error) -> ErrorKind {
    error
        .chain()
        .find_map(|cause| {
            if cause.is::<ConsentRequired>() {
                return Some(ErrorKind::ConsentRequired);
            }
            if let Some(error) = cause.downcast_ref::<AccountError>() {
                return account_kind(error);
            }
            if cause.downcast_ref().is_some_and(is_cut_off) {
                return Some(ErrorKind::Offline);
            }
            http_error(cause).and_then(http_kind)
        })
        .unwrap_or(ErrorKind::Other)
}

pub fn is_offline(error: &anyhow::Error) -> bool {
    kind_of(error) == ErrorKind::Offline
}

/// Whether the download of a recognition model lost its connection.
fn is_cut_off(error: &DownloadError) -> bool {
    match error {
        DownloadError::Target { source, .. } => is_cut_off(source),
        // The single download came last, and is what failed in the end.
        DownloadError::Fallback { single, .. } => is_cut_off(single),
        DownloadError::Network(_) => true,
        _ => false,
    }
}

fn account_kind(error: &AccountError) -> Option<ErrorKind> {
    match error {
        AccountError::Http(error) => http_kind(error),
        AccountError::IncorrectPassword => Some(ErrorKind::WrongPassword),
        AccountError::IncorrectTotp
        | AccountError::IncorrectEmailVerificationCode
        | AccountError::EmailVerificationCodeExpired => Some(ErrorKind::WrongCode),
        AccountError::SessionInvalid => Some(ErrorKind::SessionExpired),
        AccountError::NotRegistered => Some(ErrorKind::NotRegistered),
        _ => None,
    }
}

/// The errors of Ente's crates pass for the HTTP error in them, so that it does not
/// appear in the chain itself.
fn http_error<'a>(cause: &'a (dyn std::error::Error + 'static)) -> Option<&'a http::Error> {
    if let Some(ente_collections::Error::Http(error)) = cause.downcast_ref() {
        return Some(error);
    }
    if let Some(ml_data::Error::Http(error)) = cause.downcast_ref() {
        return Some(error);
    }
    if let Some(people::Error::Http(error)) = cause.downcast_ref() {
        return Some(error);
    }
    match cause.downcast_ref() {
        Some(
            files::Error::Http(error)
            | files::Error::Collections(ente_collections::Error::Http(error)),
        ) => Some(error),
        _ => cause.downcast_ref(),
    }
}

fn http_kind(error: &http::Error) -> Option<ErrorKind> {
    match error {
        // Otherwise the storage provider answered, but not with the file.
        http::Error::Network(_)
            if error.is_retryable() || error.is_connect() || error.is_timeout() =>
        {
            Some(ErrorKind::Offline)
        }
        http::Error::Http { status: 401, .. } | http::Error::Api { status: 401, .. } => {
            Some(ErrorKind::SessionExpired)
        }
        // Ente's server also gives 500 for what it will never do.
        http::Error::Http { status, .. } | http::Error::Api { status, .. }
            if *status != 500 && error.is_retryable() =>
        {
            Some(ErrorKind::Busy)
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn http_errors_are_recognised_inside_those_of_ente() {
        // Refused at once, like a name that cannot be looked up.
        let offline = || async {
            let client = http::client_builder().build().unwrap();
            let request = client.get("http://127.0.0.1:1").send();
            http::Error::from(request.await.unwrap_err())
        };
        let expired = || http::Error::Http {
            status: 401,
            path: "/collections/v2".into(),
        };
        let kind = |error: anyhow::Error| AppError::from(error.context("while syncing")).kind;

        assert_eq!(kind(offline().await.into()), ErrorKind::Offline);
        for error in [
            ente_collections::Error::Http(offline().await).into(),
            ml_data::Error::Http(offline().await).into(),
            people::Error::Http(offline().await).into(),
            files::Error::Http(offline().await).into(),
            files::Error::Collections(ente_collections::Error::Http(offline().await)).into(),
            AccountError::Http(offline().await).into(),
        ] {
            assert_eq!(kind(error), ErrorKind::Offline);
        }
        assert_eq!(
            kind(ente_collections::Error::Http(expired()).into()),
            ErrorKind::SessionExpired
        );
        for (status, expected) in [
            (429, ErrorKind::Busy),
            (503, ErrorKind::Busy),
            (500, ErrorKind::Other),
            (400, ErrorKind::Other),
        ] {
            let path = "/collections/add-files".into();
            let error = http::Error::Http { status, path };
            assert_eq!(kind(error.into()), expected);
        }
        let model = |source| DownloadError::Target {
            label: "a model".into(),
            source: Box::new(source),
        };
        assert_eq!(
            kind(model(DownloadError::Network("gone".into())).into()),
            ErrorKind::Offline
        );
        assert_eq!(
            kind(model(DownloadError::StorageFull).into()),
            ErrorKind::Other
        );
        // What ended the download counts, not what made it start over.
        let fallback = |single| DownloadError::Fallback {
            single: Box::new(single),
            ranged: Box::new(DownloadError::Network("gone".into())),
        };
        assert_eq!(
            kind(model(fallback(DownloadError::StorageFull)).into()),
            ErrorKind::Other
        );
        assert_eq!(
            kind(model(fallback(DownloadError::Network("gone".into()))).into()),
            ErrorKind::Offline
        );
        assert_eq!(kind(anyhow::anyhow!("else")), ErrorKind::Other);
    }
}
