//! A client for the iperf3 wire protocol (v3.x, no authentication, no TLS), over `std::net` and
//! threads. One [`run`] is one iperf3 test: TCP or UDP, upload or download (`reverse`), with N
//! parallel streams. See `LINE-QUALITY-SPEC.md` for the protocol notes both Blip clients follow.

use std::fmt;
use std::io::{self, Read, Write};
use std::net::{SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{json, Value};

use super::sys;

pub const DEFAULT_PORT: u16 = 5201;

const TEST_START: i8 = 1;
const TEST_RUNNING: i8 = 2;
const TEST_END: i8 = 4;
const PARAM_EXCHANGE: i8 = 9;
const CREATE_STREAMS: i8 = 10;
const CLIENT_TERMINATE: i8 = 12;
const EXCHANGE_RESULTS: i8 = 13;
const DISPLAY_RESULTS: i8 = 14;
const IPERF_DONE: i8 = 16;
const ACCESS_DENIED: i8 = -1;
const SERVER_ERROR: i8 = -2;

const COOKIE_LEN: usize = 37;
const TCP_LEN: usize = 131_072;
pub const UDP_LEN: usize = 1448;
const UDP_HEADER: usize = 12;
const UDP_BUF: u32 = 8 << 20;
const POLL: Duration = Duration::from_millis(100);

#[derive(Debug, Clone, PartialEq)]
pub enum Error {
    /// Couldn't connect to the server (message says why).
    Unreachable(String),
    /// The server answered "access denied": iperf3 uses this both for a server that is busy
    /// running another test and for one that restricts who may connect.
    AccessDenied,
    ServerError(String),
    Protocol(String),
    Cancelled,
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Unreachable(m) | Error::ServerError(m) | Error::Protocol(m) => {
                f.write_str(&super::verdict::plain_arg(m))
            }
            Error::AccessDenied => f.write_str(ACCESS_DENIED_TEXT),
            Error::Cancelled => f.write_str("Cancelled."),
        }
    }
}

impl std::error::Error for Error {}

const ACCESS_DENIED_TEXT: &str =
    "The server refused the test: it is busy running another test, or it restricts who may connect.";

/// A translatable message: the English template with its arguments, encoded so a front end can
/// render it in its language (`Error::localized`) while `Display` stays English.
pub(crate) fn msg(tpl: &str, args: &[String]) -> String {
    super::verdict::nested(tpl, args)
}

/// What the OS said, as a UI phrase where the kind is a common one and as the OS's own words
/// otherwise.
fn os_arg(e: &io::Error) -> String {
    use io::ErrorKind as K;
    let phrase = match e.kind() {
        K::ConnectionRefused => "Connection refused",
        K::ConnectionReset => "The connection was reset",
        K::ConnectionAborted => "The connection was aborted",
        K::NotConnected => "Not connected",
        K::AddrInUse => "Address already in use",
        K::AddrNotAvailable => "Address not available",
        K::BrokenPipe => "The connection was closed",
        K::TimedOut | K::WouldBlock => "The connection timed out",
        K::PermissionDenied => "Permission denied",
        K::NetworkUnreachable => "Network is unreachable",
        K::HostUnreachable => "No route to host",
        K::UnexpectedEof => "The server closed the connection.",
        _ => return e.to_string(),
    };
    super::verdict::nested_arg(phrase)
}

impl Error {
    /// This error as an argument of a translatable template: sentences are UI strings (nested
    /// fragments, see `verdict`) that a front end renders in its language; only the detail the OS
    /// or the server itself supplied (a hostname, an unknown error code) passes through as it came.
    pub fn localized_arg(&self) -> String {
        match self {
            Error::AccessDenied => super::verdict::nested_arg(ACCESS_DENIED_TEXT),
            Error::Cancelled => super::verdict::nested_arg("Cancelled."),
            Error::Unreachable(m) | Error::ServerError(m) | Error::Protocol(m) => m.clone(),
        }
    }

    /// The message in the active UI language.
    pub fn localized(&self) -> String {
        super::verdict::loc_arg(&self.localized_arg())
    }

    /// Whether the server itself turned the test away (busy / access denied / error state).
    pub fn is_server_refusal(&self) -> bool {
        matches!(self, Error::AccessDenied | Error::ServerError(_))
    }
}

type Res<T> = Result<T, Error>;

fn io_err(what: &str, e: io::Error) -> Error {
    Error::Protocol(msg("%1$@: %2$@", &[super::verdict::nested_arg(what), os_arg(&e)]))
}

#[derive(Debug, Clone, PartialEq)]
pub struct Params {
    pub host: String,
    pub port: u16,
    pub udp: bool,
    /// The server sends (a download).
    pub reverse: bool,
    pub secs: u32,
    pub streams: u32,
    /// UDP only: total offered rate over all streams, bits/s.
    pub bandwidth_bps: u64,
    pub len: usize,
}

impl Params {
    pub fn tcp(host: &str, port: u16, reverse: bool, secs: u32, streams: u32) -> Params {
        Params {
            host: host.into(),
            port,
            udp: false,
            reverse,
            secs,
            streams: streams.max(1),
            bandwidth_bps: 0,
            len: TCP_LEN,
        }
    }

