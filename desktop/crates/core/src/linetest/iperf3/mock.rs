//! An in-process iperf3 server, just enough of the protocol to exercise the client: one test per
//! connection, TCP and UDP, both directions, with configurable results and refusals.

use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::{json, Value};

#[derive(Clone, Default)]
pub struct MockCfg {
    /// Answer the cookie with this byte and hang up (0xFF denied/busy, 0xFE error, other = junk).
    pub first_byte: Option<u8>,
    /// Retransmits the server reports per stream when it sends over TCP; -1 = not reported.
    pub retrans: i64,
    /// (jitter seconds, lost, packets) per stream, reported when it receives UDP.
    pub udp_report: Option<(f64, u64, u64)>,
    /// When it sends UDP: skip every Nth packet number / swap every Nth with its successor.
    pub udp_drop_every: u64,
    pub udp_swap_every: u64,
    /// Answer "access denied" once before every test after the first (a real server does for
    /// about a second after a test).
    pub busy_between: bool,
}

#[derive(Default, Clone)]
pub struct Seen {
    pub params: Value,
    pub cookie_len: usize,
    pub data_conns: usize,
    pub udp_handshakes: usize,
    pub bytes_received: u64,
    pub client_results: Value,
    pub client_done: bool,
}

pub struct Mock {
    pub port: u16,
    seen: Arc<Mutex<Seen>>,
    handle: JoinHandle<()>,
}

impl Mock {
    pub fn start(cfg: MockCfg) -> Mock {
        let (listener, udp, port) = bind_pair();
        let seen = Arc::new(Mutex::new(Seen::default()));
        let s2 = seen.clone();
        let handle = thread::spawn(move || {
            let _ = serve(listener, udp, cfg, &s2);
        });
        Mock { port, seen, handle }
    }

    pub fn finish(self) -> Seen {
        self.handle.join().unwrap();
        let s = self.seen.lock().unwrap().clone();
        s
    }
}

fn read_json(s: &mut TcpStream) -> Option<Value> {
    let mut len = [0u8; 4];
    s.read_exact(&mut len).ok()?;
    let mut body = vec![0u8; u32::from_be_bytes(len) as usize];
    s.read_exact(&mut body).ok()?;
    serde_json::from_slice(&body).ok()
}

fn write_json(s: &mut TcpStream, v: &Value) -> Option<()> {
    let body = serde_json::to_vec(v).ok()?;
    let mut m = (body.len() as u32).to_be_bytes().to_vec();
    m.extend(body);
    s.write_all(&m).ok()
}

/// Serves `tests` real test connections one after another; connections that hang up before
/// sending a cookie (latency probes) don't count.
pub fn serve_many(cfg: MockCfg, tests: usize) -> (u16, JoinHandle<()>) {
    let (listener, udp, port) = bind_pair();
    let h = thread::spawn(move || {
        let seen = Arc::new(Mutex::new(Seen::default()));
        let mut done = 0;
        let mut denied = false;
        while done < tests {
            let Ok((ctl, _)) = listener.accept() else { break };
            seen.lock().unwrap().cookie_len = 0;
            if cfg.busy_between && done > 0 && !denied {
                let busy = MockCfg {
                    first_byte: Some(0xFF),
                    ..cfg.clone()
                };
                let _ = handle(ctl, &listener, &udp, &busy, &seen);
                denied = seen.lock().unwrap().cookie_len > 0;
                continue;
            }
            let _ = handle(ctl, &listener, &udp, &cfg, &seen);
            if seen.lock().unwrap().cookie_len > 0 {
                done += 1;
                denied = false;
            }
        }
    });
    (port, h)
}

/// One port number for both protocols, reserved up front. A free TCP port is not necessarily free
/// for UDP (Windows excludes ranges, and parallel tests hold ephemeral UDP ports), so retry.
fn bind_pair() -> (TcpListener, UdpSocket, u16) {
    for _ in 0..100 {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        if let Ok(udp) = UdpSocket::bind(("127.0.0.1", port)) {
            return (listener, udp, port);
        }
    }
    panic!("no port free for both TCP and UDP");
}

