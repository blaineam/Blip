//! What the Line Test shows around its numbers: the share card's contents, run progress, gauge
//! fractions and the remembered-server list. Pure data, so it is tested without a window; the app
//! draws it (`blip_app::linecard`).
//!
//! The share card is meant to be posted: it carries the verdict, the speeds and the link, and
//! never an address, hostname or MAC — the server, the port and the interface name are not fields
//! of [`ShareCard`] at all. The only free text is the label the person types themselves.

use serde::{Deserialize, Serialize};

use super::{Length, Overall, Phase, Report, Target};

/// Longest label printed on a card.
pub const LABEL_MAX_CHARS: usize = 40;
/// Servers remembered for the picker.
pub const RECENT_MAX: usize = 5;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ShareCard {
    pub overall: Overall,
    /// English title from the verdict ("Qualified for 10G"); the app translates it.
    pub title: String,
    pub target: Target,
    pub down_mbps: Option<f64>,
    pub up_mbps: Option<f64>,
    /// Negotiated link speed; `None` = unknown (Wi-Fi, virtual).
    pub link_mbps: Option<u64>,
    pub full_duplex: Option<bool>,
    pub latency_ms: Option<f64>,
    pub jitter_ms: Option<f64>,
    /// Worst of the UDP losses (or the ping loss when UDP didn't run).
    pub loss_pct: Option<f64>,
    /// Per-second download then upload, for the small graph.
    pub graph_down: Vec<f64>,
    pub graph_up: Vec<f64>,
    /// Already formatted by the caller (local date).
    pub date: String,
    /// What the person typed, or empty.
    pub label: String,
}

impl ShareCard {
    pub fn from_report(r: &Report, date: &str, label: &str) -> ShareCard {
        let m = &r.measurements;
        let udp_loss = [&m.udp_down, &m.udp_up]
            .into_iter()
            .flatten()
            .map(|u| u.loss_pct())
            .fold(None, |acc: Option<f64>, v| Some(acc.map_or(v, |a| a.max(v))));
        ShareCard {
            overall: r.verdict.overall,
            title: r.verdict.title.clone(),
            target: m.target,
            down_mbps: m.down.as_ref().map(|d| d.mbps),
            up_mbps: m.up.as_ref().map(|u| u.mbps),
            link_mbps: m.link.as_ref().and_then(|l| l.speed_mbps),
            full_duplex: m.link.as_ref().and_then(|l| l.full_duplex),
            latency_ms: m.latency.as_ref().and_then(|l| l.avg_ms),
            jitter_ms: m.latency.as_ref().and_then(|l| l.jitter_ms),
            loss_pct: udp_loss.or_else(|| m.latency.as_ref().map(|l| l.loss_pct())),
            graph_down: m.down.as_ref().map(|d| d.intervals.clone()).unwrap_or_default(),
            graph_up: m.up.as_ref().map(|u| u.intervals.clone()).unwrap_or_default(),
            date: date.trim().to_string(),
            label: clean_label(label),
        }
    }

    /// Every piece of text on the card that isn't a translated caption — what a viewer could read
    /// off it. Tests assert nothing identifying is among them.
    pub fn visible_text(&self) -> Vec<String> {
        let mut v = vec![
            self.title.clone(),
            self.target.label().to_string(),
            self.date.clone(),
        ];
        if !self.label.is_empty() {
            v.push(self.label.clone());
        }
        v
    }
}

/// A label for the card: trimmed, one line, bounded.
pub fn clean_label(s: &str) -> String {
    s.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(LABEL_MAX_CHARS)
        .collect()
}

/// 0..=1 of a gauge/bar: `mbps` against the target's line rate.
pub fn fraction_of_target(mbps: f64, target: Target) -> f64 {
    (mbps / target.mbps()).clamp(0.0, 1.0)
}

/// Rough seconds a phase takes in a run of `length`.
pub fn phase_secs(phase: Phase, length: Length) -> f64 {
    match phase {
        Phase::Link => 1.0,
        Phase::Latency => 10.0,
        Phase::Download | Phase::Upload => length.tcp_secs() as f64,
        Phase::UdpUp | Phase::UdpDown => length.udp_secs() as f64,
        Phase::Idle | Phase::Done => 0.0,
    }
}

const ORDER: [Phase; 6] = [
    Phase::Link,
    Phase::Latency,
    Phase::Download,
    Phase::Upload,
    Phase::UdpUp,
    Phase::UdpDown,
];

/// Overall progress 0..=1: finished phases plus `secs_in_phase` of the running one.
pub fn progress(phase: Phase, secs_in_phase: f64, length: Length) -> f64 {
    let total: f64 = ORDER.iter().map(|p| phase_secs(*p, length)).sum();
    match phase {
        Phase::Idle => 0.0,
        Phase::Done => 1.0,
        p => {
            let before: f64 = ORDER
                .iter()
                .take_while(|q| **q != p)
                .map(|q| phase_secs(*q, length))
                .sum();
            ((before + secs_in_phase.clamp(0.0, phase_secs(p, length))) / total).clamp(0.0, 0.999)
        }
    }
}

