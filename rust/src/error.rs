//! Turns the many error types below us into something the UI can act on.

use ente_accounts::Error as AccountError;
use ente_core::http;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ErrorKind {
    /// No connection, or the server is unreachable. Worth retrying.
    Offline,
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
        let kind = error
            .chain()
            .find_map(|cause| {
                if cause.is::<ConsentRequired>() {
                    return Some(ErrorKind::ConsentRequired);
                }
                if let Some(error) = cause.downcast_ref::<AccountError>() {
                    return account_kind(error);
                }
                cause.downcast_ref::<http::Error>().and_then(http_kind)
            })
            .unwrap_or(ErrorKind::Other);
        Self {
            kind,
            message: format!("{error:#}"),
        }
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

fn http_kind(error: &http::Error) -> Option<ErrorKind> {
    match error {
        http::Error::Network(_) => Some(ErrorKind::Offline),
        http::Error::Http { status: 401, .. } | http::Error::Api { status: 401, .. } => {
            Some(ErrorKind::SessionExpired)
        }
        _ => None,
    }
}
