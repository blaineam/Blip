//! Everything the UI reads, owned in one place. A sampler thread refreshes the snapshot and the
//! chart histories every `updateIntervalSecs`; the long-running tools (benchmark, speed tests,
//! traceroute, GeoIP) own their own threads and publish through their handles.

use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, Instant};

use blip_core::bench::{BenchEngine, ThermalSource};
use blip_core::disktest::DiskTester;
use blip_core::entitlement::{migration, Entitlement, Feature, SpeedAllowance, SpeedKind};
use blip_core::geoip::GeoDb;
use blip_core::history::History;
use blip_core::model::Snapshot;
use blip_core::recommend::Recommendation;
use blip_core::settings::{Settings, SpeedServerKind};
use blip_core::speedtest::SpeedTester;
use blip_platform::net::Traceroute;
use blip_platform::{AwakeOptions, KeepAwake};

#[derive(Default, Clone)]
pub struct Histories {
    pub cpu: History,
    pub memory: History,
    pub gpu: History,
    pub disk_read: History,
    pub disk_write: History,
    pub net_down: History,
    pub net_up: History,
    pub ping: History,
}

pub struct Live {
    pub snapshot: Snapshot,
    pub history: Histories,
    pub recommendations: Vec<Recommendation>,
    pub samples: u64,
}

/// Latest temperature for the benchmark's sustained phase, refreshed by the sampler.
#[derive(Default)]
pub struct ThermalBox(Mutex<(Option<f64>, Option<f64>, i32)>);