/// Puts `host` first in the recent list, dropping a repeat and anything past [`RECENT_MAX`].
pub fn remember_server(recent: &mut Vec<String>, host: &str) {
    let host = host.trim();
    if host.is_empty() {
        return;
    }
    recent.retain(|h| !h.eq_ignore_ascii_case(host));
    recent.insert(0, host.to_string());
    recent.truncate(RECENT_MAX);
}

#[cfg(test)]
mod tests {
    use super::super::verdict::*;
    use super::*;

    fn tcp(mbps: f64) -> TcpResult {
        TcpResult {
            mbps,
            bytes: 1_000_000_000,
            streams: 4,
            retransmits: Some(0),
            intervals: vec![mbps; 10],
            client_cpu_pct: None,
            server_cpu_pct: None,
        }
    }

    fn report() -> Report {
        let m = Measurements {
            target: Target::G10,
            link: Some(LinkInfo {
                interface: "Ethernet 3 (AA:BB:CC:DD:EE:FF)".into(),
                speed_mbps: Some(10_000),
                full_duplex: Some(true),
                ..Default::default()
            }),
            latency: Some(LatencyResult::from_samples(&[
                Some(0.4),
                Some(0.5),
                Some(0.6),
                None,
            ])),
            down: Some(tcp(9400.0)),
            up: Some(tcp(9300.0)),
            udp_down: Some(UdpResult {
                offered_mbps: 4000.0,
                mbps: 4000.0,
                packets: 100_000,
                lost: 50,
                out_of_order: 0,
                jitter_ms: 0.02,
                rcvbuf_bytes: None,
            }),
            udp_up: None,
            notes: vec!["UDP blocked for 192.168.1.50".into()],
            note_tpls: vec![],
        };
        let verdict = evaluate(&m);
        Report {
            host: "nas.home.example:5201".into(),
            port: 5201,
            tcp_secs: 10,
            udp_secs: 5,
            streams: 4,
            measurements: m,
            verdict,
        }
    }

    #[test]
    fn card_carries_the_headline_numbers() {
        let c = ShareCard::from_report(&report(), "Dec 9, 2026", "Office run");
        assert_eq!(c.target, Target::G10);
        assert_eq!(c.down_mbps, Some(9400.0));
        assert_eq!(c.up_mbps, Some(9300.0));
        assert_eq!(c.link_mbps, Some(10_000));
        assert_eq!(c.full_duplex, Some(true));
        assert_eq!(c.graph_down.len(), 10);
        assert_eq!(c.graph_up.len(), 10);
        assert!((c.loss_pct.unwrap() - 50.0 * 100.0 / 100_050.0).abs() < 1e-9);
        assert!(c.latency_ms.unwrap() > 0.0);
        assert_eq!(c.date, "Dec 9, 2026");
        assert_eq!(c.label, "Office run");
    }

    #[test]
    fn card_leaves_out_addresses_hostnames_and_macs() {
        let r = report();
        let c = ShareCard::from_report(&r, "Dec 9, 2026", "");
        // The serialized card is everything a renderer can read.
        let blob = serde_json::to_string(&c).unwrap();
        for secret in [
            "nas.home.example",
            "192.168.1.50",
            "AA:BB:CC",
            "Ethernet 3",
            "5201",
        ] {
            assert!(
                !blob.contains(secret),
                "the serialized card leaks a private field"
            );
        }
        assert!(c.label.is_empty());
        assert!(c.visible_text().iter().all(|t| !t.contains("nas")));
    }

    #[test]
    fn loss_falls_back_to_ping_and_labels_are_bounded() {
        let mut r = report();
        r.measurements.udp_down = None;
        let c = ShareCard::from_report(&r, "d", &format!("  a\n b {}", "x".repeat(100)));
        assert!((c.loss_pct.unwrap() - 25.0).abs() < 1e-9);
        assert_eq!(c.label.chars().count(), LABEL_MAX_CHARS);
        assert!(c.label.starts_with("a b x"));
        r.measurements.latency = None;
        assert_eq!(ShareCard::from_report(&r, "d", "").loss_pct, None);
    }

    #[test]
    fn progress_walks_forward_and_never_finishes_early() {
        let l = Length::Quick;
        let mut last = -1.0;
        for p in ORDER {
            let a = progress(p, 0.0, l);
            assert!(a > last, "{p:?}");
            last = a;
        }
        assert!(progress(Phase::UdpDown, 999.0, l) < 1.0);
        assert_eq!(progress(Phase::Done, 0.0, l), 1.0);
        assert_eq!(progress(Phase::Idle, 0.0, l), 0.0);
    }

    #[test]
    fn gauge_fraction_clamps() {
        assert_eq!(fraction_of_target(5000.0, Target::G10), 0.5);
        assert_eq!(fraction_of_target(20_000.0, Target::G10), 1.0);
        assert_eq!(fraction_of_target(-1.0, Target::G1), 0.0);
    }

    #[test]
    fn recent_servers_dedupe_and_cap() {
        let mut v = Vec::new();
        for h in ["a", "b", "c", "d", "e", "f"] {
            remember_server(&mut v, h);
        }
        assert_eq!(v, ["f", "e", "d", "c", "b"]);
        remember_server(&mut v, " D ");
        assert_eq!(v[0], "D");
        assert_eq!(v.len(), 5);
        remember_server(&mut v, "  ");
        assert_eq!(v.len(), 5);
    }
}
