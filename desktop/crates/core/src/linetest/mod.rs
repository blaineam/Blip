//! Line Quality: qualifies an Ethernet run at 1, 2.5, 5 or 10 Gbit/s against an iperf3 server.
//! A pure iperf3 client (no bundled binary): link negotiation, latency, TCP down/up, UDP up/down,
//! then a verdict. The Swift app implements the same phases and rules (`LINE-QUALITY-SPEC.md`).

pub mod card;
pub mod iperf3;
pub mod link;
mod sys;
pub mod verdict;

use std::net::{SocketAddr, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};

use crate::model::Interface;
pub use iperf3::{Error, DEFAULT_PORT};
pub use verdict::{
    evaluate, Category, Finding, LatencyResult, LinkInfo, Measurements, Note, Overall, Severity, Target,
    TcpResult, UdpResult, Verdict,
};

pub const MAX_STREAMS: u32 = 16;
pub const DEFAULT_STREAMS: u32 = 4;
const UDP_STREAMS: u32 = 2;
const RETRIES: u32 = 12;
const RETRY_WAIT: Duration = Duration::from_millis(500);

/// How long a run takes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum Length {
    /// 10 s per TCP direction, 5 s per UDP direction.
    #[default]
    Quick,
    /// 300 s in total.
    Sustained,
    /// A total budget in seconds, split like `Sustained`.
    Custom(u32),
}

impl Length {
    pub fn parse(s: &str) -> Option<Length> {
        match s.trim().to_ascii_lowercase().as_str() {
            "quick" => Some(Length::Quick),
            "sustained" => Some(Length::Sustained),
            n => n.parse::<u32>().ok().filter(|n| *n >= 10).map(Length::Custom),
        }
    }

    pub fn label(self) -> String {
        match self {
            Length::Quick => "quick".into(),
            Length::Sustained => "sustained".into(),
            Length::Custom(n) => n.to_string(),
        }
    }

    pub fn total_secs(self) -> u32 {
        match self {
            Length::Quick => 40,
            Length::Sustained => 300,
            Length::Custom(n) => n,
        }
    }

    /// Per TCP direction: 10 s quick, else 0.4 x the total.
    pub fn tcp_secs(self) -> u32 {
        match self {
            Length::Quick => 10,
            _ => ((self.total_secs() as f64 * 0.4).round() as u32).max(1),
        }
    }

    /// Per UDP direction: 5 s quick, else 0.1 x the total clamped to 5-60 s.
    pub fn udp_secs(self) -> u32 {
        match self {
            Length::Quick => 5,
            _ => ((self.total_secs() as f64 * 0.1).round() as u32).clamp(5, 60),
        }
    }
}

#[derive(Clone)]
pub struct Config {
    pub host: String,
    pub port: u16,
    pub target: Target,
    pub length: Length,
    pub streams: u32,
    pub latency_probes: u32,
    /// The platform's interface list, to name the link that carried the test.
    pub interfaces: Vec<Interface>,
    /// A link the caller already knows (Android reads it from the OS); wins over `interfaces`.
    pub link_override: Option<LinkInfo>,
    /// ICMP echo for the latency phase (`blip_platform::ping`); without one it uses TCP connects.
    pub pinger: Option<Pinger>,
}

