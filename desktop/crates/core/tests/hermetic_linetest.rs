//! Hermetic line-test checks: the real runner and verdict against a real, stock `iperf3 -s`,
//! with no attached hardware. Nothing here needs a cable, a NAS or a router.
//!
//! * `loopback_*`: a server on 127.0.0.1. A clean virtual link must read as clean, and a link
//!   with no negotiated media (loopback) must be "unknown", never Wi-Fi and never a failure.
//! * `scripted_link`: driven by `desktop/tools/hermetic-linetest.sh`, which builds a network
//!   namespace pair with `tc netem` (rate limit, loss, delay, jitter) and sets
//!   `BLIP_HERMETIC_SERVER` / `BLIP_HERMETIC_EXPECT` to say what that link must read as.
//!
//! `BLIP_HERMETIC=1` (set in CI and by the script) turns a missing `iperf3` into a failure
//! instead of a quiet pass on a machine that doesn't have it.

use std::net::TcpListener;
use std::process::{Child, Command, Stdio};
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::Duration;

use blip_core::linetest::{self, Config, Length, Overall, Report, Severity, Target};
use blip_core::model::{Interface, InterfaceKind};

fn have_iperf3() -> bool {
    let ok = Command::new("iperf3")
        .arg("--version")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if !ok && std::env::var("BLIP_HERMETIC").is_ok() {
        panic!("BLIP_HERMETIC is set but iperf3 isn't installed");
    }
    if !ok {
        eprintln!("iperf3 not installed: skipping (set BLIP_HERMETIC=1 to require it)");
    }
    ok
}

struct Server(Child);
impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

/// A stock iperf3 server on a free loopback port.
fn loopback_server() -> (Server, u16) {
    let port = TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let child = Command::new("iperf3")
        .args(["-s", "-B", "127.0.0.1", "-p", &port.to_string()])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .expect("start iperf3");
    let srv = Server(child); // killed and waited on whatever happens next
    for _ in 0..50 {
        if std::net::TcpStream::connect(("127.0.0.1", port)).is_ok() {
            // A bare connect makes iperf3 log an aborted test; give it a moment to reset.
            std::thread::sleep(Duration::from_millis(1500));
            return (srv, port);
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    panic!("iperf3 never listened on {port}");
}

fn loopback_iface() -> Interface {
    Interface {
        id: "lo".into(),
        name: "lo".into(),
        kind: InterfaceKind::Loopback,
        ipv4: vec!["127.0.0.1".into()],
        is_up: true,
        ..Default::default()
    }
}

fn run(host: &str, port: u16, target: Target, length: Length, ifaces: Vec<Interface>) -> Report {
    let mut cfg = Config::new(host, target, length, 4, ifaces);
    cfg.port = port;
    let cancel = Arc::new(AtomicBool::new(false));
    linetest::run(&cfg, &cancel, &mut |_| {}).expect("line test ran")
}

fn dump(r: &Report) -> String {
    let m = &r.measurements;
    let mut s = format!(
        "overall={:?} title={:?} down={:?} up={:?} link={:?}\n",
        r.verdict.overall,
        r.verdict.title,
        m.down.as_ref().map(|t| t.mbps),
        m.up.as_ref().map(|t| t.mbps),
        m.link
    );
    for f in &r.verdict.findings {
        s += &format!("  [{:?}] {}: {}\n", f.severity, f.code, f.message);
    }
    s
}

fn findings<'a>(r: &'a Report, code: &str) -> Vec<&'a linetest::Finding> {
    r.verdict
        .findings
        .iter()
        .filter(|f| f.code.starts_with(code))
        .collect()
}

