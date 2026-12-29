//! Downloads that start again if they hang once the user is back in the app.

use std::{
    io,
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
    time::Duration,
};

use tokio::sync::watch;

/// After a return, a download that gets nothing for this long is taken for dead.
const PATIENCE: Duration = Duration::from_secs(5);

/// What downloads connect with. Android cuts the connections of an app that the user
/// has left. A download only notices after half a minute, and then Ente's crates wait
/// for up to two more before they try again. After this is renewed, downloads that
/// hang start again soon. Those that go on are left alone.
pub struct Renewable<T>(watch::Sender<Arc<T>>);

/// One try of a download.
pub struct Attempt<T> {
    pub with: Arc<T>,
    pub progress: Transfer,
}

#[derive(Default)]
pub struct Transfer {
    bytes: AtomicU64,
    working: AtomicBool,
}

impl<T> Renewable<T> {
    pub fn new(value: T) -> Self {
        Self(watch::Sender::new(Arc::new(value)))
    }

    pub fn renew(&self, value: T) {
        self.0.send_replace(Arc::new(value));
    }

    /// Does the work, which must do no harm when it is broken off and repeated.
    pub async fn with<R, F: Future<Output = R>>(&self, work: impl Fn(Arc<Attempt<T>>) -> F) -> R {
        let mut latest = self.0.subscribe();
        loop {
            let attempt = Arc::new(Attempt {
                with: latest.borrow_and_update().clone(),
                progress: Transfer::default(),
            });
            let hangs = async {
                while latest.changed().await.is_ok() {
                    if attempt.progress.has_stopped().await {
                        return;
                    }
                }
                std::future::pending().await
            };
            tokio::select! {
                biased;
                result = work(attempt.clone()) => return result,
                () = hangs => {}
            }
        }
    }
}

impl Transfer {
    /// Does work on this device, during which nothing needs to arrive.
    pub async fn working<R>(&self, work: impl Future<Output = R>) -> R {
        self.working.store(true, Ordering::Relaxed);
        let result = work.await;
        self.working.store(false, Ordering::Relaxed);
        result
    }

    /// Counts what is written.
    pub fn counting<W>(&self, output: W) -> Counting<'_, W> {
        Counting {
            output,
            progress: self,
        }
    }

    async fn has_stopped(&self) -> bool {
        loop {
            let before = self.bytes.load(Ordering::Relaxed);
            tokio::time::sleep(PATIENCE).await;
            if self.bytes.load(Ordering::Relaxed) != before {
                return false;
            }
            if !self.working.load(Ordering::Relaxed) {
                return true;
            }
        }
    }
}

pub struct Counting<'a, W> {
    output: W,
    progress: &'a Transfer,
}

impl<W: io::Write> io::Write for Counting<'_, W> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        let written = self.output.write(bytes)?;
        self.progress
            .bytes
            .fetch_add(written as u64, Ordering::Relaxed);
        Ok(written)
    }

    fn flush(&mut self) -> io::Result<()> {
        self.output.flush()
    }
}

#[cfg(test)]
mod tests {
    use std::io::Write;

    use super::*;

    /// Does the work while the user comes back twice. Tells which connection it
    /// ended with, and how often it was begun.
    async fn while_returning(work: impl AsyncFn(&Attempt<u32>)) -> (u32, u64) {
        let connection = Renewable::new(1);
        let begun = AtomicU64::new(0);
        let work = connection.with(async |attempt| {
            begun.fetch_add(1, Ordering::Relaxed);
            work(&attempt).await;
            *attempt.with
        });
        let returns = async {
            for number in [2, 3] {
                tokio::time::sleep(Duration::from_secs(1)).await;
                connection.renew(number);
            }
        };
        let number = tokio::join!(work, returns).0;
        (number, begun.into_inner())
    }

    #[tokio::test(start_paused = true)]
    async fn what_hangs_starts_again_with_what_is_new() {
        let ended = while_returning(async |attempt| {
            if *attempt.with == 1 {
                std::future::pending::<()>().await;
            }
        });
        assert_eq!(ended.await, (3, 2));
    }

    #[tokio::test(start_paused = true)]
    async fn what_goes_on_is_left_alone() {
        let ended = while_returning(async |attempt| {
            for _ in 0..20 {
                tokio::time::sleep(Duration::from_secs(2)).await;
                let mut output = attempt.progress.counting(Vec::new());
                output.write_all(b"some").unwrap();
            }
        });
        assert_eq!(ended.await, (1, 1));
    }

    #[tokio::test(start_paused = true)]
    async fn work_on_the_device_may_take_long() {
        let ended = while_returning(async |attempt| {
            let decoding = tokio::time::sleep(Duration::from_secs(60));
            attempt.progress.working(decoding).await;
        });
        assert_eq!(ended.await, (1, 1));
    }
}