fn serve(listener: TcpListener, udp: UdpSocket, cfg: MockCfg, seen: &Arc<Mutex<Seen>>) -> Option<()> {
    let (ctl, _) = listener.accept().ok()?;
    handle(ctl, &listener, &udp, &cfg, seen)
}

fn handle(
    mut ctl: TcpStream,
    listener: &TcpListener,
    udp_port: &UdpSocket,
    cfg: &MockCfg,
    seen: &Arc<Mutex<Seen>>,
) -> Option<()> {
    let cfg = cfg.clone();
    ctl.set_read_timeout(Some(Duration::from_secs(30))).ok();
    let mut cookie = [0u8; 37];
    ctl.read_exact(&mut cookie).ok()?;
    seen.lock().unwrap().cookie_len = cookie.len();
    if let Some(b) = cfg.first_byte {
        ctl.write_all(&[b]).ok()?;
        if b == 0xFE {
            ctl.write_all(&[0, 0, 0, 5, 0, 0, 0, 9]).ok()?;
        }
        // Keep the socket open briefly so the client reads what we sent.
        thread::sleep(Duration::from_millis(200));
        return Some(());
    }
    ctl.write_all(&[9]).ok()?;
    let params = read_json(&mut ctl)?;
    seen.lock().unwrap().params = params.clone();
    let udp = params.get("udp").is_some();
    let reverse = params.get("reverse").is_some();
    let n = params["parallel"].as_u64()? as usize;
    // The UDP port is bound before the listener is announced (see `bind_pair`): a hello that lands
    // on an unbound port draws an ICMP unreachable, which Windows turns into WSAECONNRESET.
    let udp_sock = if udp {
        let sock = udp_port.try_clone().ok()?;
        // Drop datagrams left over from an earlier test on the same port.
        sock.set_nonblocking(true).ok()?;
        let mut stale = [0u8; 2048];
        while sock.recv_from(&mut stale).is_ok() {}
        sock.set_nonblocking(false).ok()?;
        Some(sock)
    } else {
        None
    };
    ctl.write_all(&[10]).ok()?;

    let stop = Arc::new(AtomicBool::new(false));
    let total = Arc::new(AtomicU64::new(0));
    let mut workers = Vec::new();
    if let Some(sock) = udp_sock {
        sock.set_read_timeout(Some(Duration::from_secs(10))).ok();
        let mut peers = Vec::new();
        for _ in 0..n {
            let mut b = [0u8; 16];
            let (len, from) = sock.recv_from(&mut b).ok()?;
            assert_eq!(&b[..len], &[0x39, 0x38, 0x37, 0x36]);
            sock.send_to(&[0x36, 0x37, 0x38, 0x39], from).ok()?;
            peers.push(from);
        }
        seen.lock().unwrap().udp_handshakes = peers.len();
        ctl.write_all(&[1, 2]).ok()?;
        if reverse {
            for peer in peers {
                let s = sock.try_clone().ok()?;
                let (stop, cfg) = (stop.clone(), cfg.clone());
                workers.push(thread::spawn(move || udp_sender(s, peer, cfg, stop)));
            }
        } else {
            let (stop, total) = (stop.clone(), total.clone());
            sock.set_read_timeout(Some(Duration::from_millis(100))).ok();
            workers.push(thread::spawn(move || {
                let mut buf = vec![0u8; 65536];
                while !stop.load(Ordering::Relaxed) {
                    if let Ok((len, _)) = sock.recv_from(&mut buf) {
                        total.fetch_add(len as u64, Ordering::Relaxed);
                    }
                }
            }));
        }
    } else {
        let mut conns = Vec::new();
        for _ in 0..n {
            let (mut c, _) = listener.accept().ok()?;
            let mut ck = [0u8; 37];
            c.read_exact(&mut ck).ok()?;
            assert_eq!(ck, cookie);
            conns.push(c);
        }
        seen.lock().unwrap().data_conns = conns.len();
        ctl.write_all(&[1, 2]).ok()?;
        for mut c in conns {
            let (stop, total) = (stop.clone(), total.clone());
            if reverse {
                c.set_write_timeout(Some(Duration::from_millis(100))).ok();
                workers.push(thread::spawn(move || {
                    let buf = vec![0u8; 131072];
                    while !stop.load(Ordering::Relaxed) {
                        let _ = c.write(&buf);
                    }
                }));
            } else {
                c.set_read_timeout(Some(Duration::from_millis(100))).ok();
                workers.push(thread::spawn(move || {
                    let mut buf = vec![0u8; 131072];
                    while !stop.load(Ordering::Relaxed) {
                        match c.read(&mut buf) {
                            Ok(0) => break,
                            Ok(k) => {
                                total.fetch_add(k as u64, Ordering::Relaxed);
                            }
                            Err(_) => {}
                        }
                    }
                }));
            }
        }
    }

    // The client ends the test with TEST_END (4), or terminates (12).
    let mut st = [0u8; 1];
    let end = ctl.read_exact(&mut st);
    stop.store(true, Ordering::Relaxed);
    for w in workers {
        let _ = w.join();
    }
    seen.lock().unwrap().bytes_received = total.load(Ordering::Relaxed);
    end.ok()?;
    if st[0] != 4 {
        return Some(());
    }
    ctl.write_all(&[13]).ok()?;
    let client = read_json(&mut ctl)?;
    seen.lock().unwrap().client_results = client;

    let streams: Vec<Value> = (0..n)
        .map(|i| {
            let (jitter, errors, packets) = if udp && !reverse {
                cfg.udp_report.unwrap_or((0.0, 0, 0))
            } else {
                (0.0, 0, 0)
            };
            json!({
                "id": if i == 0 { 1 } else { i + 2 },
                "bytes": total.load(Ordering::Relaxed) / n as u64,
                "retransmits": if reverse && !udp { cfg.retrans } else { -1 },
                "jitter": jitter,
                "errors": errors,
                "omitted_errors": 0,
                "packets": packets,
                "omitted_packets": 0,
                "start_time": 0,
                "end_time": 2,
            })
        })
        .collect();
    write_json(
        &mut ctl,
        &json!({
            "cpu_util_total": 12.5,
            "cpu_util_user": 8.0,
            "cpu_util_system": 4.5,
            "sender_has_retransmits": if reverse && !udp && cfg.retrans >= 0 { 1 } else { -1 },
            "streams": streams,
        }),
    )?;
    ctl.write_all(&[14]).ok()?;
    let mut done = [0u8; 1];
    if ctl.read_exact(&mut done).is_ok() && done[0] == 16 {
        seen.lock().unwrap().client_done = true;
    }
    Some(())
}

fn udp_sender(sock: UdpSocket, peer: std::net::SocketAddr, cfg: MockCfg, stop: Arc<AtomicBool>) {
    let mut pkt = vec![0u8; 1448];
    let send = |pkt: &mut Vec<u8>, count: u32| {
        let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap();
        pkt[0..4].copy_from_slice(&(now.as_secs() as u32).to_be_bytes());
        pkt[4..8].copy_from_slice(&now.subsec_micros().to_be_bytes());
        pkt[8..12].copy_from_slice(&count.to_be_bytes());
        let _ = sock.send_to(pkt, peer);
    };
    let mut n: u32 = 1;
    let mut burst = 0;
    while !stop.load(Ordering::Relaxed) {
        let nn = n as u64;
        if cfg.udp_swap_every > 0 && nn.is_multiple_of(cfg.udp_swap_every) {
            send(&mut pkt, n + 1);
            send(&mut pkt, n);
            n += 2;
        } else if cfg.udp_drop_every > 0 && nn.is_multiple_of(cfg.udp_drop_every) {
            n += 1;
        } else {
            send(&mut pkt, n);
            n += 1;
        }
        burst += 1;
        if burst == 10 {
            burst = 0;
            thread::sleep(Duration::from_millis(1));
        }
    }
}