impl Config {
    pub fn new(
        host: &str,
        target: Target,
        length: Length,
        streams: u32,
        interfaces: Vec<Interface>,
    ) -> Config {
        Config {
            host: host.trim().into(),
            port: DEFAULT_PORT,
            target,
            length,
            streams: streams.clamp(1, MAX_STREAMS),
            latency_probes: 100,
            interfaces,
            link_override: None,
            pinger: None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum Phase {
    #[default]
    Idle,
    Link,
    Latency,
    Download,
    Upload,
    UdpUp,
    UdpDown,
    Done,
}

impl Phase {
    pub fn is_running(self) -> bool {
        !matches!(self, Phase::Idle | Phase::Done)
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Event {
    Phase(Phase),
    /// A per-second sample of the running phase.
    Sample {
        phase: Phase,
        second: u32,
        mbps: f64,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Report {
    pub host: String,
    pub port: u16,
    pub tcp_secs: u32,
    pub udp_secs: u32,
    pub streams: u32,
    pub measurements: Measurements,
    pub verdict: Verdict,
}

impl Report {
    /// The report with every finding's `message` in the active UI language, for a front end that
    /// shows `message` as it is (Android's). `tpl`/`args` stay, so nothing is lost.
    pub fn localized(&self) -> Report {
        let mut r = self.clone();
        for f in &mut r.verdict.findings {
            f.message = f.localized();
        }
        r.verdict.title = verdict::localized_title(r.verdict.overall, r.measurements.target);
        r
    }
}

/// One round trip to the host, in ms. The platform's ICMP echo (`blip_platform::ping`).
pub type Pinger = Arc<dyn Fn(&str) -> Option<f64> + Send + Sync>;

/// Probes latency 100 ms apart. ICMP when the caller provides a pinger that answers; otherwise
/// TCP connect time to the server port. The TCP fallback pokes iperf3's listener, which resets
/// connections queued behind a dropped probe, so it is followed by a settle pause.
fn probe_latency(cfg: &Config, addr: SocketAddr, cancel: &AtomicBool) -> Result<LatencyResult, Error> {
    let run = |use_icmp: bool| -> Result<Vec<Option<f64>>, Error> {
        let mut samples = Vec::new();
        for i in 0..cfg.latency_probes {
            if cancel.load(Ordering::Relaxed) {
                return Err(Error::Cancelled);
            }
            let t = Instant::now();
            let rtt = match (&cfg.pinger, use_icmp) {
                (Some(p), true) => p(&addr.ip().to_string()),
                _ => TcpStream::connect_timeout(&addr, Duration::from_secs(1))
                    .ok()
                    .map(|_| t.elapsed().as_secs_f64() * 1000.0),
            };
            samples.push(rtt);
            // Nothing answering after five tries: no point in a hundred.
            if samples.len() == 5 && samples.iter().all(Option::is_none) {
                break;
            }
            if i + 1 < cfg.latency_probes {
                std::thread::sleep(Duration::from_millis(100).saturating_sub(t.elapsed()));
            }
        }
        Ok(samples)
    };
    let mut samples = Vec::new();
    if cfg.pinger.is_some() {
        samples = run(true)?;
    }
    if samples.is_empty() || samples.iter().all(Option::is_none) {
        // No pinger, or ICMP is filtered: fall back to TCP connects.
        samples = run(false)?;
        std::thread::sleep(Duration::from_millis(1500));
    }
    Ok(LatencyResult::from_samples(&samples))
}

fn tcp_result(o: &iperf3::Outcome) -> TcpResult {
    TcpResult {
        mbps: o.mbps,
        bytes: o.bytes,
        streams: o.streams,
        retransmits: o.retransmits,
        intervals: o.intervals.clone(),
        client_cpu_pct: o.client_cpu_pct,
        server_cpu_pct: o.server_cpu_pct,
    }
}

fn udp_result(o: &iperf3::Outcome, offered_bps: u64) -> UdpResult {
    let u = o.udp.clone().unwrap_or_default();
    UdpResult {
        offered_mbps: offered_bps as f64 / 1e6,
        mbps: o.mbps,
        packets: u.packets_received,
        lost: u.lost,
        out_of_order: u.out_of_order,
        jitter_ms: u.jitter_ms,
        rcvbuf_bytes: u.rcvbuf_bytes,
    }
}

/// Runs every phase and returns the verdict. Blocking; `on_event` is called on this thread.
/// Server refusals (busy, access denied, unreachable) are errors, not verdicts; a UDP phase that
/// can't run (blocked) becomes a note that stops the run from passing.
pub fn run(cfg: &Config, cancel: &Arc<AtomicBool>, on_event: &mut dyn FnMut(Event)) -> Result<Report, Error> {
    let addr = iperf3::resolve(&cfg.host, cfg.port)?;
    let (tcp_secs, udp_secs) = (cfg.length.tcp_secs(), cfg.length.udp_secs());
    let mut m = Measurements {
        target: cfg.target,
        ..Default::default()
    };

    on_event(Event::Phase(Phase::Link));
    m.link = cfg
        .link_override
        .clone()
        .or_else(|| link::local_ip_for(addr.ip()).and_then(|ip| link::resolve(ip, &cfg.interfaces)));

    on_event(Event::Phase(Phase::Latency));
    let lat = probe_latency(cfg, addr, cancel)?;
    if lat.sent > 0 && lat.lost == lat.sent {
        return Err(Error::Unreachable(iperf3::msg(
            "Couldn't reach %1$@:%2$@. Is an iperf3 server running there?",
            &[cfg.host.clone(), cfg.port.to_string()],
        )));
    }
    m.latency = Some(lat);

    // A stock `iperf3 -s` refuses connections (and answers "access denied") for about a second
    // after each test. Once one test has worked, such a refusal means "not yet": retry for ~6 s.
    // Before the first success a refusal is a real "server not there".
    let succeeded = std::cell::Cell::new(false);
    let phase_run = |phase: Phase, p: iperf3::Params, on_event: &mut dyn FnMut(Event)| {
        on_event(Event::Phase(phase));
        let mut tries = 0;
        loop {
            let began = Instant::now();
            let r = iperf3::run(&p, cancel, &mut |s| {
                on_event(Event::Sample {
                    phase,
                    second: s.second,
                    mbps: s.mbps,
                })
            });
            match &r {
                // Refused, "busy", or hung up during the handshake of a server still tearing down.
                Err(Error::Unreachable(_) | Error::AccessDenied | Error::Protocol(_))
                    if succeeded.get()
                        && tries < RETRIES
                        && (!matches!(r, Err(Error::Protocol(_)))
                            || began.elapsed() < Duration::from_secs(3)) =>
                {
                    tries += 1;
                    std::thread::sleep(RETRY_WAIT);
                    if cancel.load(Ordering::Relaxed) {
                        return Err(Error::Cancelled);
                    }
                }
                _ => {
                    if r.is_ok() {
                        succeeded.set(true);
                    }
                    return r;
                }
            }
        }
    };

    let down = phase_run(
        Phase::Download,
        iperf3::Params::tcp(&cfg.host, cfg.port, true, tcp_secs, cfg.streams),
        on_event,
    )?;
    m.down = Some(tcp_result(&down));
    let up = phase_run(
        Phase::Upload,
        iperf3::Params::tcp(&cfg.host, cfg.port, false, tcp_secs, cfg.streams),
        on_event,
    )?;
    m.up = Some(tcp_result(&up));

    let offered = cfg.target.udp_offered_bps();
    for (phase, reverse, name) in [
        (Phase::UdpUp, false, "upload"),
        (Phase::UdpDown, true, "download"),
    ] {
        let p = iperf3::Params::udp(&cfg.host, cfg.port, reverse, udp_secs, UDP_STREAMS, offered);
        match phase_run(phase, p, on_event) {
            Ok(o) => {
                let r = udp_result(&o, offered);
                if reverse {
                    m.udp_down = Some(r)
                } else {
                    m.udp_up = Some(r)
                }
            }
            Err(Error::Cancelled) => return Err(Error::Cancelled),
            Err(e) => {
                let (tpl, args) = (
                    "The UDP %1$@ test couldn't run: %2$@",
                    vec![name.to_string(), e.localized_arg()],
                );
                let plain: Vec<&dyn std::fmt::Display> = vec![&name, &e];
                // `notes` keeps the English text; `note_tpls` lets a UI show it in its language.
                m.notes.push(crate::i18n::format_apple(tpl, &plain));
                m.note_tpls.resize(m.notes.len() - 1, Default::default());
                m.note_tpls.push(Note {
                    tpl: tpl.into(),
                    args,
                });
            }
        }
    }

    on_event(Event::Phase(Phase::Done));
    let verdict = evaluate(&m);
    Ok(Report {
        host: cfg.host.clone(),
        port: cfg.port,
        tcp_secs,
        udp_secs,
        streams: cfg.streams,
        measurements: m,
        verdict,
    })
}

#[derive(Debug, Clone, Default)]
pub struct LineState {
    pub phase: Phase,
    pub live_mbps: f64,
    /// Per-second samples of the phase now running (or the last one).
    pub curve: Vec<f64>,
    /// Finished phases' samples, in order (so a UI can draw download then upload).
    pub past: Vec<(Phase, Vec<f64>)>,
    #[doc(hidden)]
    pub last_sampled: Phase,
    pub report: Option<Report>,
    pub error: Option<String>,
}

type Notify = Arc<dyn Fn() + Send + Sync>;

/// Runs the test on a background thread for the UI.
#[derive(Clone)]
pub struct LineTester {
    state: Arc<Mutex<LineState>>,
    cancel: Arc<AtomicBool>,
    notify: Arc<Mutex<Option<Notify>>>,
}

impl Default for LineTester {
    fn default() -> Self {
        Self::new()
    }
}

impl LineTester {
    pub fn new() -> Self {
        Self {
            state: Arc::new(Mutex::new(LineState::default())),
            cancel: Arc::new(AtomicBool::new(false)),
            notify: Arc::new(Mutex::new(None)),
        }
    }

    pub fn set_notify(&self, f: Notify) {
        *self.notify.lock().unwrap() = Some(f);
    }

    fn changed(&self) {
        if let Some(f) = self.notify.lock().unwrap().clone() {
            f();
        }
    }

    /// Puts the UI in a given state without running anything (render tests, screenshots).
    pub fn preview(&self, state: LineState) {
        *self.state.lock().unwrap() = state;
    }

    pub fn state(&self) -> LineState {
        self.state.lock().unwrap().clone()
    }

    pub fn is_running(&self) -> bool {
        self.state.lock().unwrap().phase.is_running()
    }

    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }

    /// Starts a run unless one is already going.
    pub fn start(&self, cfg: Config) {
        {
            let mut s = self.state.lock().unwrap();
            if s.phase.is_running() {
                return;
            }
            *s = LineState {
                phase: Phase::Link,
                ..Default::default()
            };
        }
        self.cancel.store(false, Ordering::Relaxed);
        let me = self.clone();
        std::thread::spawn(move || {
            let res = run(&cfg, &me.cancel, &mut |e| {
                let mut s = me.state.lock().unwrap();
                match e {
                    Event::Phase(p) => {
                        s.phase = p;
                        if !s.curve.is_empty() {
                            let (done, curve) = (s.last_sampled, std::mem::take(&mut s.curve));
                            s.past.push((done, curve));
                        }
                        s.curve.clear();
                        s.live_mbps = 0.0;
                    }
                    Event::Sample { phase, mbps, .. } => {
                        s.last_sampled = phase;
                        s.live_mbps = mbps;
                        s.curve.push(mbps);
                    }
                }
                drop(s);
                me.changed();
            });
            let mut s = me.state.lock().unwrap();
            s.live_mbps = 0.0;
            match res {
                Ok(r) => {
                    s.phase = Phase::Done;
                    s.report = Some(r);
                }
                Err(Error::Cancelled) => s.phase = Phase::Idle,
                Err(e) => {
                    s.phase = Phase::Idle;
                    s.error = Some(e.localized());
                }
            }
            drop(s);
            me.changed();
        });
    }
}

#[cfg(test)]
mod tests {
    use super::iperf3::mock::MockCfg;
    use super::*;

    #[test]
    fn length_math() {
        assert_eq!((Length::Quick.tcp_secs(), Length::Quick.udp_secs()), (10, 5));
        assert_eq!(
            (Length::Sustained.tcp_secs(), Length::Sustained.udp_secs()),
            (120, 30)
        );
        assert_eq!(Length::Custom(20).udp_secs(), 5);
        assert_eq!(Length::Custom(20).tcp_secs(), 8);
        assert_eq!(Length::Custom(1000).udp_secs(), 60);
        assert_eq!(Length::parse("Quick"), Some(Length::Quick));
        assert_eq!(Length::parse("sustained"), Some(Length::Sustained));
        assert_eq!(Length::parse("60"), Some(Length::Custom(60)));
        assert_eq!(Length::parse("3"), None);
        assert_eq!(Length::parse("x"), None);
        assert_eq!(Length::Custom(60).label(), "60");
        assert_eq!(Length::Quick.label(), "quick");
    }

    #[test]
    fn config_clamps_streams() {
        let c = Config::new(" h ", Target::G5, Length::Quick, 99, vec![]);
        assert_eq!((c.host.as_str(), c.streams), ("h", 16));
        assert_eq!(Config::new("h", Target::G5, Length::Quick, 0, vec![]).streams, 1);
    }

    /// A mock that serves four sequential tests (down, up, UDP up, UDP down).
    fn serve_four(cfg: MockCfg) -> (u16, std::thread::JoinHandle<()>) {
        super::iperf3::mock::serve_many(cfg, 4)
    }

    #[test]
    fn full_run_against_the_mock_gives_a_verdict() {
        let (port, h) = serve_four(MockCfg {
            udp_report: Some((0.0001, 0, 5000)),
            retrans: 0,
            ..Default::default()
        });
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Custom(1), 2, vec![]);
        cfg.port = port;
        cfg.latency_probes = 5;
        // Shrink the phases: the mock doesn't care about durations.
        let mut events = Vec::new();
        let r = run(&cfg, &Arc::new(AtomicBool::new(false)), &mut |e| events.push(e)).unwrap();
        h.join().unwrap();
        let phases: Vec<Phase> = events
            .iter()
            .filter_map(|e| match e {
                Event::Phase(p) => Some(*p),
                _ => None,
            })
            .collect();
        assert_eq!(
            phases,
            [
                Phase::Link,
                Phase::Latency,
                Phase::Download,
                Phase::Upload,
                Phase::UdpUp,
                Phase::UdpDown,
                Phase::Done
            ]
        );
        assert!(r.measurements.down.is_some() && r.measurements.up.is_some());
        assert!(r.measurements.udp_up.is_some() && r.measurements.udp_down.is_some());
        assert_eq!(r.measurements.latency.as_ref().unwrap().lost, 0);
        assert_eq!((r.tcp_secs, r.udp_secs), (1, 5));
        // Loopback is far above 1G, line clean: not a failure.
        assert_ne!(r.verdict.overall, Overall::Fail, "{:?}", r.verdict);
        let j = serde_json::to_value(&r).unwrap();
        assert!(j["verdict"]["findings"].as_array().is_some());
    }

    #[test]
    fn server_busy_between_tests_is_retried_but_not_before_the_first() {
        let (port, h) = super::iperf3::mock::serve_many(
            MockCfg {
                busy_between: true,
                ..Default::default()
            },
            4,
        );
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Custom(1), 1, vec![]);
        cfg.port = port;
        cfg.latency_probes = 1;
        let r = run(&cfg, &Arc::new(AtomicBool::new(false)), &mut |_| {}).unwrap();
        h.join().unwrap();
        assert!(r.measurements.up.is_some() && r.measurements.udp_down.is_some());
        assert!(r.measurements.notes.is_empty(), "{:?}", r.measurements.notes);
    }

    #[test]
    fn unreachable_server_is_an_error_not_a_verdict() {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = l.local_addr().unwrap().port();
        drop(l);
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Quick, 1, vec![]);
        cfg.port = port;
        cfg.latency_probes = 2;
        let e = run(&cfg, &Arc::new(AtomicBool::new(false)), &mut |_| {}).unwrap_err();
        assert!(matches!(e, Error::Unreachable(_)));
    }

    #[test]
    fn busy_server_is_an_error() {
        let (port, h) = super::iperf3::mock::serve_many(
            MockCfg {
                first_byte: Some(0xFF),
                ..Default::default()
            },
            1,
        );
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Quick, 1, vec![]);
        cfg.port = port;
        cfg.latency_probes = 1;
        let e = run(&cfg, &Arc::new(AtomicBool::new(false)), &mut |_| {}).unwrap_err();
        assert_eq!(e, Error::AccessDenied);
        h.join().unwrap();
    }

    #[test]
    fn tester_runs_and_reports_errors() {
        let t = LineTester::new();
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = l.local_addr().unwrap().port();
        drop(l);
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Quick, 1, vec![]);
        cfg.port = port;
        cfg.latency_probes = 1;
        let pings = Arc::new(std::sync::atomic::AtomicU32::new(0));
        let p2 = pings.clone();
        t.set_notify(Arc::new(move || {
            p2.fetch_add(1, Ordering::Relaxed);
        }));
        t.start(cfg);
        let end = Instant::now() + Duration::from_secs(10);
        while t.is_running() && Instant::now() < end {
            std::thread::sleep(Duration::from_millis(20));
        }
        std::thread::sleep(Duration::from_millis(50));
        let s = t.state();
        assert!(s.error.unwrap().contains("Couldn't reach"));
        assert_eq!(s.phase, Phase::Idle);
        assert!(pings.load(Ordering::Relaxed) >= 2);
    }

    #[test]
    fn tester_cancel() {
        let t = LineTester::new();
        // A listener that accepts and never speaks keeps the run in the control handshake.
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = l.local_addr().unwrap().port();
        let _srv = std::thread::spawn(move || {
            let mut keep = Vec::new();
            while let Ok((s, _)) = l.accept() {
                keep.push(s);
            }
        });
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Quick, 1, vec![]);
        cfg.port = port;
        cfg.latency_probes = 100;
        t.start(cfg.clone());
        assert!(t.is_running());
        // A second start while running is ignored.
        t.start(cfg);
        std::thread::sleep(Duration::from_millis(300));
        t.cancel();
        let end = Instant::now() + Duration::from_secs(5);
        while t.is_running() && Instant::now() < end {
            std::thread::sleep(Duration::from_millis(20));
        }
        let s = t.state();
        assert_eq!(s.phase, Phase::Idle);
        assert!(s.error.is_none() && s.report.is_none());
    }

    #[test]
    fn icmp_pinger_is_used_and_tcp_is_the_fallback() {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = l.local_addr().unwrap();
        let mut cfg = Config::new("127.0.0.1", Target::G1, Length::Quick, 1, vec![]);
        cfg.port = addr.port();
        cfg.latency_probes = 3;
        cfg.pinger = Some(Arc::new(|_| Some(0.25)));
        let cancel = AtomicBool::new(false);
        let lat = probe_latency(&cfg, addr, &cancel).unwrap();
        assert_eq!((lat.sent, lat.lost, lat.avg_ms), (3, 0, Some(0.25)));
        // ICMP filtered: five unanswered echoes, then TCP connects take over.
        cfg.pinger = Some(Arc::new(|_| None));
        let lat = probe_latency(&cfg, addr, &cancel).unwrap();
        assert_eq!((lat.sent, lat.lost), (3, 0));
        assert!(lat.avg_ms.unwrap() < 1000.0);
    }

    #[test]
    fn phase_flags() {
        assert!(Phase::Download.is_running());
        assert!(!Phase::Idle.is_running() && !Phase::Done.is_running());
    }
}
