//! The Line Quality verdict: a pure function over the measurements. The Swift app implements
//! the same rules with the same thresholds and finding codes (`LINE-QUALITY-SPEC.md`), so tests
//! on both sides agree. Nothing here touches the network.

use serde::{Deserialize, Serialize};

/// The Ethernet speed being qualified.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum Target {
    #[serde(rename = "1g")]
    G1,
    #[serde(rename = "2.5g")]
    G2_5,
    #[serde(rename = "5g")]
    G5,
    #[default]
    #[serde(rename = "10g")]
    G10,
}

impl Target {
    pub const ALL: [Target; 4] = [Target::G1, Target::G2_5, Target::G5, Target::G10];

    pub fn mbps(self) -> f64 {
        match self {
            Target::G1 => 1000.0,
            Target::G2_5 => 2500.0,
            Target::G5 => 5000.0,
            Target::G10 => 10000.0,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Target::G1 => "1G",
            Target::G2_5 => "2.5G",
            Target::G5 => "5G",
            Target::G10 => "10G",
        }
    }

    /// Parses "1g", "2.5g", "5G", "10g", or a bare Mbit/s number.
    pub fn parse(s: &str) -> Option<Target> {
        match s.trim().to_ascii_lowercase().as_str() {
            "1g" | "1" | "1000" => Some(Target::G1),
            "2.5g" | "2.5" | "2500" => Some(Target::G2_5),
            "5g" | "5" | "5000" => Some(Target::G5),
            "10g" | "10" | "10000" => Some(Target::G10),
            _ => None,
        }
    }

    /// TCP payload efficiency at MTU 1500 (1448 / 1538) applied to the line rate.
    pub fn goodput_ceiling(self) -> f64 {
        self.mbps() * 0.94
    }

    /// The lowest TCP throughput that passes: 90% of the goodput ceiling.
    pub fn throughput_pass(self) -> f64 {
        self.goodput_ceiling() * 0.90
    }

