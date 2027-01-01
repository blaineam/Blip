//! Checkouts started here that have not become a licence yet. They are kept on disk from before the
//! browser opens, so a purchase paid while Blip was closed is still picked up. The service hands out a
//! paid session's licence for 7 days and then answers that it no longer knows it, which ends the wait.

use std::path::PathBuf;
use std::sync::{Mutex, MutexGuard};

use super::endpoints::Endpoint;
use super::license;
use super::service::{claim, Claim, Http};

/// How many are kept; the oldest goes first.
const KEEP: usize = 5;

/// A small file with one session id per line, oldest first.
pub struct Checkouts {
    file: PathBuf,
    edit: Mutex<()>,
}

impl Checkouts {
    /// The app's own list (next to the licence; honours `BLIP_DATA_DIR`).
    pub fn standard() -> Self {
        Self::at(crate::paths::data_dir().join("checkouts.txt"))
    }

    pub fn at(file: PathBuf) -> Self {
        Self {
            file,
            edit: Mutex::new(()),
        }
    }

    pub fn list(&self) -> Vec<String> {
        std::fs::read_to_string(&self.file)
            .unwrap_or_default()
            .lines()
            .map(|l| l.trim().to_string())
            .filter(|l| !l.is_empty())
            .collect()
    }

    pub fn add(&self, session: &str) -> std::io::Result<()> {
        let _one = self.lock();
        let mut all = self.list();
        all.retain(|s| s != session);
        all.push(session.to_string());
        let from = all.len().saturating_sub(KEEP);
        crate::paths::write_atomic(&self.file, all[from..].join("\n").as_bytes())
    }

    fn remove(&self, session: &str) {
        let _one = self.lock();
        let mut all = self.list();
        all.retain(|s| s != session);
        if all.is_empty() {
            let _ = std::fs::remove_file(&self.file);
        } else {
            let _ = crate::paths::write_atomic(&self.file, all.join("\n").as_bytes());
        }
    }

    pub fn clear(&self) {
        let _one = self.lock();
        let _ = std::fs::remove_file(&self.file);
    }

    fn lock(&self) -> MutexGuard<'_, ()> {
        self.edit.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Asks for each one in turn and returns the first licence that verifies. Nothing kept means no
    /// call at all. One the service no longer knows is dropped; any other answer keeps it.
    pub fn claim(&self, http: &dyn Http, ep: &Endpoint, now: u64) -> Option<String> {
        let keys: Vec<&str> = ep.keys.iter().map(String::as_str).collect();
        for session in self.list() {
            match claim(http, ep, &session) {
                Ok(Claim::Licence(token)) if license::verify_with(&token, &keys, now, &[]).is_ok() => {
                    return Some(token);
                }
                Ok(Claim::Unknown) => self.remove(&session),
                _ => {}
            }
        }
        None
    }
}