    pub fn udp(host: &str, port: u16, reverse: bool, secs: u32, streams: u32, total_bps: u64) -> Params {
        Params {
            host: host.into(),
            port,
            udp: true,
            reverse,
            secs,
            streams: streams.max(1),
            bandwidth_bps: total_bps,
            len: UDP_LEN,
        }
    }

    fn json(&self) -> Value {
        let mut v = json!({
            "omit": 0,
            "time": self.secs,
            "parallel": self.streams,
            "len": self.len,
            "pacing_timer": 1000,
            "client_version": "3.17",
        });
        if self.udp {
            v["udp"] = true.into();
            v["bandwidth"] = (self.bandwidth_bps / self.streams as u64).into();
        } else {
            v["tcp"] = true.into();
        }
        if self.reverse {
            v["reverse"] = true.into();
        }
        v
    }
}

/// One per-second sample handed to the progress callback.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Sample {
    pub second: u32,
    pub mbps: f64,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct UdpStats {
    pub packets_received: u64,
    pub lost: u64,
    pub out_of_order: u64,
    pub jitter_ms: f64,
    /// Receive buffer granted to this side's sockets, when this side received.
    pub rcvbuf_bytes: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Outcome {
    pub streams: u32,
    pub bytes: u64,
    pub mbps: f64,
    /// Per-second total Mbit/s, counted by this client.
    pub intervals: Vec<f64>,
    /// `None` = not reported (never zero by default).
    pub retransmits: Option<u64>,
    pub client_cpu_pct: Option<f64>,
    pub server_cpu_pct: Option<f64>,
    pub udp: Option<UdpStats>,
    /// Local address of the control connection (to find the interface that was used).
    pub local_ip: Option<std::net::IpAddr>,
}

pub fn resolve(host: &str, port: u16) -> Res<SocketAddr> {
    let mut addrs = (host, port)
        .to_socket_addrs()
        .map_err(|_| Error::Unreachable(msg("Couldn't resolve %1$@.", &[host.to_string()])))?;
    let all: Vec<SocketAddr> = addrs.by_ref().collect();
    all.iter()
        .find(|a| a.is_ipv4())
        .or(all.first())
        .copied()
        .ok_or_else(|| Error::Unreachable(msg("Couldn't resolve %1$@.", &[host.to_string()])))
}

fn make_cookie() -> [u8; COOKIE_LEN] {
    const ALPHABET: &[u8] = b"abcdefghijklmnopqrstuvwxyz234567";
    let mut seed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos() as u64)
        .unwrap_or(1)
        ^ (std::process::id() as u64).rotate_left(32);
    let mut out = [0u8; COOKIE_LEN];
    for b in out.iter_mut().take(COOKIE_LEN - 1) {
        // xorshift64*
        seed ^= seed >> 12;
        seed ^= seed << 25;
        seed ^= seed >> 27;
        let r = seed.wrapping_mul(0x2545_F491_4F6C_DD1D);
        *b = ALPHABET[(r >> 59) as usize % ALPHABET.len()];
    }
    out
}

struct Control {
    sock: TcpStream,
    cancel: Arc<AtomicBool>,
}

