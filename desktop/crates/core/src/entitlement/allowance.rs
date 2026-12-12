//! The free daily allowance for speed tests (docs/PRO.md): the free app may run the internet speed
//! test twice a day and the disk speed test twice a day, counted per local calendar day. Pro is
//! unlimited. Pure: the caller passes today's local date as `YYYY-MM-DD`, so tests need no clock.
//! Same semantics as the Swift `SpeedAllowance` (used / remaining / can_run / consume).

use serde::{Deserialize, Serialize};

/// Free runs per kind per day.
pub const FREE_PER_DAY: u32 = 2;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum SpeedKind {
    Internet,
    Disk,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
struct Counter {
    day: String,
    count: u32,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct SpeedAllowance {
    internet: Counter,
    disk: Counter,
}

impl SpeedAllowance {
    fn counter(&self, kind: SpeedKind) -> &Counter {
        match kind {
            SpeedKind::Internet => &self.internet,
            SpeedKind::Disk => &self.disk,
        }
    }

    fn counter_mut(&mut self, kind: SpeedKind) -> &mut Counter {
        match kind {
            SpeedKind::Internet => &mut self.internet,
            SpeedKind::Disk => &mut self.disk,
        }
    }

    /// Runs used on `today` (a counter from another day reads as zero).
    pub fn used(&self, kind: SpeedKind, today: &str) -> u32 {
        let c = self.counter(kind);
        if c.day == today {
            c.count
        } else {
            0
        }
    }

    /// `None` means unlimited (Pro).
    pub fn remaining(&self, kind: SpeedKind, today: &str, pro: bool) -> Option<u32> {
        (!pro).then(|| FREE_PER_DAY.saturating_sub(self.used(kind, today)))
    }

    pub fn can_run(&self, kind: SpeedKind, today: &str, pro: bool) -> bool {
        pro || self.used(kind, today) < FREE_PER_DAY
    }

    /// Records one run. Call when a run starts; returns false (and records nothing) when the free
    /// allowance is spent. Pro runs are not counted.
    pub fn consume(&mut self, kind: SpeedKind, today: &str, pro: bool) -> bool {
        if !self.can_run(kind, today, pro) {
            return false;
        }
        if !pro {
            let n = self.used(kind, today) + 1;
            *self.counter_mut(kind) = Counter {
                day: today.to_string(),
                count: n,
            };
        }
        true
    }

    pub fn load() -> Self {
        crate::paths::load_json(&crate::paths::speed_allowance_file()).unwrap_or_default()
    }

    pub fn save(&self) {
        crate::paths::save_json(&crate::paths::speed_allowance_file(), self);
    }
}

/// The text shown where the Run button would be once the free runs are spent.
pub fn limit_message() -> String {
    crate::tf(
        "You have used today's %lld free speed tests.",
        &[&FREE_PER_DAY],
    )
}
