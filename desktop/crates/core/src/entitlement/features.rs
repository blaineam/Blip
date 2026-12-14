//! The single feature table: which Blip features are part of Blip Pro (docs/PRO.md, owner decision
//! 2026-12-10: the free app is the basic monitor, everything else is Pro). Moving a feature between
//! free and paid is a one-line change here (the `paid` column).

/// A gated feature. The ids match the Mac, iOS and Android apps (docs/PRO.md).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Feature {
    /// More than `SpeedAllowance::FREE_PER_DAY` runs of a speed test a day.
    SpeedTests,
    ScheduledTests,
    CableSpeedTest,
    Traceroute,
    KeepAwake,
    DriveHealth,
    ExternalDisks,
    CustomColors,
    HistoryExport,
    Automation,
    ProcessControl,
}

pub struct FeatureInfo {
    pub feature: Feature,
    /// Cross-platform id.
    pub id: &'static str,
    /// English UI text (also the i18n key) for the short name and the one-line description.
    pub name: &'static str,
    pub blurb: &'static str,
    /// True = needs Blip Pro. Flip to `false` to make a feature free.
    pub paid: bool,
}

macro_rules! row {
    ($f:ident, $id:expr, $name:expr, $blurb:expr) => {
        FeatureInfo {
            feature: Feature::$f,
            id: $id,
            name: $name,
            blurb: $blurb,
            paid: true,
        }
    };
}

pub const FEATURES: &[FeatureInfo] = &[
    row!(
        SpeedTests,
        "speedTests",
        "Unlimited speed tests",
        "More than 2 speed tests a day (the internet and disk speed tests are counted separately)"
    ),
    row!(
        ScheduledTests,
        "scheduledTests",
        "Scheduled tests",
        "Speed tests and disk tests that run on their own, on an interval"
    ),
    row!(
        CableSpeedTest,
        "cableSpeedTest",
        "Cable Speed Test",
        "Qualify an Ethernet run against an iperf3 server, with a result you can share"
    ),
    row!(
        Traceroute,
        "traceroute",
        "Traceroute and map",
        "Live traceroute, the hop map and its offline location database"
    ),
    row!(
        KeepAwake,
        "keepAwake",
        "Keep Awake",
        "Keep this PC awake for a while or until you turn it off, even with the lid closed"
    ),
    row!(
        DriveHealth,
        "driveHealth",
        "Drive health",
        "S.M.A.R.T. and NVMe health: life remaining, spare, wear and temperature"
    ),
    row!(
        ExternalDisks,
        "externalDisks",
        "External disks",
        "List external drives, see their activity and test them (free is the system drive)"
    ),
    row!(
        CustomColors,
        "customColors",
        "Monochrome and custom colors",
        "Monochrome or your own color for the tray and panels (free is category colors)"
    ),
    row!(
        HistoryExport,
        "historyExport",
        "History export",
        "A full device snapshot file to share or save"
    ),
    row!(
        Automation,
        "automation",
        "Automation",
        "Every blip-cli command, for scripts and schedules"
    ),
    row!(
        ProcessControl,
        "processControl",
        "Ending processes",
        "End a process from the top-processes list"
    ),
];

impl Feature {
    pub fn info(self) -> &'static FeatureInfo {
        FEATURES
            .iter()
            .find(|i| i.feature == self)
            .expect("every Feature has a row in FEATURES")
    }

    pub fn id(self) -> &'static str {
        self.info().id
    }

    pub fn is_paid(self) -> bool {
        self.info().paid
    }

    pub fn from_id(id: &str) -> Option<Feature> {
        FEATURES.iter().find(|i| i.id == id).map(|i| i.feature)
    }

    /// The localized short name.
    pub fn name(self) -> String {
        crate::t(self.info().name)
    }
}

/// Every `blip-cli` command that does something. `install-info` (how this copy was installed, for
/// support) is a diagnostic and stays free, like `set launchAtLogin`, which is free in the app too.
pub const CLI_COMMANDS: &[&str] = &[
    "metric",
    "metrics",
    "snapshot",
    "ping",
    "trace",
    "speedtest",
    "line-test",
    "disktest",
    "bench",
    "awake",
    "get",
    "set",
    "settings",
    "open",
];

/// `blip-cli` is automation (docs/PRO.md): every command needs Pro except help, version, the
/// license command and `--demo`, which are not in `CLI_COMMANDS`. An unknown word is not a command
/// and falls through to the usage error.
pub fn cli_command_feature(cmd: &str) -> Option<Feature> {
    CLI_COMMANDS.contains(&cmd).then_some(Feature::Automation)
}