impl Control {
    fn read_full(&mut self, buf: &mut [u8], wait: Duration) -> Res<()> {
        let deadline = Instant::now() + wait;
        let mut got = 0;
        while got < buf.len() {
            if self.cancel.load(Ordering::Relaxed) {
                return Err(Error::Cancelled);
            }
            match self.sock.read(&mut buf[got..]) {
                Ok(0) => return Err(Error::Protocol(msg("The server closed the connection.", &[]))),
                Ok(n) => got += n,
                Err(e) if matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut) => {
                    if Instant::now() > deadline {
                        return Err(Error::Protocol(msg("Timed out waiting for the server.", &[])));
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
                Err(e) => return Err(io_err("Lost the control connection", e)),
            }
        }
        Ok(())
    }

    fn state(&mut self, wait: Duration) -> Res<i8> {
        let mut b = [0u8; 1];
        self.read_full(&mut b, wait)?;
        let s = b[0] as i8;
        match s {
            ACCESS_DENIED => Err(Error::AccessDenied),
            SERVER_ERROR => {
                let mut e = [0u8; 8];
                Err(Error::ServerError(
                    match self.read_full(&mut e, Duration::from_secs(2)) {
                        Ok(()) => msg(
                            "The iperf3 server reported an error (iperf3 error %1$@, errno %2$@).",
                            &[
                                u32::from_be_bytes([e[0], e[1], e[2], e[3]]).to_string(),
                                u32::from_be_bytes([e[4], e[5], e[6], e[7]]).to_string(),
                            ],
                        ),
                        Err(_) => msg("The iperf3 server reported an error.", &[]),
                    },
                ))
            }
            s => Ok(s),
        }
    }

    fn expect(&mut self, want: i8, wait: Duration) -> Res<()> {
        let got = self.state(wait)?;
        if got == want {
            Ok(())
        } else {
            Err(Error::Protocol(msg(
                "Unexpected iperf3 state %1$@ (expected %2$@); is this an iperf3 server?",
                &[got.to_string(), want.to_string()],
            )))
        }
    }

    fn send_state(&mut self, s: i8) -> Res<()> {
        self.sock
            .write_all(&[s as u8])
            .map_err(|e| io_err("Couldn't write to the server", e))
    }

    fn send_json(&mut self, v: &Value) -> Res<()> {
        let body =
            serde_json::to_vec(v).map_err(|_| Error::Protocol(msg("Couldn't write to the server", &[])))?;
        let mut msg = (body.len() as u32).to_be_bytes().to_vec();
        msg.extend_from_slice(&body);
        self.sock
            .write_all(&msg)
            .map_err(|e| io_err("Couldn't write to the server", e))
    }

    fn read_json(&mut self, wait: Duration) -> Res<Value> {
        let mut len = [0u8; 4];
        self.read_full(&mut len, wait)?;
        let n = u32::from_be_bytes(len) as usize;
        if n == 0 || n > 4 << 20 {
            return Err(Error::Protocol(msg(
                "Bad results length %1$@ from the server.",
                &[n.to_string()],
            )));
        }
        let mut body = vec![0u8; n];
        self.read_full(&mut body, wait)?;
        serde_json::from_slice(&body).map_err(|_| Error::Protocol(msg("Bad results from the server.", &[])))
    }
}

#[derive(Default)]
struct StreamOut {
    bytes: u64,
    packets: u64,
    lost: i64,
    out_of_order: u64,
    jitter_s: f64,
    retrans: Option<u64>,
    /// Kept open until the results exchange is over: closing a data socket while the server is
    /// still sending makes it abort the test with a reset.
    keep: Option<Box<dyn std::any::Any + Send>>,
}

fn would_block(e: &io::Error) -> bool {
    matches!(
        e.kind(),
        io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut | io::ErrorKind::Interrupted
    )
}

fn tcp_send(mut s: TcpStream, len: usize, total: Arc<AtomicU64>, stop: Arc<AtomicBool>) -> StreamOut {
    let buf = vec![0u8; len];
    let mut out = StreamOut::default();
    let _ = s.set_write_timeout(Some(POLL));
    while !stop.load(Ordering::Relaxed) {
        match s.write(&buf) {
            Ok(n) => {
                out.bytes += n as u64;
                total.fetch_add(n as u64, Ordering::Relaxed);
            }
            Err(e) if would_block(&e) => {}
            Err(_) => break,
        }
    }
    out.retrans = sys::tcp_retransmits(&s);
    out.keep = Some(Box::new(s));
    out
}

fn tcp_recv(mut s: TcpStream, len: usize, total: Arc<AtomicU64>, stop: Arc<AtomicBool>) -> StreamOut {
    let mut buf = vec![0u8; len];
    let mut out = StreamOut::default();
    let _ = s.set_read_timeout(Some(POLL));
    while !stop.load(Ordering::Relaxed) {
        match s.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                out.bytes += n as u64;
                total.fetch_add(n as u64, Ordering::Relaxed);
            }
            Err(e) if would_block(&e) => {}
            Err(_) => break,
        }
    }
    out.keep = Some(Box::new(s));
    out
}

fn udp_send(
    sock: UdpSocket,
    len: usize,
    bps: f64,
    total: Arc<AtomicU64>,
    stop: Arc<AtomicBool>,
) -> StreamOut {
    let mut pkt = vec![0u8; len.max(UDP_HEADER)];
    let mut out = StreamOut::default();
    let start = Instant::now();
    let mut count: u32 = 0;
    let bits_per_pkt = (len * 8) as f64;
    let mut sent_bits = 0.0f64;
    let one_ms_bits = bps * 0.001;
    while !stop.load(Ordering::Relaxed) {
        let elapsed = start.elapsed().as_secs_f64();
        let due_bits = elapsed * bps;
        // After a late wake never catch up: forgive anything over 1 ms of traffic.
        if due_bits - sent_bits > one_ms_bits {
            sent_bits = due_bits - one_ms_bits;
        }
        let ahead = (sent_bits - due_bits) / bps;
        if ahead > 0.002 {
            thread::sleep(Duration::from_secs_f64(ahead - 0.001));
            continue;
        }
        if ahead > 0.0 {
            std::hint::spin_loop();
            continue;
        }
        let owed = (((due_bits - sent_bits) / bits_per_pkt) as usize).clamp(1, 8);
        for _ in 0..owed {
            count = count.wrapping_add(1);
            let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
            pkt[0..4].copy_from_slice(&(now.as_secs() as u32).to_be_bytes());
            pkt[4..8].copy_from_slice(&now.subsec_micros().to_be_bytes());
            pkt[8..12].copy_from_slice(&count.to_be_bytes());
            match sock.send(&pkt) {
                Ok(n) => {
                    out.bytes += n as u64;
                    out.packets += 1;
                    total.fetch_add(n as u64, Ordering::Relaxed);
                }
                Err(_) => {
                    // A failed send isn't a sent packet: give its number back.
                    count = count.wrapping_sub(1);
                    thread::sleep(Duration::from_micros(50));
                    break;
                }
            }
            sent_bits += bits_per_pkt;
        }
    }
    out.keep = Some(Box::new(sock));
    out
}

