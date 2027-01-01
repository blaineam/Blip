//! Blip Pro: the optional paid unlock (docs/PRO.md). Everything is checked through
//! `Entitlement::allows(Feature)`; *why* a device holds Pro is a `Provider`. A Miller Suite
//! provider later is one more `Provider` registered here, with no change to any gate.
//!
//! Honest by design: Blip is open source, so these checks are a polite "this is the supported way
//! to pay for the official build", not DRM. Nothing here phones home.

pub mod allowance;
pub mod checkouts;
pub mod endpoints;
pub mod features;
pub mod license;
pub mod migration;
pub mod revocation;
pub mod service;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, RwLock};

use serde::{Deserialize, Serialize};

pub use allowance::{limit_message, SpeedAllowance, SpeedKind, FREE_PER_DAY};
pub use features::{cli_command_feature, Feature, FeatureInfo, CLI_COMMANDS, FEATURES};
pub use license::{Claims, LicenseError, Verified};

use crate::settings::Settings;

/// Why this device holds Blip Pro.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Source {
    None,
    /// Reserved: no build sells a Store add-on any more; kept so older settings files still load.
    Store,
    /// An offline license key.
    License,
    /// The Miller Suite or Ultimate subscription (the licensing service mints the same BLP1 licence for it; Apple builds read it on device).
    Suite,
}

impl Source {
    /// English UI text (also the i18n key) naming the source.
    pub fn label(self) -> &'static str {
        match self {
            Source::None => "",
            Source::Store => "Unlocked by your purchase.",
            Source::License => "Unlocked by your license key.",
            Source::Suite => "Unlocked by Miller Suite.",
        }
    }
}

/// Answers "does this device hold Blip Pro, and from which source?".
pub trait Provider: Send + Sync {
    fn grant(&self) -> Option<Source>;
}

impl<T: Provider + ?Sized> Provider for Arc<T> {
    fn grant(&self) -> Option<Source> {
        (**self).grant()
    }
}

/// The union of providers. The answer is cached; call `refresh()` after anything a provider
/// depends on changes.
pub struct Entitlement {
    providers: Vec<Box<dyn Provider>>,
    cached: RwLock<Source>,
    license: Option<Arc<LicenseProvider>>,
    store: Option<Arc<StoreProvider>>,
    /// Purchases started here and not picked up yet.
    pub checkouts: checkouts::Checkouts,
}

impl Entitlement {
    pub fn new(providers: Vec<Box<dyn Provider>>) -> Self {
        let e = Self {
            providers,
            cached: RwLock::new(Source::None),
            license: None,
            store: None,
            checkouts: checkouts::Checkouts::standard(),
        };
        e.refresh();
        e
    }

    /// No providers: nothing is granted.
    pub fn none() -> Self {
        Self::new(Vec::new())
    }

    /// The desktop set: the entered license key and the cached Microsoft Store answer. There is no
    /// grandfathering (docs/PRO.md).
    pub fn standard(settings: &Settings) -> Self {
        let license = Arc::new(LicenseProvider::from_file());
        let store = Arc::new(StoreProvider::new(settings.pro.store_owned));
        let mut e = Self::new(vec![Box::new(license.clone()), Box::new(store.clone())]);
        e.license = Some(license);
        e.store = Some(store);
        e.refresh();
        e
    }

    pub fn refresh(&self) {
        let source = self
            .providers
            .iter()
            .find_map(|p| p.grant())
            .unwrap_or(Source::None);
        *self.cached.write().unwrap_or_else(|e| e.into_inner()) = source;
    }

    pub fn source(&self) -> Source {
        *self.cached.read().unwrap_or_else(|e| e.into_inner())
    }

    pub fn is_pro(&self) -> bool {
        self.source() != Source::None
    }

    /// The one gate. Free features are always allowed.
    pub fn allows(&self, feature: Feature) -> bool {
        !feature.is_paid() || self.is_pro()
    }

