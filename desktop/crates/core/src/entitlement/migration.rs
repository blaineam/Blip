//! Someone is using a feature that is now Pro (docs/PRO.md, "no grandfathering"): there is no free
//! pass. On launch, after the entitlement check, a person who does not hold Pro but has Pro things
//! configured gets ONE window listing them, with two buttons: unlock, or turn exactly those off.
//! This module is the pure part: what is in use, whether to ask, and what turning off changes.

use super::Feature;
use crate::settings::Settings;

/// Pro features this settings file has switched on. `external_mounts` are the mount points of the
/// non-system volumes the machine has right now (a disk-test folder on one of them counts).
pub fn features_in_use(s: &Settings, external_mounts: &[String]) -> Vec<Feature> {
    let mut v = Vec::new();
    if s.net_speed_auto_run || s.disk_speed_auto_run {
        v.push(Feature::ScheduledTests);
    }
    if s.trace_map_shown {
        v.push(Feature::Traceroute);
    }
    if keep_awake_configured(s) {
        v.push(Feature::KeepAwake);
    }
    if !s.disk_speed_target.is_empty() && is_on_external(&s.disk_speed_target, external_mounts) {
        v.push(Feature::ExternalDisks);
    }
    if !s.accent_color_override.is_empty() {
        v.push(Feature::CustomColors);
    }
    v
}

/// Keep Awake settings beyond the defaults (a timer, lid closed, mouse jiggle).
fn keep_awake_configured(s: &Settings) -> bool {
    s.keep_awake_minutes != 0 || s.keep_awake_lid_closed || s.keep_awake_jiggle
}

/// True when `path` is a mount point of an external volume or inside one.
pub fn is_on_external(path: &str, external_mounts: &[String]) -> bool {
    let p = path.trim().to_ascii_lowercase().replace('\\', "/");
    external_mounts.iter().any(|m| {
        let m = m.trim().to_ascii_lowercase().replace('\\', "/");
        let m = m.trim_end_matches('/');
        !m.is_empty() && (p == m || p.starts_with(&format!("{m}/")))
    })
}

/// Ask when they do not hold Pro, are using something locked, and have not handled it.
pub fn should_prompt(is_pro: bool, in_use: &[Feature], handled: bool) -> bool {
    !is_pro && !in_use.is_empty() && !handled
}

/// Switches exactly `features` off and records that the question was answered, so it never
/// returns. Features that are not listed are left alone.
pub fn turn_off(s: &mut Settings, features: &[Feature]) {
    for f in features {
        match f {
            Feature::ScheduledTests => {
                s.net_speed_auto_run = false;
                s.disk_speed_auto_run = false;
            }
            Feature::Traceroute => s.trace_map_shown = false,
            Feature::KeepAwake => {
                s.keep_awake_minutes = 0;
                s.keep_awake_lid_closed = false;
                s.keep_awake_jiggle = false;
            }
            Feature::ExternalDisks => s.disk_speed_target.clear(),
            Feature::CustomColors => s.accent_color_override.clear(),
            _ => {}
        }
    }
    s.pro.migration_handled = true;
}