fn udp_recv(sock: UdpSocket, total: Arc<AtomicU64>, stop: Arc<AtomicBool>) -> StreamOut {
    let mut buf = vec![0u8; 65_536];
    let mut out = StreamOut::default();
    let _ = sock.set_read_timeout(Some(POLL));
    let mut expected: u32 = 1;
    let mut prev_transit: Option<f64> = None;
    while !stop.load(Ordering::Relaxed) {
        let n = match sock.recv(&mut buf) {
            Ok(n) => n,
            Err(e) if would_block(&e) => continue,
            Err(e) if e.kind() == io::ErrorKind::ConnectionRefused => continue,
            Err(_) => break,
        };
        total.fetch_add(n as u64, Ordering::Relaxed);
        out.bytes += n as u64;
        if n < UDP_HEADER {
            continue;
        }
        let word = |i: usize| u32::from_be_bytes([buf[i], buf[i + 1], buf[i + 2], buf[i + 3]]);
        let (sec, usec, pcount) = (word(0), word(4), word(8));
        if pcount > i32::MAX as u32 {
            continue; // the sender's end-of-stream marker
        }
        out.packets += 1;
        if pcount >= expected {
            out.lost += (pcount - expected) as i64;
            expected = pcount.wrapping_add(1);
        } else {
            out.out_of_order += 1;
            if out.lost > 0 {
                out.lost -= 1;
            }
        }
        // RFC 1889 interarrival jitter on the one-way transit time (the clock offset cancels).
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs_f64();
        let transit = now - (sec as f64 + usec as f64 / 1e6);
        if let Some(p) = prev_transit {
            out.jitter_s += ((transit - p).abs() - out.jitter_s) / 16.0;
        }
        prev_transit = Some(transit);
    }
    out.keep = Some(Box::new(sock));
    out
}

fn bind_for(addr: &SocketAddr) -> io::Result<UdpSocket> {
    UdpSocket::bind(if addr.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" })
}

fn udp_handshake(addr: SocketAddr) -> Res<(UdpSocket, Option<u64>)> {
    let sock = bind_for(&addr).map_err(|e| io_err("Couldn't open a UDP socket", e))?;
    let granted = sys::udp_buffers(&sock, UDP_BUF);
    sock.connect(addr)
        .map_err(|e| io_err("Couldn't connect the UDP socket", e))?;
    // The handshake and its reply are single datagrams. On a lossy or reordering link the reply can
    // be lost, delayed, or overtaken by the first data packets of a download. Any datagram from the
    // server proves it took the handshake, so look (without consuming) and go on if it isn't the
    // reply; ask again only if nothing at all answers within two seconds.
    sock.set_read_timeout(Some(Duration::from_millis(250))).ok();
    let mut dgram = [0u8; 2048];
    for attempt in 0..3 {
        sock.send(&[0x39, 0x38, 0x37, 0x36])
            .map_err(|e| io_err("Couldn't reach the server's UDP port", e))?;
        let began = Instant::now();
        while began.elapsed() < Duration::from_secs(2) {
            match sock.peek(&mut dgram) {
                Ok(4) => {
                    let _ = sock.recv(&mut dgram); // the reply (or a 4-byte stray): consume it
                    if dgram[..4] == [0x36, 0x37, 0x38, 0x39] {
                        return Ok((sock, granted));
                    }
                }
                Ok(_) => return Ok((sock, granted)), // data already flowing; leave it queued
                Err(e) if matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut) => {}
                Err(e) => {
                    // An ICMP "port unreachable" surfaces as a refused connection: nothing is listening.
                    if attempt == 2 || e.kind() == io::ErrorKind::ConnectionRefused {
                        return Err(Error::Protocol(msg(
                            "The server's UDP port didn't answer (a firewall may block UDP 5201).",
                            &[],
                        )));
                    }
                    break;
                }
            }
        }
    }
    Err(Error::Protocol(msg(
        "The server's UDP port didn't answer (a firewall may block UDP 5201).",
        &[],
    )))
}

fn mbps(bytes: u64, secs: f64) -> f64 {
    if secs <= 0.0 {
        0.0
    } else {
        bytes as f64 * 8.0 / secs / 1e6
    }
}

/// Runs one iperf3 test. `on_sample` is called once per second from the calling thread.
pub fn run(p: &Params, cancel: &Arc<AtomicBool>, on_sample: &mut dyn FnMut(Sample)) -> Res<Outcome> {
    let addr = resolve(&p.host, p.port)?;
    let sock = TcpStream::connect_timeout(&addr, Duration::from_secs(5)).map_err(|e| {
        Error::Unreachable(msg(
            "Couldn't connect to %1$@:%2$@: %3$@",
            &[p.host.clone(), p.port.to_string(), os_arg(&e)],
        ))
    })?;
    let _ = sock.set_nodelay(true);
    let _ = sock.set_read_timeout(Some(POLL));
    let local_ip = sock.local_addr().ok().map(|a| a.ip());
    let mut ctl = Control {
        sock,
        cancel: cancel.clone(),
    };
    let result = run_inner(p, addr, &mut ctl, cancel, on_sample);
    if matches!(result, Err(Error::Cancelled)) {
        let _ = ctl.send_state(CLIENT_TERMINATE);
    }
    result.map(|mut o| {
        o.local_ip = local_ip;
        o
    })
}