    /// Verifies, stores and applies a license key typed or pasted by the user.
    pub fn enter_license(&self, token: &str) -> Result<Claims, LicenseError> {
        let claims = license::verify(token)?.claims;
        let _ = license::save_key(token);
        if let Some(l) = &self.license {
            l.set_token(Some(token.trim().to_string()));
        }
        self.refresh();
        Ok(claims)
    }

    pub fn remove_license(&self) {
        license::remove_key();
        if let Some(l) = &self.license {
            l.set_token(None);
        }
        self.refresh();
    }

    /// The stored license key's claims, when one is entered and valid.
    pub fn license_claims(&self) -> Option<Claims> {
        self.license.as_ref().and_then(|l| l.claims())
    }

    /// Claims the checkouts started here. True when one became a licence, which is then stored and
    /// applied; the list is cleared only once the licence is on disk.
    pub fn claim_checkouts(&self, http: &dyn service::Http) -> bool {
        let token = self
            .checkouts
            .claim(http, &endpoints::active(), license::now_secs());
        let Some(token) = token.filter(|t| self.enter_license(t).is_ok()) else {
            return false;
        };
        if license::load_key().as_deref() == Some(token.trim()) {
            self.checkouts.clear();
        }
        true
    }

    /// One background pass against the licensing Worker: claim a purchase paid meanwhile, take the
    /// newest revocation list, then refresh the stored licence when it is near expiry or past it.
    /// Silent on failure; never removes a licence. Nothing stored and nothing bought: no call.
    pub fn sync_license(&self, http: &dyn service::Http) {
        let Some(l) = &self.license else { return };
        self.claim_checkouts(http);
        let ep = endpoints::active();
        let asked = l.token();
        if let Some(fresh) = service::sync(http, &ep, asked.as_deref(), license::now_secs()) {
            // The answer can take a while. A key entered or removed meanwhile is the newer choice.
            if l.replace_token(asked.as_deref(), &fresh) {
                let _ = license::save_key(&fresh);
            }
        }
        l.set_revoked(revocation::load().ids);
        self.refresh();
    }

    /// The Store provider's handle (the Store query thread reports through it).
    pub fn set_store_owned(&self, owned: bool) {
        if let Some(s) = &self.store {
            s.set_owned(owned);
        }
        self.refresh();
    }

    /// The view of settings the rest of the app should read: gated features are switched off
    /// (a locked colour setting falls back to category colours, scheduled tests, the traceroute
    /// map and the GeoIP refresh stay off). The stored values are untouched, so they return with Pro.
    pub fn apply_locks(&self, s: &mut Settings) {
        if !self.allows(Feature::CustomColors) {
            s.accent_color_override.clear();
        }
        if !self.allows(Feature::ScheduledTests) {
            s.net_speed_auto_run = false;
            s.disk_speed_auto_run = false;
        }
        if !self.allows(Feature::Traceroute) {
            s.geoip_auto_update = false;
            s.trace_map_shown = false;
        }
    }

    /// The Markdown snapshot file with the saved test history. Pro (history export).
    pub fn export_snapshot_markdown(
        &self,
        snap: &crate::model::Snapshot,
        speeds: &[crate::speedtest::NetSpeedResult],
        bench: Option<&crate::bench::BenchResult>,
    ) -> Result<String, Locked> {
        crate::export::markdown_file(self, snap, speeds, bench)
    }

    /// `None` when `cmd` may run; otherwise the text to print (and exit 2).
    pub fn cli_gate(&self, cmd: &str) -> Option<String> {
        let f = cli_command_feature(cmd)?;
        (!self.allows(f)).then(|| locked_message(f, &format!("blip-cli {cmd}")))
    }
}

/// A Pro feature was used without Pro.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Locked(pub Feature);

