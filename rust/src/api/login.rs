use tokio::sync::Mutex;

pub use crate::account::NextStep;
pub use crate::error::{AppError, ErrorKind};
use crate::{account, error::AppResult};

/// One login attempt.
#[flutter_rust_bridge::frb(opaque)]
pub struct LoginAttempt {
    login: Mutex<account::Login>,
    first_step: NextStep,
}

/// `server` is empty for Ente's cloud, or the address of a self hosted server.
pub async fn start_login(server: String, email: String) -> AppResult<LoginAttempt> {
    let (login, step) = account::Login::start(&server, &email).await?;
    Ok(LoginAttempt {
        login: Mutex::new(login),
        first_step: step,
    })
}

impl LoginAttempt {
    #[flutter_rust_bridge::frb(sync)]
    pub fn first_step(&self) -> NextStep {
        self.first_step.clone()
    }

    pub async fn submit_password(&self, password: String) -> AppResult<NextStep> {
        Ok(self.login.lock().await.submit_password(&password).await?)
    }

    pub async fn submit_code(&self, code: String) -> AppResult<NextStep> {
        Ok(self.login.lock().await.submit_code(&code).await?)
    }

    pub async fn resend_code(&self) -> AppResult<()> {
        Ok(self.login.lock().await.resend_code().await?)
    }

    pub async fn passkey_url(&self) -> AppResult<String> {
        Ok(self.login.lock().await.passkey_url()?)
    }

    pub async fn check_passkey(&self) -> AppResult<Option<NextStep>> {
        Ok(self.login.lock().await.check_passkey().await?)
    }
}