fn run_inner(
    p: &Params,
    addr: SocketAddr,
    ctl: &mut Control,
    cancel: &Arc<AtomicBool>,
    on_sample: &mut dyn FnMut(Sample),
) -> Res<Outcome> {
    let cookie = make_cookie();
    ctl.sock
        .write_all(&cookie)
        .map_err(|e| io_err("Couldn't write to the server", e))?;
    ctl.expect(PARAM_EXCHANGE, Duration::from_secs(10))?;
    ctl.send_json(&p.json())?;
    ctl.expect(CREATE_STREAMS, Duration::from_secs(10))?;

    // Data connections.
    enum Conn {
        Tcp(TcpStream),
        Udp(UdpSocket),
    }
    let mut conns = Vec::new();
    let mut rcvbuf = None;
    for _ in 0..p.streams {
        if p.udp {
            let (s, g) = udp_handshake(addr)?;
            rcvbuf = rcvbuf.or(g);
            conns.push(Conn::Udp(s));
        } else {
            let mut s = TcpStream::connect_timeout(&addr, Duration::from_secs(5))
                .map_err(|e| Error::Unreachable(msg("Couldn't open a data stream: %1$@", &[os_arg(&e)])))?;
            let _ = s.set_nodelay(true);
            s.write_all(&cookie)
                .map_err(|e| io_err("Couldn't open a data stream", e))?;
            conns.push(Conn::Tcp(s));
        }
    }

    // TEST_START, then TEST_RUNNING.
    loop {
        match ctl.state(Duration::from_secs(10))? {
            TEST_RUNNING => break,
            TEST_START => {}
            s => {
                return Err(Error::Protocol(msg(
                    "Unexpected iperf3 state %1$@ before the test.",
                    &[s.to_string()],
                )))
            }
        }
    }

    let total = Arc::new(AtomicU64::new(0));
    let stop = Arc::new(AtomicBool::new(false));
    let per_stream_bps = (p.bandwidth_bps as f64 / p.streams as f64).max(1.0);
    let cpu0 = sys::process_cpu_seconds();
    let t0 = Instant::now();
    let mut handles = Vec::new();
    for c in conns {
        let (total, stop, len) = (total.clone(), stop.clone(), p.len);
        let reverse = p.reverse;
        handles.push(thread::spawn(move || match (c, reverse) {
            (Conn::Tcp(s), false) => tcp_send(s, len, total, stop),
            (Conn::Tcp(s), true) => tcp_recv(s, len, total, stop),
            (Conn::Udp(s), false) => udp_send(s, len, per_stream_bps, total, stop),
            (Conn::Udp(s), true) => udp_recv(s, total, stop),
        }));
    }

    let mut intervals = Vec::new();
    let mut last_bytes = 0u64;
    let mut last_t = 0.0f64;
    let mut cancelled = false;
    'secs: for sec in 1..=p.secs {
        let due = t0 + Duration::from_secs(sec as u64);
        while Instant::now() < due {
            if cancel.load(Ordering::Relaxed) {
                cancelled = true;
                break 'secs;
            }
            thread::sleep(Duration::from_millis(20).min(due - Instant::now()));
        }
        let now_t = t0.elapsed().as_secs_f64();
        let b = total.load(Ordering::Relaxed);
        let rate = mbps(b - last_bytes, now_t - last_t);
        last_bytes = b;
        last_t = now_t;
        intervals.push(rate);
        on_sample(Sample {
            second: sec,
            mbps: rate,
        });
    }
    let wall = t0.elapsed().as_secs_f64();
    let cpu1 = sys::process_cpu_seconds();
    stop.store(true, Ordering::Relaxed);
    if !cancelled {
        ctl.send_state(TEST_END).ok();
    }
    let outs: Vec<StreamOut> = handles
        .into_iter()
        .map(|h| h.join().unwrap_or_default())
        .collect();
    if cancelled {
        return Err(Error::Cancelled);
    }

    // Exchange results.
    ctl.expect(EXCHANGE_RESULTS, Duration::from_secs(20))?;
    let bytes: u64 = outs.iter().map(|o| o.bytes).sum();
    let client_cpu = match (cpu0, cpu1) {
        (Some(a), Some(b)) if wall > 0.0 => Some(((b - a) / wall * 100.0).max(0.0)),
        _ => None,
    };
    let known_retrans: Option<u64> = if !p.reverse && !p.udp && outs.iter().all(|o| o.retrans.is_some()) {
        Some(outs.iter().filter_map(|o| o.retrans).sum())
    } else {
        None
    };
    let streams_json: Vec<Value> = outs
        .iter()
        .enumerate()
        .map(|(i, o)| {
            // iperf3 numbers its sockets 1, 3, 4, ...
            let id = if i == 0 { 1 } else { i + 2 };
            let (packets, errors) = if p.udp {
                if p.reverse {
                    (o.packets as i64 + o.lost.max(0), o.lost.max(0))
                } else {
                    (o.packets as i64, 0)
                }
            } else {
                (0, 0)
            };
            json!({
                "id": id,
                "bytes": o.bytes,
                "retransmits": o.retrans.map(|r| r as i64).unwrap_or(-1),
                "jitter": o.jitter_s,
                "errors": errors,
                "omitted_errors": 0,
                "packets": packets,
                "omitted_packets": 0,
                "start_time": 0,
                "end_time": wall,
            })
        })
        .collect();
    ctl.send_json(&json!({
        "cpu_util_total": client_cpu.unwrap_or(0.0),
        "cpu_util_user": 0.0,
        "cpu_util_system": 0.0,
        "sender_has_retransmits": if known_retrans.is_some() { 1 } else { -1 },
        "streams": streams_json,
    }))?;
    let server = ctl.read_json(Duration::from_secs(20))?;
    // DISPLAY_RESULTS, then we say we're done; the server may already be hanging up.
    if ctl.state(Duration::from_secs(5)).ok() == Some(DISPLAY_RESULTS) {
        let _ = ctl.send_state(IPERF_DONE);
    }

    let server_cpu = server.get("cpu_util_total").and_then(Value::as_f64);
    let server_streams = server
        .get("streams")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let mut retransmits = known_retrans;
    if p.reverse && !p.udp {
        let has = server
            .get("sender_has_retransmits")
            .and_then(Value::as_i64)
            .map(|v| v >= 0)
            .unwrap_or(true);
        let rs: Vec<i64> = server_streams
            .iter()
            .filter_map(|s| s.get("retransmits").and_then(Value::as_i64))
            .filter(|r| *r >= 0)
            .collect();
        retransmits = (has && !rs.is_empty()).then(|| rs.iter().sum::<i64>() as u64);
    }

    let udp = p.udp.then(|| {
        if p.reverse {
            // This side received: our own counts are authoritative.
            let n = outs.len().max(1) as f64;
            UdpStats {
                packets_received: outs.iter().map(|o| o.packets).sum(),
                lost: outs.iter().map(|o| o.lost.max(0) as u64).sum(),
                out_of_order: outs.iter().map(|o| o.out_of_order).sum(),
                jitter_ms: outs.iter().map(|o| o.jitter_s).sum::<f64>() / n * 1000.0,
                rcvbuf_bytes: rcvbuf,
            }
        } else {
            // The server received: its jitter / loss / packet counts are authoritative.
            let n = server_streams.len().max(1) as f64;
            let g = |k: &str| -> f64 {
                server_streams
                    .iter()
                    .filter_map(|s| s.get(k).and_then(Value::as_f64))
                    .sum()
            };
            let (packets, errors) = (g("packets") as u64, g("errors") as u64);
            UdpStats {
                packets_received: packets.saturating_sub(errors),
                lost: errors,
                out_of_order: 0,
                jitter_ms: g("jitter") / n * 1000.0,
                rcvbuf_bytes: None,
            }
        }
    });

    drop(outs);
    Ok(Outcome {
        streams: p.streams,
        bytes,
        mbps: mbps(bytes, wall),
        intervals,
        retransmits,
        client_cpu_pct: client_cpu,
        server_cpu_pct: server_cpu,
        udp,
        local_ip: None,
    })
}