/// The clean-line case on a virtual link with no cable. Loopback on a quiet machine moves far
/// more than 10 Gbit/s with zero retransmits, so a 10G target must read Qualified. If this
/// machine can't reach the floor, the line is still clean and the verdict must say host-limited
/// (never a failing cable); the test prints which case it saw.
#[test]
fn loopback_clean_line_is_qualified() {
    if !have_iperf3() {
        return;
    }
    let (_srv, port) = loopback_server();
    let r = run(
        "127.0.0.1",
        port,
        Target::G10,
        Length::Quick,
        vec![loopback_iface()],
    );
    let text = dump(&r);
    println!("{text}");
    let m = &r.measurements;
    let (down, up) = (m.down.as_ref().unwrap().mbps, m.up.as_ref().unwrap().mbps);

    // Link unknown: not Wi-Fi, no link finding worse than info.
    let link = m.link.as_ref().expect("loopback resolves to a link");
    assert!(!link.wifi, "{text}");
    assert_eq!(link.speed_mbps, None, "{text}");
    assert_eq!(link.full_duplex, None, "{text}");
    assert!(findings(&r, "link.medium").is_empty(), "{text}");
    for f in findings(&r, "link.") {
        assert_eq!(f.severity, Severity::Pass, "{text}");
    }

    // Nothing meaningful is lost on a clean virtual link: loopback can retransmit a segment in
    // millions, which the verdict (rightly) calls clean, so assert the verdicts, not zero.
    for code in [
        "tcp.retransmits.",
        "udp.loss.",
        "udp.jitter.",
        "stability.",
        "latency.",
    ] {
        let fs = findings(&r, code);
        assert!(!fs.is_empty(), "no {code} finding\n{text}");
        for f in fs {
            assert_eq!(f.severity, Severity::Pass, "{text}");
        }
    }
    assert!(m.udp_down.is_some() && m.udp_up.is_some(), "{text}");

    if down >= 8460.0 && up >= 8460.0 {
        println!("CASE: loopback reached the 10G floor ({down:.0}/{up:.0} Mbit/s)");
        assert_eq!(r.verdict.overall, Overall::Pass, "{text}");
        assert_eq!(r.verdict.title, "Qualified for 10G", "{text}");
    } else {
        println!("CASE: loopback reached only {down:.0}/{up:.0} Mbit/s here; asserting host-limited");
        assert_eq!(r.verdict.overall, Overall::HostLimited, "{text}");
    }
}

/// A target the virtual link honestly reaches on any machine: 1G on loopback must qualify.
#[test]
fn loopback_clean_line_is_qualified_at_one_gig() {
    if !have_iperf3() {
        return;
    }
    let (_srv, port) = loopback_server();
    let r = run(
        "127.0.0.1",
        port,
        Target::G1,
        Length::Quick,
        vec![loopback_iface()],
    );
    let text = dump(&r);
    println!("{text}");
    assert_eq!(r.verdict.overall, Overall::Pass, "{text}");
    assert_eq!(r.verdict.title, "Qualified for 1G", "{text}");
}

/// Driven by `desktop/tools/hermetic-linetest.sh` against a netns link shaped with netem.
/// `BLIP_HERMETIC_EXPECT` is the overall verdict (pass|hostLimited|warn|fail);
/// `BLIP_HERMETIC_CODES` lists finding codes that must be present at Warn or Fail;
/// `BLIP_HERMETIC_CLEAN` lists code prefixes that must not be worse than Pass;
/// `BLIP_HERMETIC_TARGET` is 1g|2.5g|5g|10g (default 1g); `BLIP_HERMETIC_IFACE` is
/// `name:ipv4:speed_mbps` for the client side of the veth pair.
#[test]
fn scripted_link() {
    let Ok(server) = std::env::var("BLIP_HERMETIC_SERVER") else {
        eprintln!("BLIP_HERMETIC_SERVER not set: only the netns script runs this");
        return;
    };
    let (host, port) = server.rsplit_once(':').expect("host:port");
    let target =
        Target::parse(&std::env::var("BLIP_HERMETIC_TARGET").unwrap_or_else(|_| "1g".into())).unwrap();
    let ifaces = std::env::var("BLIP_HERMETIC_IFACE")
        .ok()
        .map(|v| {
            let p: Vec<&str> = v.split(':').collect();
            vec![Interface {
                id: p[0].into(),
                name: p[0].into(),
                kind: InterfaceKind::Ethernet,
                ipv4: vec![p[1].into()],
                link_speed_bps: p
                    .get(2)
                    .and_then(|s| s.parse::<u64>().ok())
                    .map(|m| m * 1_000_000),
                is_up: true,
                ..Default::default()
            }]
        })
        .unwrap_or_default();
    let r = run(host, port.parse().unwrap(), target, Length::Quick, ifaces);
    let text = dump(&r);
    println!("{text}");
    let expect = std::env::var("BLIP_HERMETIC_EXPECT").expect("BLIP_HERMETIC_EXPECT");
    let overall = match r.verdict.overall {
        Overall::Pass => "pass",
        Overall::HostLimited => "hostLimited",
        Overall::Warn => "warn",
        Overall::Fail => "fail",
    };
    assert_eq!(overall, expect, "{text}");
    for code in std::env::var("BLIP_HERMETIC_CODES")
        .unwrap_or_default()
        .split(',')
        .filter(|c| !c.is_empty())
    {
        assert!(
            r.verdict
                .findings
                .iter()
                .any(|f| f.code == code && f.severity != Severity::Pass),
            "expected a warning or failure for {code}\n{text}"
        );
    }
    for prefix in std::env::var("BLIP_HERMETIC_CLEAN")
        .unwrap_or_default()
        .split(',')
        .filter(|c| !c.is_empty())
    {
        for f in findings(&r, prefix) {
            assert_eq!(f.severity, Severity::Pass, "{} should be clean\n{text}", f.code);
        }
    }
}
