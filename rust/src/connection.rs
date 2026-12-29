//! Downloads that start again when the user comes back to the app.

use std::sync::Arc;

use tokio::sync::watch;

/// What downloads connect with. Android cuts the connections of an app that the user
/// has left. A download only notices after half a minute, and then Ente's crates wait
/// for up to two more before they try again. Renewing this starts it again at once.
pub struct Renewable<T>(watch::Sender<Arc<T>>);

impl<T> Renewable<T> {
    pub fn new(value: T) -> Self {
        Self(watch::Sender::new(Arc::new(value)))
    }

    pub fn renew(&self, value: T) {
        self.0.send_replace(Arc::new(value));
    }

    /// Does the work, which must do no harm when it is broken off and repeated.
    pub async fn with<R, F: Future<Output = R>>(&self, work: impl Fn(Arc<T>) -> F) -> R {
        let mut latest = self.0.subscribe();
        loop {
            let current = latest.borrow_and_update().clone();
            tokio::select! {
                biased;
                result = work(current) => return result,
                Ok(()) = latest.changed() => {}
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn work_that_hangs_starts_again_with_what_is_new() {
        let connection = Renewable::new(1);
        let work = connection.with(async |number| {
            if *number < 3 {
                std::future::pending::<()>().await;
            }
            *number
        });
        let renew = async {
            for number in [2, 3] {
                tokio::task::yield_now().await;
                connection.renew(number);
            }
        };
        assert_eq!(tokio::join!(work, renew).0, 3);
        // What begins later is not disturbed by what was before.
        assert_eq!(connection.with(async |number| *number).await, 3);
    }
}