#[cfg(test)]
pub(crate) mod mock;

#[cfg(test)]
mod tests {
    use super::mock::*;
    use super::*;

    fn run_ok(p: &Params) -> Outcome {
        run(p, &Arc::new(AtomicBool::new(false)), &mut |_| {}).unwrap()
    }

    #[test]
    fn tcp_upload_counts_bytes_and_intervals() {
        let m = Mock::start(MockCfg::default());
        let mut samples = Vec::new();
        let o = run(
            &Params::tcp("127.0.0.1", m.port, false, 2, 3),
            &Arc::new(AtomicBool::new(false)),
            &mut |s| samples.push(s),
        )
        .unwrap();
        let seen = m.finish();
        assert_eq!(seen.params["parallel"], 3);
        assert_eq!(seen.params["time"], 2);
        assert_eq!(seen.params["tcp"], true);
        assert!(seen.params.get("reverse").is_none());
        assert_eq!(seen.params["len"], 131072);
        assert!(seen.params.get("bandwidth").is_none());
        assert_eq!(seen.cookie_len, 37);
        assert_eq!(seen.data_conns, 3);
        assert!(o.bytes > 10_000_000, "{o:?}");
        assert_eq!(o.intervals.len(), 2);
        assert_eq!(samples.len(), 2);
        assert_eq!(samples[1].second, 2);
        assert!(o.mbps > 100.0);
        assert_eq!(o.streams, 3);
        assert_eq!(o.server_cpu_pct, Some(12.5));
        assert!(o.local_ip.is_some());
        // The server saw roughly what the client counted.
        assert!(seen.bytes_received > 0);
        // Client-side TCP_INFO: known on Linux, unknown elsewhere.
        if cfg!(any(target_os = "linux", target_os = "android")) {
            assert!(o.retransmits.is_some());
        } else {
            assert_eq!(o.retransmits, None);
        }
        // The client reported its own results back.
        assert_eq!(seen.client_results["streams"].as_array().unwrap().len(), 3);
        let ids: Vec<i64> = seen.client_results["streams"]
            .as_array()
            .unwrap()
            .iter()
            .map(|s| s["id"].as_i64().unwrap())
            .collect();
        assert_eq!(ids, vec![1, 3, 4]);
        assert!(seen.client_done);
    }

    #[test]
    fn tcp_download_reports_server_retransmits() {
        let m = Mock::start(MockCfg {
            retrans: 7,
            ..Default::default()
        });
        let o = run_ok(&Params::tcp("127.0.0.1", m.port, true, 2, 2));
        let seen = m.finish();
        assert_eq!(seen.params["reverse"], true);
        assert!(o.bytes > 10_000_000);
        // 2 streams x 7.
        assert_eq!(o.retransmits, Some(14));
        assert_eq!(o.intervals.len(), 2);
    }