/// The localized "this is a Pro feature" text for the CLI, with the optional-support note.
pub fn locked_message(feature: Feature, what: &str) -> String {
    format!(
        "{what}: {}\n{}\n{}",
        crate::tf("%@ is part of Blip Pro.", &[&feature.name()]),
        crate::t(SUPPORT_NOTE),
        crate::t("Open Blip › Settings › Blip Pro to unlock it.")
    )
}

/// The optional-support note shown on every paywall surface (docs/PRO.md). English is the i18n key.
pub const SUPPORT_NOTE: &str = "Blip Pro is completely optional. Blip is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the free app stays free either way.";

/// What the settings file records about Blip Pro (flattened into `Settings`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct ProState {
    /// The last Microsoft Store answer, so Blip starts offline.
    pub store_owned: bool,
    /// The "some of what you use is now part of Blip Pro" window was answered with Turn Off Pro
    /// Features; it never returns.
    pub migration_handled: bool,
}

/// The entered license key, verified offline each time it is asked.
pub struct LicenseProvider {
    token: RwLock<Option<String>>,
    keys: Vec<String>,
    revoked: RwLock<Vec<String>>,
}

impl LicenseProvider {
    pub fn from_file() -> Self {
        Self::with_token(license::load_key())
    }

    pub fn with_token(token: Option<String>) -> Self {
        Self {
            token: RwLock::new(token),
            keys: endpoints::active().keys,
            revoked: RwLock::new(revocation::load().ids),
        }
    }

    /// Same, trusting `keys` instead of the embedded issuer keys (tests).
    pub fn with_keys(token: Option<String>, keys: Vec<String>) -> Self {
        Self {
            token: RwLock::new(token),
            keys,
            revoked: RwLock::new(Vec::new()),
        }
    }

    /// Replaces the revoked ids (after a newer signed list was stored).
    pub fn set_revoked(&self, ids: Vec<String>) {
        *self.revoked.write().unwrap_or_else(|e| e.into_inner()) = ids;
    }

    pub fn set_token(&self, token: Option<String>) {
        *self.token.write().unwrap_or_else(|e| e.into_inner()) = token;
    }

    /// Puts `fresh` in place of `old`, unless another key took its place since; true when it did.
    pub fn replace_token(&self, old: Option<&str>, fresh: &str) -> bool {
        let mut token = self.token.write().unwrap_or_else(|e| e.into_inner());
        let same = token.as_deref() == old;
        if same {
            *token = Some(fresh.to_string());
        }
        same
    }

    pub fn token(&self) -> Option<String> {
        self.token.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    /// The stored licence when it unlocks now: signed by a pinned key, for this app, not revoked,
    /// and not past its expiry plus the 7-day offline grace.
    pub fn verified(&self) -> Option<Verified> {
        let token = self.token()?;
        let keys: Vec<&str> = self.keys.iter().map(String::as_str).collect();
        let revoked = self.revoked.read().unwrap_or_else(|e| e.into_inner());
        license::verify_with(&token, &keys, license::now_secs(), &revoked).ok()
    }

    pub fn claims(&self) -> Option<Claims> {
        self.verified().map(|v| v.claims)
    }
}

impl Provider for LicenseProvider {
    fn grant(&self) -> Option<Source> {
        self.claims().map(|_| Source::License)
    }
}

/// A former Microsoft Store add-on answer, read from settings. Nothing sets it any more (the Store
/// build sells no add-on), so it stays false; the provider remains so older settings files load.
pub struct StoreProvider {
    owned: AtomicBool,
}

impl StoreProvider {
    pub fn new(cached: bool) -> Self {
        Self {
            owned: AtomicBool::new(cached),
        }
    }

    pub fn set_owned(&self, owned: bool) {
        self.owned.store(owned, Ordering::Relaxed);
    }
}

impl Provider for StoreProvider {
    fn grant(&self) -> Option<Source> {
        self.owned.load(Ordering::Relaxed).then_some(Source::Store)
    }
}

#[cfg(test)]
mod tests;