    /// Offered UDP load per direction (total over all streams): 40% of the target, capped at
    /// 500 Mbit/s (a stock single-threaded iperf3 server loses packets above that, which says
    /// nothing about the cable; 500 Mbit/s is plenty to expose frame corruption).
    pub fn udp_offered_bps(self) -> u64 {
        (self.mbps() * 0.4).min(500.0) as u64 * 1_000_000
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Category {
    Link,
    Cable,
    Host,
    Server,
    Info,
}

impl Category {
    /// Link and cable findings are the ones that make a run "bad".
    pub fn is_line(self) -> bool {
        matches!(self, Category::Link | Category::Cable)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Severity {
    Pass,
    Warn,
    Fail,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Finding {
    pub category: Category,
    pub severity: Severity,
    pub code: String,
    pub message: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Overall {
    Pass,
    HostLimited,
    Warn,
    Fail,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Verdict {
    pub overall: Overall,
    pub title: String,
    /// Sorted worst first (stable within a severity).
    pub findings: Vec<Finding>,
}

/// The local interface used to reach the server. `None` fields are unknown, never zero.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct LinkInfo {
    pub interface: String,
    pub speed_mbps: Option<u64>,
    /// `Some(true)` = full duplex.
    pub full_duplex: Option<bool>,
    /// The test ran over Wi-Fi, which says nothing about a cable run.
    #[serde(default)]
    pub wifi: bool,
    /// The adapter hangs off a USB link that can't carry more than this many Mbit/s (a USB 2.0
    /// adapter or port: 480). A host limit, never the cable's.
    #[serde(default)]
    pub usb_limit_mbps: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct LatencyResult {
    pub sent: u32,
    pub lost: u32,
    pub min_ms: Option<f64>,
    pub avg_ms: Option<f64>,
    pub p50_ms: Option<f64>,
    pub p95_ms: Option<f64>,
    pub p99_ms: Option<f64>,
    pub max_ms: Option<f64>,
    /// Mean absolute difference of consecutive replies.
    pub jitter_ms: Option<f64>,
}

impl LatencyResult {
    pub fn loss_pct(&self) -> f64 {
        if self.sent == 0 {
            0.0
        } else {
            self.lost as f64 * 100.0 / self.sent as f64
        }
    }

    /// Folds raw round-trip times (`None` = lost) into the summary.
    pub fn from_samples(samples: &[Option<f64>]) -> LatencyResult {
        let ok: Vec<f64> = samples.iter().flatten().copied().collect();
        let mut sorted = ok.clone();
        sorted.sort_by(|a, b| a.total_cmp(b));
        let pct = |p: f64| -> Option<f64> {
            if sorted.is_empty() {
                return None;
            }
            let idx = ((p / 100.0) * (sorted.len() as f64 - 1.0)).round() as usize;
            Some(sorted[idx.min(sorted.len() - 1)])
        };
        let jitter = if ok.len() > 1 {
            Some(ok.windows(2).map(|w| (w[1] - w[0]).abs()).sum::<f64>() / (ok.len() - 1) as f64)
        } else {
            None
        };
        LatencyResult {
            sent: samples.len() as u32,
            lost: (samples.len() - ok.len()) as u32,
            min_ms: sorted.first().copied(),
            avg_ms: (!ok.is_empty()).then(|| ok.iter().sum::<f64>() / ok.len() as f64),
            p50_ms: pct(50.0),
            p95_ms: pct(95.0),
            p99_ms: pct(99.0),
            max_ms: sorted.last().copied(),
            jitter_ms: jitter,
        }
    }
}

/// One TCP direction.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct TcpResult {
    pub mbps: f64,
    pub bytes: u64,
    pub streams: u32,
    /// `None` = the sender's stack didn't say (not zero).
    pub retransmits: Option<u64>,
    /// Per-second total Mbit/s.
    pub intervals: Vec<f64>,
    /// This process, as % of one core.
    pub client_cpu_pct: Option<f64>,
    pub server_cpu_pct: Option<f64>,
}

impl TcpResult {
    /// Retransmitted segments as a percentage of segments sent (1448-byte payloads).
    pub fn retransmit_pct(&self) -> Option<f64> {
        let r = self.retransmits?;
        let segs = (self.bytes as f64 / 1448.0).max(1.0);
        Some(r as f64 * 100.0 / segs)
    }
}

/// One UDP direction at a fixed offered load.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct UdpResult {
    pub offered_mbps: f64,
    pub mbps: f64,
    pub packets: u64,
    pub lost: u64,
    pub out_of_order: u64,
    pub jitter_ms: f64,
    /// Receive buffer the receiving socket was granted (bytes), when this side received.
    pub rcvbuf_bytes: Option<u64>,
}

impl UdpResult {
    pub fn loss_pct(&self) -> f64 {
        let total = self.packets + self.lost;
        if total == 0 {
            0.0
        } else {
            self.lost as f64 * 100.0 / total as f64
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct Measurements {
    pub target: Target,
    pub link: Option<LinkInfo>,
    pub latency: Option<LatencyResult>,
    pub down: Option<TcpResult>,
    pub up: Option<TcpResult>,
    pub udp_down: Option<UdpResult>,
    pub udp_up: Option<UdpResult>,
    /// Phases that couldn't run (e.g. UDP blocked); each becomes a warning so the run can't pass
    /// by default.
    #[serde(default)]
    pub notes: Vec<String>,
}

fn finding(category: Category, severity: Severity, code: &str, message: String) -> Finding {
    Finding {
        category,
        severity,
        code: code.to_string(),
        message,
    }
}

fn gbit(mbps: f64) -> String {
    if mbps >= 1000.0 {
        format!("{:.1} Gbit/s", mbps / 1000.0)
    } else {
        format!("{mbps:.0} Mbit/s")
    }
}

const DIRS: [(&str, &str); 2] = [("down", "download"), ("up", "upload")];

fn tcp_of<'a>(m: &'a Measurements, dir: &str) -> Option<&'a TcpResult> {
    if dir == "down" {
        m.down.as_ref()
    } else {
        m.up.as_ref()
    }
}

fn udp_of<'a>(m: &'a Measurements, dir: &str) -> Option<&'a UdpResult> {
    if dir == "down" {
        m.udp_down.as_ref()
    } else {
        m.udp_up.as_ref()
    }
}

/// Median of per-second rates; `None` when empty.
fn median(v: &[f64]) -> Option<f64> {
    if v.is_empty() {
        return None;
    }
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    Some(if n % 2 == 1 {
        s[n / 2]
    } else {
        (s[n / 2 - 1] + s[n / 2]) / 2.0
    })
}

/// Seconds below 50% of the median (and whether any fell under 10%), skipping the 2 s ramp.
fn stability_dips(intervals: &[f64]) -> Option<(usize, bool)> {
    let steady: Vec<f64> = intervals.iter().skip(2).copied().collect();
    let med = median(&steady)?;
    if med <= 0.0 {
        return None;
    }
    let dips = steady.iter().filter(|v| **v < med * 0.5).count();
    let crater = steady.iter().any(|v| *v < med * 0.1);
    Some((dips, crater))
}

pub fn evaluate(m: &Measurements) -> Verdict {
    use Category::*;
    use Severity::*;
    let target = m.target;
    let mut f: Vec<Finding> = Vec::new();

    // --- link -------------------------------------------------------------------------------
    let mut link_bad = false;
    match &m.link {
        Some(l) => {
            if l.wifi {
                f.push(finding(
                    Info,
                    Warn,
                    "link.medium",
                    format!(
                        "{} ran over Wi-Fi, which says nothing about a cable run.",
                        l.interface
                    ),
                ));
            }
            match l.speed_mbps {
                Some(s) if (s as f64) < target.mbps() => {
                    link_bad = true;
                    f.push(finding(
                        Link,
                        Fail,
                        "link.speed",
                        format!(
                            "{} negotiated {} but {} needs {}. A worn or too-short-rated cable, a bad connector or a port that can't do {} makes the link drop to a lower speed.",
                            l.interface,
                            gbit(s as f64),
                            target.label(),
                            gbit(target.mbps()),
                            target.label()
                        ),
                    ))
                }
                Some(s) => f.push(finding(
                    Link,
                    Pass,
                    "link.speed",
                    format!("{} negotiated {}.", l.interface, gbit(s as f64)),
                )),
                None => f.push(finding(
                    Info,
                    Pass,
                    "link.speed",
                    "The negotiated link speed isn't available for this connection (Wi-Fi or a virtual adapter).".into(),
                )),
            }
            match l.full_duplex {
                Some(false) => {
                    link_bad = true;
                    f.push(finding(
                        Link,
                        Fail,
                        "link.duplex",
                        "The link negotiated half duplex, a sign of a bad cable or port.".into(),
                    ))
                }
                Some(true) => f.push(finding(Link, Pass, "link.duplex", "Full duplex.".into())),
                None => f.push(finding(
                    Info,
                    Pass,
                    "link.duplex",
                    "Duplex isn't reported for this connection.".into(),
                )),
            }
            if let Some(u) = l.usb_limit_mbps {
                f.push(finding(
                    Info,
                    Pass,
                    "link.usb",
                    format!(
                        "The adapter is on a USB link limited to about {}.",
                        gbit(u as f64)
                    ),
                ));
            }
        }
        None => f.push(finding(
            Info,
            Pass,
            "link.speed",
            "The local link speed couldn't be read.".into(),
        )),
    }

    // --- TCP retransmits --------------------------------------------------------------------
    let mut retrans_sev = [Pass, Pass];
    for (i, (code, name)) in DIRS.iter().enumerate() {
        let Some(r) = tcp_of(m, code) else { continue };
        let c = format!("tcp.retransmits.{code}");
        match r.retransmit_pct() {
            None => f.push(finding(
                Info,
                Pass,
                &c,
                format!("TCP retransmits weren't reported for the {name}."),
            )),
            Some(p) => {
                let sev = if p > 1.0 {
                    Fail
                } else if p > 0.1 {
                    Warn
                } else {
                    Pass
                };
                retrans_sev[i] = sev;
                let n = r.retransmits.unwrap_or(0);
                let msg = match sev {
                    Pass => format!("{name}: {n} retransmits ({p:.3}%), clean."),
                    Warn => format!("{name}: {p:.2}% of TCP segments were retransmitted ({n}); the line is dropping or corrupting some frames."),
                    Fail => format!("{name}: {p:.2}% of TCP segments were retransmitted ({n}); the line is losing frames, which is typical of a bad cable or connector."),
                };
                f.push(finding(Cable, sev, &c, msg));
            }
        }
    }

    // --- latency ----------------------------------------------------------------------------
    let mut latency_loss = false;
    if let Some(l) = &m.latency {
        let loss = l.loss_pct();
        let sev = if l.lost == 0 {
            Pass
        } else if loss > 2.0 {
            Fail
        } else if loss > 1.0 {
            Warn
        } else {
            Pass // a stray probe in a hundred is noise on a loaded host, not a cable fault
        };
        latency_loss = loss > 1.0;
        f.push(finding(
            Cable,
            sev,
            "latency.loss",
            match sev {
                Pass if l.lost == 0 => format!("{} latency probes, none lost.", l.sent),
                Pass => format!(
                    "{} of {} latency probes were lost ({loss:.1}%), within noise.",
                    l.lost, l.sent
                ),
                _ => format!("{} of {} latency probes were lost ({loss:.1}%).", l.lost, l.sent),
            },
        ));
        if let Some(p99) = l.p99_ms {
            let sev = if p99 > 20.0 { Warn } else { Pass };
            f.push(finding(
                Cable,
                sev,
                "latency.p99",
                if sev == Pass {
                    format!("Latency p99 {p99:.2} ms.")
                } else {
                    format!("Latency p99 {p99:.1} ms is high for a LAN (over 20 ms).")
                },
            ));
        }
    }

    // --- stability --------------------------------------------------------------------------
    let mut stability_bad = false;
    for (code, name) in DIRS {
        let Some(r) = tcp_of(m, code) else { continue };
        let Some((dips, crater)) = stability_dips(&r.intervals) else {
            continue;
        };
        let sev = if crater || dips >= 3 {
            Fail
        } else if dips >= 2 {
            Warn
        } else {
            Pass
        };
        stability_bad |= sev != Pass;
        f.push(finding(
            Cable,
            sev,
            &format!("stability.{code}"),
            match sev {
                Pass => format!("{name}: steady throughput, no dips."),
                _ => format!(
                    "{name}: throughput collapsed for {dips} second(s) (link flapping or renegotiating)."
                ),
            },
        ));
    }

    // --- UDP --------------------------------------------------------------------------------
    for (i, (code, name)) in DIRS.iter().enumerate() {
        let Some(u) = udp_of(m, code) else { continue };
        let loss = u.loss_pct();
        let others_bad = link_bad || latency_loss || stability_bad || retrans_sev[i] != Pass;
        let lc = format!("udp.loss.{code}");
        let (cat, sev, msg) = if loss <= 0.01 {
            (
                Cable,
                Pass,
                format!("{name}: UDP loss {loss:.3}% at {}.", gbit(u.offered_mbps)),
            )
        } else if loss <= 0.1 {
            // Well under 0.1% with a clean line is host receive-buffer noise: a note, never a downgrade.
            (
                Cable,
                Pass,
                format!(
                    "{name}: UDP loss {loss:.3}% at {}, within normal noise.",
                    gbit(u.offered_mbps)
                ),
            )
        } else if others_bad {
            (
                Cable,
                Fail,
                format!(
                    "{name}: UDP loss {loss:.2}% at {}, the line is dropping packets.",
                    gbit(u.offered_mbps)
                ),
            )
        } else {
            let buf = u
                .rcvbuf_bytes
                .map(|b| format!(" (got {:.0} MiB SO_RCVBUF)", b as f64 / 1048576.0))
                .unwrap_or_default();
            (
                Host,
                Pass,
                format!("{name}: UDP loss {loss:.2}% with TCP, latency and the link all clean; likely a receive-buffer or CPU limit{buf}, since a cable fault would drop TCP frames too."),
            )
        };
        f.push(finding(cat, sev, &lc, msg));
        let jc = format!("udp.jitter.{code}");
        let j = u.jitter_ms;
        let sev = if j > 5.0 { Warn } else { Pass };
        f.push(finding(
            Cable,
            sev,
            &jc,
            if sev == Pass {
                format!("{name}: UDP jitter {j:.3} ms.")
            } else {
                format!("{name}: UDP jitter {j:.2} ms is high for a LAN.")
            },
        ));
    }

    // --- throughput (host) ------------------------------------------------------------------
    let pass_floor = target.throughput_pass();
    let line_clean = !f.iter().any(|x| x.category.is_line() && x.severity != Pass);
    for (i, (code, name)) in DIRS.iter().enumerate() {
        let Some(r) = tcp_of(m, code) else { continue };
        let tc = format!("throughput.{code}");
        if r.mbps >= pass_floor {
            f.push(finding(
                Host,
                Pass,
                &tc,
                format!("{name}: {} (needs {}).", gbit(r.mbps), gbit(pass_floor)),
            ));
            continue;
        }
        let retrans_ok = r.retransmit_pct().is_some() && retrans_sev[i] == Pass;
        let mut hints = String::new();
        if let Some(s) = r.server_cpu_pct.filter(|s| *s > 85.0) {
            hints += &format!(" The server's CPU was {s:.0}% busy.");
        }
        if let Some(c) = r.client_cpu_pct {
            if r.streams > 0 && c / r.streams as f64 >= 85.0 {
                hints += &format!(" This device was near its CPU limit ({c:.0}% of one core).");
            }
        }
        let usb = m
            .link
            .as_ref()
            .and_then(|l| l.usb_limit_mbps)
            .filter(|u| (*u as f64) < target.mbps() && r.mbps <= *u as f64 && retrans_sev[i] == Pass);
        let (cat, sev, msg) = if let Some(u) = usb {
            (
                Host,
                Fail,
                format!(
                    "{name}: {} is the ceiling of this USB connection (about {}), so this device is the limit, not the cable. Use a USB 3 port and adapter.{hints}",
                    gbit(r.mbps),
                    gbit(u as f64)
                ),
            )
        } else if link_bad {
            let l = m.link.as_ref();
            let neg = l
                .and_then(|l| l.speed_mbps)
                .map(|s| gbit(s as f64))
                .unwrap_or_else(|| "a lower speed".into());
            (
                Host,
                Fail,
                format!(
                    "{name}: {} is below target because the link negotiated {neg}.",
                    gbit(r.mbps)
                ),
            )
        } else if line_clean || retrans_ok {
            (
                Host,
                Fail,
                format!("Line is clean; {name} throughput {} is limited by the host/server (CPU, buffers, offload), not the cable.{hints}", gbit(r.mbps)),
            )
        } else {
            (
                Cable,
                Warn,
                format!(
                    "{name}: {} is below the {} needed, alongside line errors.{hints}",
                    gbit(r.mbps),
                    gbit(pass_floor)
                ),
            )
        };
        f.push(finding(cat, sev, &tc, msg));
    }

    for (i, n) in m.notes.iter().enumerate() {
        f.push(finding(Info, Warn, &format!("note.{}", i + 1), n.clone()));
    }
    f.sort_by_key(|a| std::cmp::Reverse(a.severity));
    let overall = if f.iter().any(|x| x.category.is_line() && x.severity == Fail) {
        Overall::Fail
    } else if f.iter().any(|x| x.category == Host && x.severity == Fail) {
        Overall::HostLimited
    } else if f.iter().any(|x| x.severity == Warn) {
        Overall::Warn
    } else {
        Overall::Pass
    };
    let title = match overall {
        Overall::Pass => format!("Qualified for {}", target.label()),
        Overall::HostLimited => "Line clean — host-limited".to_string(),
        Overall::Warn => "Marginal".to_string(),
        Overall::Fail => format!("Not qualified for {}", target.label()),
    };
    Verdict {
        overall,
        title,
        findings: f,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tcp(mbps: f64) -> TcpResult {
        TcpResult {
            mbps,
            bytes: (mbps * 1e6 / 8.0 * 10.0) as u64,
            streams: 4,
            retransmits: Some(0),
            intervals: vec![mbps; 10],
            client_cpu_pct: Some(100.0),
            server_cpu_pct: Some(20.0),
        }
    }

    fn udp(loss_pct: f64, jitter: f64) -> UdpResult {
        let total = 1_000_000u64;
        let lost = (total as f64 * loss_pct / 100.0).round() as u64;
        UdpResult {
            offered_mbps: 500.0,
            mbps: 500.0,
            packets: total - lost,
            lost,
            out_of_order: 0,
            jitter_ms: jitter,
            rcvbuf_bytes: Some(8 << 20),
        }
    }

    fn good() -> Measurements {
        Measurements {
            target: Target::G10,
            link: Some(LinkInfo {
                interface: "eth0".into(),
                speed_mbps: Some(10000),
                full_duplex: Some(true),
                wifi: false,
                usb_limit_mbps: None,
            }),
            latency: Some(LatencyResult::from_samples(&vec![Some(0.3); 100])),
            down: Some(tcp(9000.0)),
            up: Some(tcp(9100.0)),
            udp_down: Some(udp(0.0, 0.01)),
            udp_up: Some(udp(0.0, 0.01)),
            notes: vec![],
        }
    }

    fn get<'a>(v: &'a Verdict, code: &str) -> &'a Finding {
        v.findings
            .iter()
            .find(|f| f.code == code)
            .unwrap_or_else(|| panic!("no finding {code}: {:?}", v.findings))
    }

    #[test]
    fn thresholds_per_target() {
        assert!((Target::G10.throughput_pass() - 8460.0).abs() < 1e-6);
        assert!((Target::G5.throughput_pass() - 4230.0).abs() < 1e-6);
        assert!((Target::G2_5.throughput_pass() - 2115.0).abs() < 1e-6);
        assert!((Target::G1.throughput_pass() - 846.0).abs() < 1e-6);
        assert_eq!(Target::G10.udp_offered_bps(), 500_000_000);
        assert_eq!(Target::G1.udp_offered_bps(), 400_000_000);
        assert_eq!(Target::G2_5.udp_offered_bps(), 500_000_000);
        assert_eq!(Target::G5.udp_offered_bps(), 500_000_000);
        assert_eq!(Target::parse("2.5G"), Some(Target::G2_5));
        assert_eq!(Target::parse("10"), Some(Target::G10));
        assert_eq!(Target::parse("40g"), None);
    }

    #[test]
    fn clean_run_qualifies() {
        let v = evaluate(&good());
        assert_eq!(v.overall, Overall::Pass);
        assert_eq!(v.title, "Qualified for 10G");
        assert!(v.findings.iter().all(|f| f.severity == Severity::Pass));
    }

    #[test]
    fn link_speed_rules() {
        let mut m = good();
        m.link.as_mut().unwrap().speed_mbps = Some(1000);
        let v = evaluate(&m);
        assert_eq!(get(&v, "link.speed").severity, Severity::Fail);
        assert_eq!(get(&v, "link.speed").category, Category::Link);
        assert_eq!(v.overall, Overall::Fail);
        assert_eq!(v.title, "Not qualified for 10G");
        m.link.as_mut().unwrap().speed_mbps = Some(10000);
        assert_eq!(evaluate(&m).overall, Overall::Pass);
        m.link.as_mut().unwrap().speed_mbps = None;
        let v = evaluate(&m);
        assert_eq!(get(&v, "link.speed").category, Category::Info);
        assert_eq!(v.overall, Overall::Pass);
        m.link = None;
        assert_eq!(get(&evaluate(&m), "link.speed").category, Category::Info);
    }

    #[test]
    fn duplex_rules() {
        let mut m = good();
        m.link.as_mut().unwrap().full_duplex = Some(false);
        let v = evaluate(&m);
        assert_eq!(get(&v, "link.duplex").severity, Severity::Fail);
        assert_eq!(v.overall, Overall::Fail);
        m.link.as_mut().unwrap().full_duplex = None;
        let v = evaluate(&m);
        assert_eq!(get(&v, "link.duplex").category, Category::Info);
        assert_eq!(v.overall, Overall::Pass);
    }

    fn retrans(pct: f64) -> TcpResult {
        let mut t = tcp(9000.0);
        let segs = t.bytes as f64 / 1448.0;
        t.retransmits = Some((segs * pct / 100.0).round() as u64);
        t
    }

    #[test]
    fn retransmit_boundaries() {
        let mut m = good();
        m.down = Some(retrans(0.1));
        assert_eq!(
            get(&evaluate(&m), "tcp.retransmits.down").severity,
            Severity::Pass
        );
        m.down = Some(retrans(0.2));
        let v = evaluate(&m);
        assert_eq!(get(&v, "tcp.retransmits.down").severity, Severity::Warn);
        assert_eq!(v.overall, Overall::Warn);
        assert_eq!(v.title, "Marginal");
        m.down = Some(retrans(1.0));
        assert_eq!(
            get(&evaluate(&m), "tcp.retransmits.down").severity,
            Severity::Warn
        );
        m.down = Some(retrans(1.5));
        let v = evaluate(&m);
        assert_eq!(get(&v, "tcp.retransmits.down").severity, Severity::Fail);
        assert_eq!(v.overall, Overall::Fail);
        // Upload direction is independent.
        let mut m = good();
        m.up = Some(retrans(5.0));
        let v = evaluate(&m);
        assert_eq!(get(&v, "tcp.retransmits.up").severity, Severity::Fail);
        assert_eq!(get(&v, "tcp.retransmits.down").severity, Severity::Pass);
    }

    #[test]
    fn unknown_retransmits_are_info_not_zero() {
        let mut m = good();
        m.up.as_mut().unwrap().retransmits = None;
        let v = evaluate(&m);
        let f = get(&v, "tcp.retransmits.up");
        assert_eq!(f.category, Category::Info);
        assert!(f.message.contains("weren't reported"));
        assert_eq!(v.overall, Overall::Pass);
        assert_eq!(m.up.as_ref().unwrap().retransmit_pct(), None);
    }

    #[test]
    fn udp_loss_boundaries() {
        let mut m = good();
        m.udp_up = Some(udp(0.01, 0.0));
        assert_eq!(get(&evaluate(&m), "udp.loss.up").severity, Severity::Pass);
        m.udp_up = Some(udp(0.05, 0.0));
        let v = evaluate(&m);
        assert_eq!(get(&v, "udp.loss.up").severity, Severity::Pass);
        assert_eq!(v.overall, Overall::Pass);
        m.udp_up = Some(udp(0.1, 0.0));
        assert_eq!(get(&evaluate(&m), "udp.loss.up").severity, Severity::Pass);
        m.udp_up = Some(udp(0.5, 0.0));
        assert_eq!(get(&evaluate(&m), "udp.loss.up").severity, Severity::Pass); // clean line: a host note
        m.up = Some(retrans(0.5));
        let v = evaluate(&m);
        assert_eq!(get(&v, "udp.loss.up").severity, Severity::Fail);
        assert_eq!(v.overall, Overall::Fail);
    }

    /// The owner's 10G run against a Firewalla: 9.39/9.42 Gbit/s, no retransmits, UDP up 0.049% loss,
    /// jitter 0.009 ms. A perfect line must read Qualified.
    #[test]
    fn owners_clean_ten_gig_run_with_tiny_udp_loss_is_qualified() {
        let mut m = good();
        m.udp_up = Some(udp(0.049, 0.009));
        let v = evaluate(&m);
        assert_eq!(get(&v, "udp.loss.up").severity, Severity::Pass);
        assert_eq!(v.overall, Overall::Pass);
        assert!(!v.findings.iter().any(|f| f.severity == Severity::Warn));
    }

    #[test]
    fn jitter_and_latency_noise_are_not_marginal() {
        let mut m = good();
        m.udp_down = Some(udp(0.0, 3.0));
        assert_eq!(evaluate(&m).overall, Overall::Pass);
        m.udp_down = Some(udp(0.0, 6.0));
        assert_eq!(evaluate(&m).overall, Overall::Warn);
    }

    #[test]
    fn wifi_and_notes_warn() {
        let mut m = good();
        m.link.as_mut().unwrap().wifi = true;
        let v = evaluate(&m);
        let f = get(&v, "link.medium");
        assert_eq!((f.category, f.severity), (Category::Info, Severity::Warn));
        assert_eq!(v.overall, Overall::Warn);
        let mut m = good();
        m.notes = vec!["UDP is blocked.".into()];
        let v = evaluate(&m);
        assert_eq!(get(&v, "note.1").severity, Severity::Warn);
        assert_eq!(v.overall, Overall::Warn);
    }

    #[test]
    fn heavy_udp_loss_with_clean_line_is_the_host() {
        let mut m = good();
        m.udp_down = Some(udp(3.0, 0.0));
        let v = evaluate(&m);
        let f = get(&v, "udp.loss.down");
        assert_eq!(f.category, Category::Host);
        assert_eq!(
            f.severity,
            Severity::Pass,
            "a host-side UDP limit is a note, not a downgrade"
        );
        assert!(f.message.contains("8 MiB SO_RCVBUF"));
        assert_eq!(v.overall, Overall::Pass);
        // Any loss over 0.1% with a clean line is the host, whatever the size.
        m.udp_down = Some(udp(0.5, 0.0));
        assert_eq!(get(&evaluate(&m), "udp.loss.down").category, Category::Host);
        m.udp_down = Some(udp(40.0, 0.0));
        assert_eq!(get(&evaluate(&m), "udp.loss.down").category, Category::Host);
    }

    #[test]
    fn heavy_udp_loss_with_other_evidence_is_the_cable() {
        // Retransmits in the same direction.
        let mut m = good();
        m.udp_down = Some(udp(3.0, 0.0));
        m.down = Some(retrans(0.5));
        let v = evaluate(&m);
        assert_eq!(get(&v, "udp.loss.down").category, Category::Cable);
        assert_eq!(get(&v, "udp.loss.down").severity, Severity::Fail);
        // Retransmits only in the other direction don't count.
        let mut m = good();
        m.udp_down = Some(udp(3.0, 0.0));
        m.up = Some(retrans(0.5));
        assert_eq!(get(&evaluate(&m), "udp.loss.down").category, Category::Host);
        // Latency loss.
        let mut m = good();
        m.udp_up = Some(udp(3.0, 0.0));
        m.latency = Some(LatencyResult::from_samples(
            &(0..100).map(|i| (i > 2).then_some(0.3)).collect::<Vec<_>>(),
        ));
        assert_eq!(get(&evaluate(&m), "udp.loss.up").category, Category::Cable);
        // Stability dip.
        let mut m = good();
        m.udp_up = Some(udp(3.0, 0.0));
        m.down.as_mut().unwrap().intervals[5] = 100.0;
        assert_eq!(get(&evaluate(&m), "udp.loss.up").category, Category::Cable);
        // Link problem.
        let mut m = good();
        m.udp_up = Some(udp(3.0, 0.0));
        m.link.as_mut().unwrap().speed_mbps = Some(2500);
        assert_eq!(get(&evaluate(&m), "udp.loss.up").category, Category::Cable);
    }

    #[test]
    fn udp_jitter_boundaries() {
        let mut m = good();
        m.udp_up = Some(udp(0.0, 1.0));
        assert_eq!(get(&evaluate(&m), "udp.jitter.up").severity, Severity::Pass);
        m.udp_up = Some(udp(0.0, 1.5));
        assert_eq!(get(&evaluate(&m), "udp.jitter.up").severity, Severity::Pass);
        m.udp_up = Some(udp(0.0, 5.0));
        assert_eq!(get(&evaluate(&m), "udp.jitter.up").severity, Severity::Pass);
        m.udp_up = Some(udp(0.0, 5.1));
        let v = evaluate(&m);
        assert_eq!(get(&v, "udp.jitter.up").severity, Severity::Warn);
        assert_eq!(v.overall, Overall::Warn);
    }

    fn lat(lost: usize, p99_spike: Option<f64>) -> LatencyResult {
        let mut s: Vec<Option<f64>> = vec![Some(0.3); 100];
        for x in s.iter_mut().take(lost) {
            *x = None;
        }
        if let Some(p) = p99_spike {
            for x in s.iter_mut().skip(90) {
                *x = Some(p);
            }
        }
        LatencyResult::from_samples(&s)
    }

    #[test]
    fn latency_rules() {
        let mut m = good();
        m.latency = Some(lat(1, None));
        let v = evaluate(&m);
        assert_eq!(get(&v, "latency.loss").severity, Severity::Pass);
        assert_eq!(v.overall, Overall::Pass);
        m.latency = Some(lat(2, None));
        let v = evaluate(&m);
        assert_eq!(get(&v, "latency.loss").severity, Severity::Warn);
        assert_eq!(v.overall, Overall::Warn);
        m.latency = Some(lat(3, None));
        let v = evaluate(&m);
        assert_eq!(get(&v, "latency.loss").severity, Severity::Fail);
        assert_eq!(v.overall, Overall::Fail);
        m.latency = Some(lat(0, Some(20.0)));
        assert_eq!(get(&evaluate(&m), "latency.p99").severity, Severity::Pass);
        m.latency = Some(lat(0, Some(21.0)));
        let v = evaluate(&m);
        assert_eq!(get(&v, "latency.p99").severity, Severity::Warn);
        assert_eq!(v.overall, Overall::Warn);
    }

    #[test]
    fn latency_summary() {
        let s: Vec<Option<f64>> = (1..=100).map(|i| Some(i as f64)).collect();
        let l = LatencyResult::from_samples(&s);
        assert_eq!(l.sent, 100);
        assert_eq!(l.lost, 0);
        assert_eq!(l.min_ms, Some(1.0));
        assert_eq!(l.max_ms, Some(100.0));
        assert_eq!(l.avg_ms, Some(50.5));
        assert_eq!(l.p99_ms, Some(99.0));
        assert_eq!(l.jitter_ms, Some(1.0));
        let empty = LatencyResult::from_samples(&[None, None]);
        assert_eq!(empty.loss_pct(), 100.0);
        assert!(empty.min_ms.is_none() && empty.jitter_ms.is_none());
        assert_eq!(LatencyResult::default().loss_pct(), 0.0);
    }

    fn with_dips(dips: &[(usize, f64)]) -> TcpResult {
        let mut t = tcp(9000.0);
        for (i, v) in dips {
            t.intervals[*i] = *v;
        }
        t
    }

    #[test]
    fn stability_rules() {
        let mut m = good();
        // Ramp seconds are ignored.
        m.down = Some(with_dips(&[(0, 100.0), (1, 100.0)]));
        assert_eq!(get(&evaluate(&m), "stability.down").severity, Severity::Pass);
        // Exactly 50% is not a dip.
        m.down = Some(with_dips(&[(4, 4500.0)]));
        assert_eq!(get(&evaluate(&m), "stability.down").severity, Severity::Pass);
        // One slow second is host noise; two are a warning.
        m.down = Some(with_dips(&[(4, 4400.0)]));
        assert_eq!(get(&evaluate(&m), "stability.down").severity, Severity::Pass);
        m.down = Some(with_dips(&[(4, 4400.0), (5, 4400.0)]));
        let v = evaluate(&m);
        assert_eq!(get(&v, "stability.down").severity, Severity::Warn);
        assert_eq!(v.overall, Overall::Warn);
        m.down = Some(with_dips(&[(3, 4000.0), (4, 4000.0)]));
        assert_eq!(get(&evaluate(&m), "stability.down").severity, Severity::Warn);
        m.down = Some(with_dips(&[(3, 4000.0), (4, 4000.0), (5, 4000.0)]));
        let v = evaluate(&m);
        assert_eq!(get(&v, "stability.down").severity, Severity::Fail);
        assert_eq!(v.overall, Overall::Fail);
        // One second under 10% fails on its own; exactly 10% does not.
        m.down = Some(with_dips(&[(6, 899.0)]));
        assert_eq!(get(&evaluate(&m), "stability.down").severity, Severity::Fail);
        m.down = Some(with_dips(&[(6, 900.0), (7, 900.0)]));
        assert_eq!(get(&evaluate(&m), "stability.down").severity, Severity::Warn);
        // Upload is checked too, and short or idle runs are skipped.
        let mut m = good();
        m.up = Some(with_dips(&[(5, 0.0)]));
        assert_eq!(get(&evaluate(&m), "stability.up").severity, Severity::Fail);
        let mut m = good();
        m.down.as_mut().unwrap().intervals = vec![9000.0, 9000.0];
        assert!(!evaluate(&m).findings.iter().any(|f| f.code == "stability.down"));
        m.down.as_mut().unwrap().intervals = vec![0.0; 10];
        assert!(!evaluate(&m).findings.iter().any(|f| f.code == "stability.down"));
    }

    #[test]
    fn throughput_boundary_and_host_limited() {
        let mut m = good();
        m.down = Some(tcp(8460.0));
        assert_eq!(get(&evaluate(&m), "throughput.down").severity, Severity::Pass);
        m.down = Some(tcp(5200.0));
        m.up = Some(tcp(5200.0));
        let v = evaluate(&m);
        let f = get(&v, "throughput.down");
        assert_eq!((f.category, f.severity), (Category::Host, Severity::Fail));
        assert!(f
            .message
            .starts_with("Line is clean; download throughput 5.2 Gbit/s"));
        assert_eq!(v.overall, Overall::HostLimited);
        assert_eq!(v.title, "Line clean — host-limited");
    }

    #[test]
    fn usb2_adapter_is_host_limited_not_cable_blame() {
        let mut m = good();
        m.target = Target::G1;
        m.link.as_mut().unwrap().speed_mbps = Some(1000);
        m.link.as_mut().unwrap().usb_limit_mbps = Some(480);
        m.down = Some(tcp(330.0));
        m.up = Some(tcp(310.0));
        let v = evaluate(&m);
        let f = get(&v, "throughput.down");
        assert_eq!((f.category, f.severity), (Category::Host, Severity::Fail));
        assert!(f.message.contains("USB connection"), "{}", f.message);
        assert_eq!(get(&v, "link.usb").category, Category::Info);
        assert_eq!(v.overall, Overall::HostLimited);
        assert_eq!(v.title, "Line clean — host-limited");
        // Retransmits in that direction keep the cable in the frame.
        let mut m2 = m.clone();
        let mut bad = retrans(0.5);
        bad.mbps = 330.0;
        m2.down = Some(bad);
        let v2 = evaluate(&m2);
        assert!(!get(&v2, "throughput.down").message.contains("USB connection"));
        // A USB limit at or above the target changes nothing.
        let mut m3 = good();
        m3.target = Target::G1;
        m3.link.as_mut().unwrap().speed_mbps = Some(1000);
        m3.link.as_mut().unwrap().usb_limit_mbps = Some(5000);
        m3.down = Some(tcp(300.0));
        assert!(!get(&evaluate(&m3), "throughput.down").message.contains("USB"));
    }

    #[test]
    fn low_throughput_on_downshifted_link_is_a_cable_fail() {
        let mut m = good();
        m.link.as_mut().unwrap().speed_mbps = Some(1000);
        m.down = Some(tcp(940.0));
        m.up = Some(tcp(940.0));
        let v = evaluate(&m);
        assert!(get(&v, "throughput.down")
            .message
            .contains("link negotiated 1.0 Gbit/s"));
        assert_eq!(v.overall, Overall::Fail);
        m.link.as_mut().unwrap().speed_mbps = None;
        m.link.as_mut().unwrap().speed_mbps = Some(1000);
        m.target = Target::G1;
        assert_eq!(evaluate(&m).overall, Overall::Pass);
    }

    #[test]
    fn low_throughput_with_retransmits_stays_with_the_line() {
        let mut m = good();
        let mut slow = retrans(0.5);
        slow.mbps = 3000.0;
        m.down = Some(slow);
        let v = evaluate(&m);
        let f = get(&v, "throughput.down");
        assert_eq!((f.category, f.severity), (Category::Cable, Severity::Warn));
        assert!(f.message.contains("line errors"));
        assert_eq!(v.overall, Overall::Warn);
        // Same low rate with another direction fine and zero retransmits: host.
        let mut m = good();
        let mut slow = tcp(3000.0);
        slow.retransmits = Some(0);
        m.down = Some(slow);
        assert_eq!(evaluate(&m).overall, Overall::HostLimited);
    }

    #[test]
    fn cpu_hints_attach_to_slow_throughput() {
        let mut m = good();
        let mut slow = tcp(3000.0);
        slow.server_cpu_pct = Some(95.0);
        slow.client_cpu_pct = Some(400.0);
        m.up = Some(slow);
        let v = evaluate(&m);
        let msg = &get(&v, "throughput.up").message;
        assert!(msg.contains("server's CPU was 95%"), "{msg}");
        assert!(msg.contains("near its CPU limit"), "{msg}");
        let mut m = good();
        let mut slow = tcp(3000.0);
        slow.server_cpu_pct = Some(85.0);
        slow.client_cpu_pct = Some(339.0);
        m.up = Some(slow);
        let msg = get(&evaluate(&m), "throughput.up").message.clone();
        assert!(
            !msg.contains("server's CPU") && !msg.contains("near its CPU"),
            "{msg}"
        );
    }

    #[test]
    fn line_failure_beats_host_limited() {
        let mut m = good();
        m.down = Some(tcp(3000.0));
        m.up = Some(retrans(5.0));
        assert_eq!(evaluate(&m).overall, Overall::Fail);
    }

    #[test]
    fn findings_sort_worst_first_and_serialize() {
        let mut m = good();
        m.up = Some(retrans(5.0));
        m.latency = Some(lat(1, None));
        let v = evaluate(&m);
        let sev: Vec<Severity> = v.findings.iter().map(|f| f.severity).collect();
        assert!(sev.windows(2).all(|w| w[0] >= w[1]));
        assert_eq!(sev[0], Severity::Fail);
        let j = serde_json::to_value(&v).unwrap();
        assert_eq!(j["overall"], "fail");
        assert_eq!(j["findings"][0]["category"], "cable");
        assert_eq!(serde_json::to_value(Target::G2_5).unwrap(), "2.5g");
    }

    #[test]
    fn empty_measurements_are_a_pass_with_info() {
        let v = evaluate(&Measurements::default());
        assert_eq!(v.overall, Overall::Pass);
        assert_eq!(get(&v, "link.speed").category, Category::Info);
    }

    #[test]
    fn udp_loss_pct_math() {
        assert_eq!(UdpResult::default().loss_pct(), 0.0);
        let u = UdpResult {
            packets: 990,
            lost: 10,
            ..Default::default()
        };
        assert!((u.loss_pct() - 1.0).abs() < 1e-9);
    }

    #[test]
    fn gbit_formatting() {
        assert_eq!(gbit(940.0), "940 Mbit/s");
        assert_eq!(gbit(9400.0), "9.4 Gbit/s");
    }
}