    #[test]
    fn tcp_download_with_unreported_retransmits_is_none() {
        let m = Mock::start(MockCfg {
            retrans: -1,
            ..Default::default()
        });
        let o = run_ok(&Params::tcp("127.0.0.1", m.port, true, 2, 1));
        m.finish();
        assert_eq!(o.retransmits, None);
    }

    #[test]
    fn udp_upload_uses_server_reported_loss_and_jitter() {
        let m = Mock::start(MockCfg {
            udp_report: Some((0.000_25, 30, 10_000)),
            ..Default::default()
        });
        let o = run_ok(&Params::udp("127.0.0.1", m.port, false, 2, 2, 40_000_000));
        let seen = m.finish();
        assert_eq!(seen.params["udp"], true);
        assert_eq!(seen.params["len"], 1448);
        // Total 40 Mbit/s over 2 streams: iperf3's -b is per stream.
        assert_eq!(seen.params["bandwidth"], 20_000_000);
        assert_eq!(seen.udp_handshakes, 2);
        let u = o.udp.unwrap();
        // 2 streams report 10000 packets / 30 lost each in the mock.
        assert_eq!(u.lost, 60);
        assert_eq!(u.packets_received, 20_000 - 60);
        assert!((u.jitter_ms - 0.25).abs() < 1e-9);
        // 2 s at 40 Mbit/s is about 10 MB; pacing must keep close to it.
        let expect = 40e6 / 8.0 * 2.0;
        assert!(
            (seen.bytes_received as f64) > expect * 0.2 && (seen.bytes_received as f64) < expect * 1.3,
            "{} vs {expect}",
            seen.bytes_received
        );
        assert!(o.mbps > 8.0 && o.mbps < 55.0, "{}", o.mbps);
    }

    #[test]
    fn udp_download_measures_loss_reorder_and_jitter_itself() {
        let m = Mock::start(MockCfg {
            udp_drop_every: 100,
            udp_swap_every: 37,
            ..Default::default()
        });
        let o = run_ok(&Params::udp("127.0.0.1", m.port, true, 2, 1, 60_000_000));
        let seen = m.finish();
        assert_eq!(seen.params["reverse"], true);
        let u = o.udp.unwrap();
        let total = (u.packets_received + u.lost) as f64;
        assert!(total > 2000.0, "{u:?}");
        let loss = u.lost as f64 * 100.0 / total;
        assert!((0.7..1.4).contains(&loss), "loss {loss}% {u:?}");
        assert!(u.out_of_order > 5, "{u:?}");
        assert!(u.jitter_ms >= 0.0 && u.jitter_ms < 50.0);
        assert!(u.rcvbuf_bytes.is_some());
    }

    #[test]
    fn access_denied_and_busy() {
        let m = Mock::start(MockCfg {
            first_byte: Some(0xFF),
            ..Default::default()
        });
        let e = run(
            &Params::tcp("127.0.0.1", m.port, false, 1, 1),
            &Arc::new(AtomicBool::new(false)),
            &mut |_| {},
        )
        .unwrap_err();
        assert_eq!(e, Error::AccessDenied);
        assert!(e.is_server_refusal());
        assert!(e.to_string().contains("busy"));
        m.finish();
    }

    #[test]
    fn server_error_state() {
        let m = Mock::start(MockCfg {
            first_byte: Some(0xFE),
            ..Default::default()
        });
        let e = run(
            &Params::tcp("127.0.0.1", m.port, false, 1, 1),
            &Arc::new(AtomicBool::new(false)),
            &mut |_| {},
        )
        .unwrap_err();
        match &e {
            Error::ServerError(_) => {
                let m = e.to_string();
                assert!(m.contains("iperf3 error 5") && m.contains("errno 9"), "{m}");
            }
            other => panic!("{other:?}"),
        }
        assert!(e.is_server_refusal());
        m.finish();
    }

    #[test]
    fn unreachable_and_unresolvable() {
        // A port nothing listens on.
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = l.local_addr().unwrap().port();
        drop(l);
        let e = run(
            &Params::tcp("127.0.0.1", port, false, 1, 1),
            &Arc::new(AtomicBool::new(false)),
            &mut |_| {},
        )
        .unwrap_err();
        assert!(matches!(e, Error::Unreachable(_)), "{e:?}");
        assert!(!e.is_server_refusal());
        let e = resolve("definitely-not-a-host.invalid", 5201).unwrap_err();
        assert!(matches!(e, Error::Unreachable(_)));
    }

    #[test]
    fn not_an_iperf3_server_is_a_protocol_error() {
        let m = Mock::start(MockCfg {
            first_byte: Some(0x42),
            ..Default::default()
        });
        let e = run(
            &Params::tcp("127.0.0.1", m.port, false, 1, 1),
            &Arc::new(AtomicBool::new(false)),
            &mut |_| {},
        )
        .unwrap_err();
        assert!(matches!(e, Error::Protocol(_)), "{e:?}");
        m.finish();
    }

    #[test]
    fn cancel_stops_the_run() {
        let m = Mock::start(MockCfg::default());
        let cancel = Arc::new(AtomicBool::new(false));
        let c2 = cancel.clone();
        let started = Instant::now();
        let e = run(
            &Params::tcp("127.0.0.1", m.port, false, 30, 1),
            &cancel,
            &mut |s| {
                if s.second == 1 {
                    c2.store(true, Ordering::Relaxed);
                }
            },
        )
        .unwrap_err();
        assert_eq!(e, Error::Cancelled);
        assert!(started.elapsed() < Duration::from_secs(10));
        m.finish();
    }