impl ThermalSource for ThermalBox {
    fn temperature_c(&self) -> Option<f64> {
        self.0.lock().unwrap().0
    }
    fn fan_rpm(&self) -> Option<f64> {
        self.0.lock().unwrap().1
    }
    fn thermal_state(&self) -> i32 {
        self.0.lock().unwrap().2
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct AwakeSession {
    pub options: AwakeOptions,
    /// None = until turned off.
    pub until: Option<std::time::SystemTime>,
}

pub struct Shared {
    pub live: RwLock<Live>,
    pub settings: RwLock<Settings>,
    pub bench: BenchEngine,
    pub speed: SpeedTester,
    pub line: blip_core::linetest::LineTester,
    pub disk: DiskTester,
    pub trace: Traceroute,
    pub geo: GeoDb,
    pub thermal: Arc<ThermalBox>,
    pub awake: Mutex<KeepAwake>,
    pub awake_session: Mutex<Option<AwakeSession>>,
    pub wan_ip: Mutex<Option<String>>,
    /// Blip Pro: the union of the license key, the Store add-on and (later) the Miller Suite.
    pub pro: Entitlement,
    pub store_info: Mutex<StoreInfo>,
    pub license_info: Mutex<LicenseInfo>,
    /// The free daily speed-test counters (docs/PRO.md).
    allowance: Mutex<SpeedAllowance>,
    /// 'Some of what you use is now part of Blip Pro' (docs/PRO.md): see `check_migration`.
    migration: Mutex<MigrationState>,
    /// The Microsoft Store has answered at least once this run (so a Store owner is not asked).
    store_checked: std::sync::atomic::AtomicBool,
    repaint: Mutex<Option<Arc<dyn Fn() + Send + Sync>>>,
    last_auto_net: Mutex<Option<Instant>>,
    last_auto_disk: Mutex<Option<Instant>>,
}

pub type App = Arc<Shared>;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StoreTask {
    /// At start-up: refresh the cached answer and the price.
    Check,
    Buy,
    Restore,
}

/// The one-time 'Some of what you use is now part of Blip Pro' window.
#[derive(Default)]
struct MigrationState {
    checked: bool,
    /// What is in use; `None` = nothing to ask (or already answered).
    pending: Option<Vec<Feature>>,
    /// 'Unlock Blip Pro' was pressed this session: stop showing the window until the next launch.
    dismissed: bool,
}

/// What the Store last told Settings' Blip Pro section.
#[derive(Default, Clone)]
pub struct StoreInfo {
    /// The Store's own formatted price; never hardcoded.
    pub price: Option<String>,
    pub busy: bool,
    pub message: Option<String>,
}

/// The licence purchase flow (the Windows and Linux direct builds; the Store build buys through
/// the Store): a started checkout waits here until the person says they have paid.
#[derive(Default, Clone)]
pub struct LicenseInfo {
    pub busy: bool,
    pub message: Option<String>,
    /// The checkout session to claim; kept for this run only.
    pub session: Option<String>,
}

impl Shared {
    pub fn new() -> App {
        let settings = Settings::load();
        let pro = Entitlement::standard(&settings);
        apply_language(&settings.language);
        let thermal = Arc::new(ThermalBox::default());
        let (model, os) = {
            let s = blip_platform::snapshot_once(Duration::from_millis(10));
            (
                if s.system.model.is_empty() {
                    s.cpu.model.clone()
                } else {
                    s.system.model.clone()
                },
                format!("{} {}", s.system.os_name, s.system.os_version),
            )
        };
        let bench = BenchEngine::new(
            thermal.clone(),
            blip_platform::gpu_compute(),
            model,
            os,
            Some(blip_core::paths::bench_history_file()),
        );
        let speed = SpeedTester::new(
            Arc::new(blip_platform::ping),
            Some(blip_core::paths::speed_history_file()),
        );
        let disk = DiskTester::new(Some(blip_core::paths::disk_history_file()));
        Arc::new(Self {
            live: RwLock::new(Live {
                snapshot: Snapshot::default(),
                history: Histories::default(),
                recommendations: Vec::new(),
                samples: 0,
            }),
            settings: RwLock::new(settings),
            bench,
            speed,
            line: blip_core::linetest::LineTester::new(),
            disk,
            trace: Traceroute::new(),
            geo: GeoDb::new(),
            thermal,
            awake: Mutex::new(KeepAwake::new()),
            awake_session: Mutex::new(None),
            wan_ip: Mutex::new(None),
            pro,
            store_info: Mutex::new(StoreInfo::default()),
            license_info: Mutex::new(LicenseInfo::default()),
            allowance: Mutex::new(SpeedAllowance::load()),
            migration: Mutex::new(MigrationState::default()),
            store_checked: std::sync::atomic::AtomicBool::new(false),
            repaint: Mutex::new(None),
            last_auto_net: Mutex::new(None),
            last_auto_disk: Mutex::new(None),
        })
    }

    pub fn set_repaint(&self, f: Arc<dyn Fn() + Send + Sync>) {
        self.speed.set_notify(f.clone());
        self.line.set_notify(f.clone());
        self.disk.set_notify(f.clone());
        *self.repaint.lock().unwrap() = Some(f);
    }

    pub fn repaint(&self) {
        if let Some(f) = self.repaint.lock().unwrap().clone() {
            f();
        }
    }

    pub fn repaint_fn(&self) -> Option<Arc<dyn Fn() + Send + Sync>> {
        self.repaint.lock().unwrap().clone()
    }

    /// The settings the app acts on: Pro-gated values are switched off while locked.
    pub fn settings(&self) -> Settings {
        let mut s = self.settings_raw();
        self.pro.apply_locks(&mut s);
        s
    }

    /// The stored settings, untouched by Pro locks (the Settings window edits these).
    pub fn settings_raw(&self) -> Settings {
        self.settings.read().unwrap().clone()
    }

    /// Where the purchase page sends people back to (an allowed origin on the Worker; the app
    /// itself claims the session, so this page needs no code).
    const LICENSE_RETURN_URL: &'static str = "https://wemiller.com/blip/";

    /// Background pass against the licensing Worker: newest revocation list, and a refresh of the
    /// stored licence when it is near expiry. Silent, never removes a licence.
    pub fn license_sync(self: &App) {
        let me = self.clone();
        let _ = std::thread::Builder::new()
            .name("blip-license".into())
            .spawn(move || {
                me.pro.sync_license(&blip_core::entitlement::service::Net);
                me.repaint();
            });
    }

    /// Starts the one-time purchase: opens Stripe's checkout in the browser.
    pub fn license_buy(self: &App) {
        self.license_task(|me| {
            let ep = blip_core::entitlement::endpoints::active();
            let c = blip_core::entitlement::service::checkout(
                &blip_core::entitlement::service::Net,
                &ep,
                Self::LICENSE_RETURN_URL,
            )?;
            me.license_info.lock().unwrap().session = Some(c.session_id);
            blip_platform::open(&c.url);
            Ok("When you've paid, come back and press I've paid.".to_string())
        });
    }

    /// Claims the started checkout and keeps the licence it returns.
    pub fn license_claim(self: &App) {
        use blip_core::entitlement::service::{claim, Claim, Net};
        self.license_task(|me| {
            let Some(session) = me.license_info.lock().unwrap().session.clone() else {
                return Err("Start the purchase first.".to_string());
            };
            let ep = blip_core::entitlement::endpoints::active();
            match claim(&Net, &ep, &session)? {
                Claim::Pending => Ok("The payment isn't confirmed yet. Try again in a moment.".to_string()),
                Claim::Licence(token) => match me.pro.enter_license(&token) {
                    Ok(_) => {
                        me.license_info.lock().unwrap().session = None;
                        Ok("License key accepted. Thank you!".to_string())
                    }
                    Err(e) => Err(e.message().to_string()),
                },
            }
        });
    }

    fn license_task(self: &App, work: impl FnOnce(&App) -> Result<String, String> + Send + 'static) {
        {
            let mut i = self.license_info.lock().unwrap();
            if i.busy {
                return;
            }
            i.busy = true;
            i.message = None;
        }
        let me = self.clone();
        let _ = std::thread::Builder::new()
            .name("blip-license".into())
            .spawn(move || {
                let r = work(&me);
                let mut i = me.license_info.lock().unwrap();
                i.message = Some(r.unwrap_or_else(|e| e));
                i.busy = false;
                drop(i);
                me.repaint();
            });
    }

    /// Asks the Microsoft Store about the `blip_pro` add-on on a worker thread. Does nothing
    /// outside a Store package; offline, the answer cached in settings stays in force.
    pub fn store_task(self: &App, task: StoreTask) {
        if !blip_platform::is_packaged() {
            return;
        }
        {
            let mut i = self.store_info.lock().unwrap();
            if i.busy {
                return;
            }
            i.busy = true;
            i.message = None;
        }
        let me = self.clone();
        std::thread::Builder::new()
            .name("blip-store".into())
            .spawn(move || {
                let owned = match task {
                    StoreTask::Buy => blip_platform::store::purchase(),
                    _ => blip_platform::store::owned(),
                };
                let price = (task == StoreTask::Check).then(blip_platform::store::price);
                let mut message = None;
                match owned {
                    Ok(owned) => {
                        me.pro.set_store_owned(owned);
                        me.update_settings(|s| s.pro.store_owned = owned);
                        if !owned && task == StoreTask::Restore {
                            message = Some("Nothing to restore.".to_string());
                        }
                    }
                    Err(e) => message = (task != StoreTask::Check).then_some(e),
                }
                me.store_checked.store(true, std::sync::atomic::Ordering::Relaxed);
                let mut i = me.store_info.lock().unwrap();
                if let Some(Ok(p)) = price {
                    i.price = Some(p).filter(|p| !p.is_empty());
                }
                i.message = message;
                i.busy = false;
                drop(i);
                me.repaint();
            })
            .expect("spawn store check");
    }

    /// Applies a settings change and persists it.
    pub fn update_settings(&self, f: impl FnOnce(&mut Settings)) {
        let mut s = self.settings.write().unwrap();
        let before = s.clone();
        f(&mut s);
        if *s != before {
            s.save();
            if s.language != before.language {
                apply_language(&s.language);
            }
        }
    }

    pub fn snapshot(&self) -> Snapshot {
        self.live.read().unwrap().snapshot.clone()
    }

    /// Starts the sampling thread.
    pub fn start_sampler(self: &App) {
        let me = self.clone();
        std::thread::Builder::new()
            .name("blip-sampler".into())
            .spawn(move || {
                let mut sampler = blip_platform::Sampler::new();
                loop {
                    let started = Instant::now();
                    let settings = me.settings();
                    sampler.set_ping_target(&settings.ping_target);
                    let snap = sampler.sample();
                    me.ingest(snap, &settings);
                    me.housekeeping(&settings);
                    me.repaint();
                    let interval = Duration::from_secs(settings.update_interval_secs.clamp(1, 10));
                    std::thread::sleep(interval.saturating_sub(started.elapsed()));
                }
            })
            .expect("spawn sampler");
    }

    fn ingest(&self, snap: Snapshot, settings: &Settings) {
        *self.thermal.0.lock().unwrap() = (
            snap.thermal.cpu_c.or(snap.gpu.temperature_c),
            snap.thermal.fans.first().map(|f| f.rpm as f64),
            snap.thermal.level.rank(),
        );
        let mut recs = blip_core::recommend::analyze(&snap);
        recs.retain(|r| !settings.dismissed_recommendations.contains(&r.id));
        let mut live = self.live.write().unwrap();
        let first = live.samples == 0;
        live.samples += 1;
        let h = &mut live.history;
        h.cpu.push(snap.cpu.total);
        h.memory.push(snap.memory.usage_pct());
        h.gpu.push(snap.gpu.utilization);
        if !first {
            h.disk_read.push(snap.disk.read_bps as f64);
            h.disk_write.push(snap.disk.write_bps as f64);
            h.net_down.push(snap.network.down_bps as f64);
            h.net_up.push(snap.network.up_bps as f64);
        }
        if let Some(p) = snap.network.ping_ms {
            h.ping.push(p);
        }
        live.snapshot = snap;
        live.recommendations = recs;
    }

    /// Timers that live outside any panel: Keep Awake expiry + battery guard, interval speed
    /// tests (self-hosted only, never on metered networks), interval disk tests (skip worn
    /// drives), daily GeoIP refresh.
    fn housekeeping(&self, settings: &Settings) {
        let snap = self.snapshot();
        let mut session = self.awake_session.lock().unwrap();
        if let Some(s) = *session {
            let expired = s.until.is_some_and(|u| std::time::SystemTime::now() >= u);
            let low_battery = s.options.ignore_lid
                && snap.battery.present
                && !snap.battery.plugged_in
                && snap.battery.level <= 10.0;
            // Keep Awake is Pro: a session that outlives the entitlement is released.
            let locked = !self.pro.allows(Feature::KeepAwake);
            if expired || low_battery || locked {
                self.awake.lock().unwrap().release();
                *session = None;
            }
        }
        drop(session);
        self.check_migration(&snap);

        if settings.net_speed_auto_run
            && settings.speed_test_server_kind == SpeedServerKind::SelfHosted
            && !snap.network.metered
            && due(&self.last_auto_net, settings.net_speed_interval)
            && !self.speed.is_running()
        {
            if let Some(base) = blip_core::speedtest::normalize_base(&settings.speed_test_open_speed_test_url)
            {
                self.speed.start_self_hosted(base);
            }
        }
        if settings.disk_speed_auto_run
            && due(&self.last_auto_disk, settings.disk_speed_interval)
            && !self.disk.state().running
        {
            let worn = snap
                .disk
                .drives
                .iter()
                .filter_map(|d| d.life_remaining())
                .any(|l| l < 30);
            if !worn {
                let (dir, label) = disk_target(settings, &snap, self.pro.allows(Feature::ExternalDisks));
                self.disk.start(settings.disk_speed_size, dir, label);
            }
        }
        if settings.geoip_auto_update {
            self.geo.auto_update_check(self.repaint_fn());
        }
    }

    /// Starts Keep Awake. False (nothing started) without Blip Pro.
    pub fn start_awake(&self, minutes: u32, options: AwakeOptions) -> bool {
        if !self.pro.allows(Feature::KeepAwake) {
            return false;
        }
        let mut a = self.awake.lock().unwrap();
        a.engage(options);
        let until =
            (minutes > 0).then(|| std::time::SystemTime::now() + Duration::from_secs(minutes as u64 * 60));
        *self.awake_session.lock().unwrap() = Some(AwakeSession { options, until });
        true
    }

    pub fn stop_awake(&self) {
        self.awake.lock().unwrap().release();
        *self.awake_session.lock().unwrap() = None;
    }

    pub fn awake(&self) -> Option<AwakeSession> {
        *self.awake_session.lock().unwrap()
    }

    /// Today's date in the person's local calendar (the free allowance resets at local midnight).
    pub fn local_day() -> String {
        chrono::Local::now().format("%Y-%m-%d").to_string()
    }

    /// True while a free run is left today (or with Pro).
    pub fn can_run_speed(&self, kind: SpeedKind) -> bool {
        self.allowance
            .lock()
            .unwrap()
            .can_run(kind, &Self::local_day(), self.pro.allows(Feature::SpeedTests))
    }

    /// Counts one run when it starts; false (and nothing counted) when today's free runs are spent.
    pub fn consume_speed(&self, kind: SpeedKind) -> bool {
        let mut a = self.allowance.lock().unwrap();
        let ok = a.consume(kind, &Self::local_day(), self.pro.allows(Feature::SpeedTests));
        if ok {
            a.save();
        }
        ok
    }

    /// Starts the internet speed test from the panel. False when today's free runs are spent.
    pub fn start_speed_test(&self) -> bool {
        if !self.consume_speed(SpeedKind::Internet) {
            return false;
        }
        let s = self.settings();
        match s.speed_test_server_kind {
            SpeedServerKind::SelfHosted => {
                if let Some(base) = blip_core::speedtest::normalize_base(&s.speed_test_open_speed_test_url) {
                    self.speed.start_self_hosted(base);
                }
            }
            SpeedServerKind::Public => crate::publictest::start(self.speed.clone()),
        }
        true
    }

    /// Starts a disk speed test (manual runs are counted against the free daily allowance).
    pub fn start_disk_test(&self, size_mb: u32, dir: std::path::PathBuf, label: String) -> bool {
        if !self.consume_speed(SpeedKind::Disk) {
            return false;
        }
        self.disk.start(size_mb, dir, label);
        true
    }

    /// Starts a live traceroute. False without Blip Pro.
    pub fn start_trace(&self, target: &str) -> bool {
        if !self.pro.allows(Feature::Traceroute) {
            return false;
        }
        let _ = self.trace.start(target, self.repaint_fn());
        true
    }

    /// Starts the Cable Speed Test (iperf3 line test). False without Blip Pro.
    pub fn start_line_test(&self, cfg: blip_core::linetest::Config) -> bool {
        if !self.pro.allows(Feature::CableSpeedTest) {
            return false;
        }
        self.line.start(cfg);
        true
    }

    /// Ends a process. Pro (`processControl`); `Err` carries the text to show.
    pub fn kill_process(&self, pid: u32) -> Result<(), String> {
        if !self.pro.allows(Feature::ProcessControl) {
            return Err(blip_core::tf(
                "%@ is part of Blip Pro.",
                &[&Feature::ProcessControl.name()],
            ));
        }
        blip_platform::kill_process(pid)
    }

    /// The first time the first sample is in (and, in a Store build, the Store has answered):
    /// if there is no Pro but something Pro is configured, remember what, once.
    fn check_migration(&self, snap: &Snapshot) {
        let mut m = self.migration.lock().unwrap();
        if m.checked {
            return;
        }
        if blip_platform::is_packaged() && !self.store_checked.load(std::sync::atomic::Ordering::Relaxed) {
            return;
        }
        m.checked = true;
        let raw = self.settings_raw();
        let in_use = migration::features_in_use(&raw, &external_mounts(snap));
        if migration::should_prompt(self.pro.is_pro(), &in_use, raw.pro.migration_handled) {
            m.pending = Some(in_use);
        }
    }

    /// What the migration window lists, while it should be on screen.
    pub fn migration_pending(&self) -> Option<Vec<Feature>> {
        let m = self.migration.lock().unwrap();
        if m.dismissed || self.pro.is_pro() {
            return None;
        }
        m.pending.clone()
    }

    /// 'Turn Off Pro Features': switches exactly the listed ones off and never asks again.
    pub fn migration_turn_off(&self) {
        let features = self.migration.lock().unwrap().pending.take().unwrap_or_default();
        self.update_settings(|s| migration::turn_off(s, &features));
    }

    /// 'Unlock Blip Pro': hide the window for this run; it returns next launch if still unanswered.
    pub fn migration_unlock(&self) {
        self.migration.lock().unwrap().dismissed = true;
    }
}

/// "" = follow the OS language.
pub fn apply_language(choice: &str) {
    let tag = if choice.is_empty() {
        blip_platform::ui_language()
    } else {
        choice.to_string()
    };
    blip_core::i18n::set_language(&tag);
}

/// Interval timer: true once per `minutes` (the first call only arms it).
fn due(last: &Mutex<Option<Instant>>, minutes: u32) -> bool {
    let mut l = last.lock().unwrap();
    match *l {
        None => {
            *l = Some(Instant::now());
            false
        }
        Some(t) if t.elapsed() >= Duration::from_secs(minutes.max(5) as u64 * 60) => {
            *l = Some(Instant::now());
            true
        }
        _ => false,
    }
}

/// Mount points of every volume except the system one (docs/PRO.md: external disks are Pro).
pub fn external_mounts(snap: &Snapshot) -> Vec<String> {
    let sys = snap.disk.system_volume().map(|v| v.mount.clone());
    snap.disk
        .volumes
        .iter()
        .filter(|v| Some(&v.mount) != sys.as_ref())
        .map(|v| v.mount.clone())
        .collect()
}

/// Where the disk test writes: the chosen folder, or the system drive's temp folder. Without
/// `external_ok` (Blip Pro) a folder on an external volume is ignored.
pub fn disk_target(settings: &Settings, snap: &Snapshot, external_ok: bool) -> (std::path::PathBuf, String) {
    if !settings.disk_speed_target.is_empty()
        && (external_ok || !migration::is_on_external(&settings.disk_speed_target, &external_mounts(snap)))
    {
        let p = std::path::PathBuf::from(&settings.disk_speed_target);
        return (p.clone(), p.display().to_string());
    }
    let label = snap
        .disk
        .system_volume()
        .map(|v| v.mount.clone())
        .unwrap_or_else(|| "System drive".into());
    (std::env::temp_dir(), label)
}

/// A writable folder on `mount` for a one-click per-volume test.
pub fn folder_on_volume(mount: &str) -> std::path::PathBuf {
    let temp = std::env::temp_dir();
    if temp
        .to_string_lossy()
        .to_ascii_lowercase()
        .starts_with(&mount.to_ascii_lowercase())
    {
        return temp;
    }
    let p = std::path::Path::new(mount).join(".blip-speedtest");
    let _ = std::fs::create_dir_all(&p);
    p
}

#[cfg(test)]
mod tests {
    use super::*;
    use blip_core::model::Volume;

    fn snap() -> Snapshot {
        let mut s = Snapshot::default();
        let vol = |m: &str, sys: bool| Volume {
            mount: m.into(),
            is_system: sys,
            ..Default::default()
        };
        s.disk.volumes = vec![vol("D:\\", false), vol("C:\\", true), vol("E:\\", false)];
        s
    }

    #[test]
    fn external_mounts_are_every_volume_but_the_system_one() {
        assert_eq!(external_mounts(&snap()), ["D:\\", "E:\\"]);
        assert!(external_mounts(&Snapshot::default()).is_empty());
    }

    #[test]
    fn disk_target_ignores_an_external_folder_without_pro() {
        let s = Settings {
            disk_speed_target: "E:\\bench".into(),
            ..Settings::default()
        };
        let (dir, label) = disk_target(&s, &snap(), false);
        assert_eq!((dir, label.as_str()), (std::env::temp_dir(), "C:\\"));
        let (dir, label) = disk_target(&s, &snap(), true);
        assert_eq!(
            (dir, label.as_str()),
            (std::path::PathBuf::from("E:\\bench"), "E:\\bench")
        );
        // A folder on the system drive is free.
        let own = Settings {
            disk_speed_target: "C:\\tests".into(),
            ..Settings::default()
        };
        assert_eq!(disk_target(&own, &snap(), false).1, "C:\\tests");
    }
}