    #[test]
    fn params_json_shapes() {
        let p = Params::udp("h", 1, true, 5, 4, 4_000_000_000);
        let j = p.json();
        assert_eq!(j["bandwidth"], 1_000_000_000u64);
        assert_eq!(j["udp"], true);
        assert!(j.get("tcp").is_none());
        let j = Params::tcp("h", 1, false, 5, 0).json();
        assert_eq!(j["parallel"], 1);
        assert_eq!(j["pacing_timer"], 1000);
        assert_eq!(j["client_version"], "3.17");
    }

    #[test]
    fn cookie_is_36_base32_chars_and_nul() {
        let c = make_cookie();
        assert_eq!(c.len(), 37);
        assert_eq!(c[36], 0);
        assert!(c[..36]
            .iter()
            .all(|b| b"abcdefghijklmnopqrstuvwxyz234567".contains(b)));
        thread::sleep(Duration::from_millis(2));
        assert_ne!(c, make_cookie());
    }

    /// Every sentence an error can carry is a UI string with a translation in all 8 languages
    /// that differs from the English (the OS phrases and the iperf3 protocol messages included).
    #[test]
    fn error_sentences_are_translated() {
        use io::ErrorKind as K;
        let kinds = [
            K::ConnectionRefused,
            K::ConnectionReset,
            K::ConnectionAborted,
            K::NotConnected,
            K::AddrInUse,
            K::AddrNotAvailable,
            K::BrokenPipe,
            K::TimedOut,
            K::WouldBlock,
            K::PermissionDenied,
            K::NetworkUnreachable,
            K::HostUnreachable,
            K::UnexpectedEof,
        ];
        let mut msgs: Vec<String> = Vec::new();
        for what in [
            "Couldn't write to the server",
            "Couldn't open a data stream",
            "Couldn't open a UDP socket",
            "Couldn't connect the UDP socket",
            "Couldn't reach the server's UDP port",
            "Lost the control connection",
        ] {
            for k in kinds {
                msgs.push(io_err(what, io::Error::from(k)).localized_arg());
            }
        }
        for e in [
            Error::Unreachable(msg("Couldn't resolve %1$@.", &["h".into()])),
            Error::Unreachable(msg(
                "Couldn't connect to %1$@:%2$@: %3$@",
                &[
                    "h".into(),
                    "1".into(),
                    os_arg(&io::Error::from(K::ConnectionRefused)),
                ],
            )),
            Error::Unreachable(msg(
                "Couldn't open a data stream: %1$@",
                &[os_arg(&io::Error::from(K::TimedOut))],
            )),
            Error::Unreachable(msg(
                "Couldn't reach %1$@:%2$@. Is an iperf3 server running there?",
                &["h".into(), "1".into()],
            )),
            Error::ServerError(msg(
                "The iperf3 server reported an error (iperf3 error %1$@, errno %2$@).",
                &["5".into(), "9".into()],
            )),
            Error::ServerError(msg("The iperf3 server reported an error.", &[])),
            Error::Protocol(msg("The server closed the connection.", &[])),
            Error::Protocol(msg("Timed out waiting for the server.", &[])),
            Error::Protocol(msg(
                "Unexpected iperf3 state %1$@ (expected %2$@); is this an iperf3 server?",
                &["1".into(), "2".into()],
            )),
            Error::Protocol(msg(
                "Unexpected iperf3 state %1$@ before the test.",
                &["1".into()],
            )),
            Error::Protocol(msg("Bad results length %1$@ from the server.", &["1".into()])),
            Error::Protocol(msg("Bad results from the server.", &[])),
            Error::Protocol(msg(
                "The server's UDP port didn't answer (a firewall may block UDP 5201).",
                &[],
            )),
            Error::AccessDenied,
            Error::Cancelled,
        ] {
            msgs.push(e.localized_arg());
        }
        let mut seen = std::collections::BTreeSet::new();
        for m in &msgs {
            for frag in m.split('\u{1}').skip(1) {
                seen.insert(frag.split('\u{2}').next().unwrap().to_string());
            }
        }
        assert!(seen.len() >= 25, "{seen:?}");
        for tpl in seen {
            if !tpl
                .replace("%1$@", "")
                .replace("%2$@", "")
                .chars()
                .any(char::is_alphabetic)
            {
                continue; // a bare join of two fragments
            }
            let row = crate::strings::TABLE
                .binary_search_by(|(k, _)| (*k).cmp(tpl.as_str()))
                .map(|i| crate::strings::TABLE[i].1)
                .unwrap_or_else(|_| panic!("no translations for {tpl:?}"));
            for (col, tr) in row.iter().enumerate() {
                assert!(
                    !tr.is_empty() && *tr != tpl,
                    "{tpl:?} not translated to {}",
                    crate::strings::LANGS[col]
                );
            }
        }
    }

    #[test]
    fn error_messages_are_readable() {
        assert_eq!(Error::Cancelled.to_string(), "Cancelled.");
        assert_eq!(Error::Unreachable("x".into()).to_string(), "x");
    }
}
