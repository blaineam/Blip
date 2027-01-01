//! `blip-cli`: the Windows counterpart of the Mac's Shortcuts actions — same metric ids, same
//! settings keys, same tools. Output is plain text by default, `--json` for scripts.

use std::time::Duration;

use blip_core::bench::{BenchEngine, Profile};
use blip_core::settings::Settings;
use blip_core::{fmt, metrics};

const HELP: &str = "blip-cli — Blip's command line

USAGE
  blip-cli metric <id> [--avg|--min|--max] [--seconds N] [--raw]
  blip-cli metrics                       list metric ids
  blip-cli snapshot [--json|--md]        everything Blip knows right now
  blip-cli ping <host> [--count N]
  blip-cli trace <host> [--passes N]     traceroute / MTR summary (Blip Pro)
  blip-cli speedtest [--server URL]      self-hosted OpenSpeedTest server (default: Settings)
  blip-cli line-test <host> [--target 1g|2.5g|5g|10g] [--duration quick|sustained|<secs>]
                         [--streams N] [--port 5201] [--json]
                                         qualify an Ethernet run against an iperf3 server
                                         (exit 0 pass, 2 marginal / host-limited, 1 not qualified, 3 error)
  blip-cli disktest [--size 128|512|1024] [--path DIR]
  blip-cli bench [--quick] [--json]      Blip Bench (records into the app's history)
  blip-cli awake <minutes> [--display]   keep the PC awake while this runs (0 = until Ctrl+C)
  blip-cli get <key> | set <key> <value> (Blip Pro) | settings
  blip-cli open                          open the Blip popover
  blip-cli install-info                  Store package or not, and launch at login
  blip-cli --version

Everything runs as you: no administrator rights needed.";

fn flag(args: &[String], name: &str) -> bool {
    args.iter().any(|a| a == name)
}

fn opt<'a>(args: &'a [String], name: &str) -> Option<&'a str> {
    args.iter()
        .position(|a| a == name)
        .and_then(|i| args.get(i + 1))
        .map(String::as_str)
}

fn positional(args: &[String], n: usize) -> Option<&str> {
    let mut seen = 0;
    let mut skip = false;
    for a in args {
        if skip {
            skip = false;
            continue;
        }
        if a.starts_with("--") {
            skip = matches!(
                a.as_str(),
                "--seconds"
                    | "--count"
                    | "--passes"
                    | "--server"
                    | "--size"
                    | "--path"
                    | "--target"
                    | "--duration"
                    | "--streams"
                    | "--port"
                    | "--probes"
            );
            continue;
        }
        if seen == n {
            return Some(a);
        }
        seen += 1;
    }
    None
}

pub fn run(args: Vec<String>) -> i32 {
    let s = Settings::load();
    let pro = blip_core::entitlement::Entitlement::standard(&s);
    run_with(args, s, &pro)
}

/// `run` with the settings and Blip Pro entitlement given (tests pass their own).
pub fn run_with(args: Vec<String>, s: Settings, pro: &blip_core::entitlement::Entitlement) -> i32 {
    crate::state::apply_language(&s.language);
    let cmd = positional(&args, 0).unwrap_or("");
    // Blip Pro: `set` and `trace` are automation. Say so plainly (exit 2) rather than failing oddly.
    // `set launchAtLogin` is free (the same setting is free in the app); every other `set` is Pro.
    let free_set = cmd == "set" && positional(&args, 1) == Some("launchAtLogin");
    if let Some(text) = pro.cli_gate(cmd).filter(|_| !free_set) {
        eprintln!("{text}");
        return 2;
    }
    let rest: Vec<String> = {
        let mut r = args.clone();
        if let Some(i) = r.iter().position(|a| a == cmd) {
            r.remove(i);
        }
        r
    };
    match cmd {
        "" if flag(&args, "--version") => {
            println!("Blip {}", crate::VERSION);
            0
        }
        "" | "help" => {
            println!("{HELP}");
            if cmd.is_empty() && !flag(&args, "--help") && !flag(&args, "-h") {
                1
            } else {
                0
            }
        }
        "metrics" => {
            for m in metrics::CATALOG {
                println!(
                    "{:<20} {}{}",
                    m.id,
                    m.title,
                    if m.has_history { "  (avg/min/max)" } else { "" }
                );
            }
            0
        }
        "metric" => metric(&rest),
        "snapshot" => {
            let snap = blip_platform::snapshot_once(Duration::from_millis(1000));
            if flag(&rest, "--json") {
                println!("{}", serde_json::to_string_pretty(&snap).unwrap_or_default());
            } else {
                print!("{}", blip_core::export::markdown(&snap, &[], None));
            }
            0
        }
        "ping" => {
            let Some(host) = positional(&rest, 0) else {
                return usage();
            };
            let n: usize = opt(&rest, "--count").and_then(|c| c.parse().ok()).unwrap_or(4);
            let mut ok = 0;
            for _ in 0..n {
                match blip_platform::ping(host) {
                    Some(ms) => {
                        ok += 1;
                        println!("{host}: {}", fmt::ms(Some(ms)));
                    }
                    None => println!("{host}: timed out"),
                }
                std::thread::sleep(Duration::from_millis(500));
            }
            if ok > 0 {
                0
            } else {
                2
            }
        }
        "trace" => trace(&rest),
        "speedtest" => speedtest(&rest, &s),
        "line-test" => line_test(&rest, &s),
        "disktest" => disktest(&rest, &s),
        "bench" => bench(&rest),
        "awake" => awake(&rest),
        "get" => {
            let Some(key) = positional(&rest, 0) else {
                return usage();
            };
            match s.get(key) {
                Some(v) => {
                    println!("{v}");
                    0
                }
                None => {
                    eprintln!("unknown setting: {key}");
                    2
                }
            }
        }
        "set" => {
            let (Some(key), Some(value)) = (positional(&rest, 0), positional(&rest, 1)) else {
                return usage();
            };
            let mut s = s;
            match s.set(key, value) {
                Ok(()) => {
                    s.save();
                    if key == "launchAtLogin" {
                        if let Err(e) = blip_platform::set_launch_at_login(s.launch_at_login) {
                            eprintln!("{e}");
                            return 2;
                        }
                    }
                    println!("{key} = {}", s.get(key).unwrap_or_default());
                    println!("(A running Blip picks this up when you next open Settings or restart it.)");
                    0
                }
                Err(e) => {
                    eprintln!("{e}");
                    2
                }
            }
        }
        // How this copy was installed and what the system says about launch at login (CI, support).
        "install-info" => {
            println!("store package: {}", blip_platform::is_packaged());
            println!("launches at login: {}", blip_platform::launch_at_login());
            0
        }
        "settings" => {
            for (k, help) in Settings::CLI_KEYS {
                println!("{:<28} {:<24} {help}", k, s.get(k).unwrap_or_default());
            }
            0
        }
        "open" => {
            let exe = std::env::current_exe().ok().and_then(|p| {
                p.parent()
                    .map(|d| d.join(if cfg!(windows) { "Blip.exe" } else { "Blip" }))
            });
            match exe.and_then(|e| std::process::Command::new(e).arg("--show").spawn().ok()) {
                Some(_) => 0,
                None => {
                    eprintln!("Couldn't start Blip.exe next to blip-cli.");
                    2
                }
            }
        }
        other => {
            eprintln!("unknown command: {other}\n");
            usage()
        }
    }
}

fn usage() -> i32 {
    eprintln!("{HELP}");
    1
}

fn metric(args: &[String]) -> i32 {
    let Some(id) = positional(args, 0) else {
        return usage();
    };
    let Some(m) = metrics::find(id) else {
        eprintln!("unknown metric: {id} (see `blip-cli metrics`)");
        return 2;
    };
    let agg = ["--avg", "--min", "--max"].into_iter().find(|f| flag(args, f));
    let mut sampler = blip_platform::Sampler::new();
    sampler.sample();
    std::thread::sleep(Duration::from_millis(1000));
    let mut values = Vec::new();
    let secs: u64 = if agg.is_some() {
        opt(args, "--seconds").and_then(|v| v.parse().ok()).unwrap_or(10)
    } else {
        0
    };
    let snap = sampler.sample();
    // Pings run on their own cadence; give them a moment for ping metrics.
    let snap = if m.id.starts_with("net.ping") || m.id == "net.routerping" {
        std::thread::sleep(Duration::from_millis(2500));
        sampler.sample()
    } else {
        snap
    };
    if let Some(v) = metrics::value(m.id, &snap) {
        values.push(v);
    }
    let end = std::time::Instant::now() + Duration::from_secs(secs);
    while std::time::Instant::now() < end {
        std::thread::sleep(Duration::from_secs(1));
        if let Some(v) = metrics::value(m.id, &sampler.sample()) {
            values.push(v);
        }
    }
    if values.is_empty() {
        eprintln!("{} isn't available on this PC right now.", m.title);
        return 3;
    }
    let v = match agg {
        Some("--avg") => values.iter().sum::<f64>() / values.len() as f64,
        Some("--min") => values.iter().copied().fold(f64::MAX, f64::min),
        Some("--max") => values.iter().copied().fold(f64::MIN, f64::max),
        _ => values[0],
    };
    if flag(args, "--raw") {
        println!("{v}");
    } else {
        println!("{}", metrics::format_value(m.unit, v));
    }
    0
}

fn trace(args: &[String]) -> i32 {
    let Some(host) = positional(args, 0) else {
        return usage();
    };
    let passes: u32 = opt(args, "--passes").and_then(|v| v.parse().ok()).unwrap_or(3);
    let t = blip_platform::net::Traceroute::new();
    if let Err(e) = t.start(host, None) {
        eprintln!("{e}");
        return 2;
    }
    let deadline = std::time::Instant::now() + Duration::from_secs(30 * passes as u64 + 10);
    while t.snapshot().passes < passes && t.is_running() && std::time::Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(250));
    }
    t.stop();
    let snap = t.snapshot();
    if let Some(e) = snap.error {
        eprintln!("{e}");
        return 2;
    }
    if flag(args, "--json") {
        println!("{}", serde_json::to_string_pretty(&snap.hops).unwrap_or_default());
        return 0;
    }
    println!(
        "{:>3}  {:<40} {:>6} {:>8} {:>8} {:>8}",
        "#", "host", "loss", "avg", "best", "worst"
    );
    let f = |v: Option<f64>| v.map(|x| format!("{x:.1}")).unwrap_or_else(|| "—".into());
    for h in snap.hops {
        println!(
            "{:>3}  {:<40} {:>5.0}% {:>8} {:>8} {:>8}",
            h.hop,
            h.host,
            h.loss_pct,
            f(h.avg_ms),
            f(h.best_ms),
            f(h.worst_ms)
        );
    }
    0
}

fn speedtest(args: &[String], s: &Settings) -> i32 {
    let server = opt(args, "--server")
        .map(str::to_string)
        .unwrap_or_else(|| s.speed_test_open_speed_test_url.clone());
    let Some(base) = blip_core::speedtest::normalize_base(&server) else {
        eprintln!("No self-hosted OpenSpeedTest server set. Pass --server http://host:3000 (the public test runs from the Blip window).");
        return 2;
    };
    let tester = blip_core::speedtest::SpeedTester::new(
        std::sync::Arc::new(blip_platform::ping),
        Some(blip_core::paths::speed_history_file()),
    );
    eprintln!("Testing against {base}…");
    match tester.run_self_hosted_blocking(&base) {
        Ok(r) => {
            if flag(args, "--json") {
                println!("{}", serde_json::to_string_pretty(&r).unwrap_or_default());
            } else {
                println!("Download  {}", fmt::throughput(r.down_mbps));
                println!(
                    "Upload    {}",
                    r.up_mbps.map(fmt::throughput).unwrap_or_else(|| "—".into())
                );
                println!(
                    "Ping      {} idle, {} loaded",
                    fmt::ms(r.ping_ms),
                    fmt::ms(r.loaded_ping_ms)
                );
                println!(
                    "{}",
                    blip_core::grades::share_line(&blip_core::grades::evaluate(
                        r.down_mbps,
                        r.up_mbps,
                        r.ping_ms,
                        r.loaded_ping_ms
                    ))
                );
            }
            0
        }
        Err(e) => {
            eprintln!("{e}");
            2
        }
    }
}

/// Plain-text report: verdict, the numbers, then every finding worst first.
pub fn line_report_text(r: &blip_core::linetest::Report) -> String {
    use blip_core::linetest::{Category, Severity};
    let m = &r.measurements;
    let mut o = String::new();
    o += &format!("{}\n", r.verdict.title);
    o += &format!(
        "  {}:{}  target {}  {} streams\n\n",
        r.host,
        r.port,
        m.target.label(),
        r.streams
    );
    if let Some(l) = &m.link {
        let sp = l
            .speed_mbps
            .map(|s| fmt::throughput(s as f64))
            .unwrap_or_else(|| "unknown".into());
        let du = match l.full_duplex {
            Some(true) => "full duplex",
            Some(false) => "half duplex",
            None => "duplex unknown",
        };
        o += &format!("Link        {}  {sp}, {du}\n", l.interface);
    }
    if let Some(l) = &m.latency {
        o += &format!(
            "Latency     avg {}  p99 {}  jitter {}  loss {:.0}%\n",
            fmt::ms(l.avg_ms),
            fmt::ms(l.p99_ms),
            fmt::ms(l.jitter_ms),
            l.loss_pct()
        );
    }
    for (name, t) in [("Download", &m.down), ("Upload", &m.up)] {
        if let Some(t) = t {
            let rt = match (t.retransmits, t.retransmit_pct()) {
                (Some(n), Some(p)) => format!("{n} retransmits ({p:.3}%)"),
                _ => "retransmits not reported".into(),
            };
            o += &format!("{name:<11} {}  {rt}\n", fmt::throughput(t.mbps));
        }
    }
    for (name, u) in [("UDP down", &m.udp_down), ("UDP up", &m.udp_up)] {
        if let Some(u) = u {
            o += &format!(
                "{name:<11} loss {:.3}%  jitter {:.3} ms  at {}\n",
                u.loss_pct(),
                u.jitter_ms,
                fmt::throughput(u.offered_mbps)
            );
        }
    }
    o += "\n";
    for f in &r.verdict.findings {
        if f.category == Category::Info && f.severity == Severity::Pass {
            continue;
        }
        let tag = match f.severity {
            Severity::Fail => "FAIL",
            Severity::Warn => "WARN",
            Severity::Pass => "ok  ",
        };
        o += &format!("  [{tag}] {}\n", f.message);
    }
    o
}

fn line_test(args: &[String], s: &Settings) -> i32 {
    use blip_core::linetest::{self, Length, Overall, Target};
    let host = positional(args, 0)
        .map(str::to_string)
        .or_else(|| Some(s.line_test_host.clone()).filter(|h| !h.is_empty()));
    let Some(host) = host else {
        return usage();
    };
    let Some(target) = Target::parse(opt(args, "--target").unwrap_or(&s.line_test_target)) else {
        eprintln!("--target must be 1g, 2.5g, 5g or 10g");
        return 3;
    };
    let Some(length) = Length::parse(opt(args, "--duration").unwrap_or(&s.line_test_length)) else {
        eprintln!("--duration must be quick, sustained or a number of seconds (10 or more)");
        return 3;
    };
    let streams: u32 = match opt(args, "--streams") {
        Some(v) => match v.parse::<u32>() {
            Ok(n) if (1..=linetest::MAX_STREAMS).contains(&n) => n,
            _ => {
                eprintln!("--streams must be 1 to {}", linetest::MAX_STREAMS);
                return 3;
            }
        },
        None => s.line_test_streams.clamp(1, linetest::MAX_STREAMS),
    };
    let interfaces = blip_platform::snapshot_once(Duration::from_millis(10))
        .network
        .interfaces;
    let mut cfg = linetest::Config::new(&host, target, length, streams, interfaces);
    cfg.pinger = Some(std::sync::Arc::new(blip_platform::ping));
    if let Some(p) = opt(args, "--port") {
        match p.parse() {
            Ok(p) => cfg.port = p,
            Err(_) => {
                eprintln!("--port must be a port number");
                return 3;
            }
        }
    }
    if let Some(n) = opt(args, "--probes").and_then(|v| v.parse().ok()) {
        cfg.latency_probes = n;
    }
    let json = flag(args, "--json");
    if !json {
        eprintln!(
            "Qualifying {host} for {} ({} TCP, {} UDP per direction)…",
            target.label(),
            Length::tcp_secs(length),
            Length::udp_secs(length)
        );
    }
    let cancel = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
    let res = linetest::run(&cfg, &cancel, &mut |e| {
        if json {
            return;
        }
        if let linetest::Event::Phase(p) = e {
            let name = match p {
                linetest::Phase::Link => "Reading link…",
                linetest::Phase::Latency => "Measuring latency…",
                linetest::Phase::Download => "TCP download…",
                linetest::Phase::Upload => "TCP upload…",
                linetest::Phase::UdpUp => "UDP upload…",
                linetest::Phase::UdpDown => "UDP download…",
                _ => return,
            };
            eprintln!("  {name}");
        }
    });
    match res {
        Ok(r) => {
            if json {
                println!("{}", serde_json::to_string_pretty(&r).unwrap_or_default());
            } else {
                print!("{}", line_report_text(&r));
            }
            match r.verdict.overall {
                Overall::Pass => 0,
                Overall::Warn | Overall::HostLimited => 2,
                Overall::Fail => 1,
            }
        }
        Err(e) => {
            if json {
                println!("{}", serde_json::json!({ "error": e.to_string() }));
            } else {
                eprintln!("{e}");
            }
            3
        }
    }
}

fn disktest(args: &[String], s: &Settings) -> i32 {
    let size: u32 = opt(args, "--size")
        .and_then(|v| v.parse().ok())
        .unwrap_or(s.disk_speed_size);
    if ![128, 512, 1024].contains(&size) {
        eprintln!("--size must be 128, 512 or 1024");
        return 2;
    }
    let dir = opt(args, "--path")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let tester = blip_core::disktest::DiskTester::new(Some(blip_core::paths::disk_history_file()));
    eprintln!("Testing {} with {size} MB…", dir.display());
    match tester.run_blocking(size, &dir) {
        Ok(Some(r)) => {
            if flag(args, "--json") {
                println!("{}", serde_json::to_string_pretty(&r).unwrap_or_default());
            } else {
                println!("Write   {:.0} MB/s", r.write_mbps);
                println!("Read    {:.0} MB/s", r.read_mbps);
                if let Some(i) = r.random_read_iops {
                    println!("4K read {i:.0} IOPS");
                }
            }
            0
        }
        Ok(None) => 1,
        Err(e) => {
            eprintln!("{e}");
            2
        }
    }
}

fn bench(args: &[String]) -> i32 {
    let profile = if flag(args, "--quick") {
        Profile::Quick
    } else {
        Profile::Full
    };
    let snap = blip_platform::snapshot_once(Duration::from_millis(10));
    let model = if snap.system.model.is_empty() {
        snap.cpu.model.clone()
    } else {
        snap.system.model.clone()
    };
    let engine = BenchEngine::new(
        std::sync::Arc::new(blip_core::bench::engine::NullThermal),
        blip_platform::gpu_compute(),
        model,
        format!("{} {}", snap.system.os_name, snap.system.os_version),
        Some(blip_core::paths::bench_history_file()),
    );
    eprintln!(
        "Running Blip Bench ({})…",
        if profile == Profile::Full {
            "about 90 s"
        } else {
            "about 6 s"
        }
    );
    let Some(r) = engine.run_blocking(profile) else {
        eprintln!("The benchmark didn't finish.");
        return 2;
    };
    if flag(args, "--json") {
        println!("{}", serde_json::to_string_pretty(&r).unwrap_or_default());
        return 0;
    }
    println!("Blip Bench   {:.0}", r.composite);
    println!("Single-core  {:.0}", r.single_core.score);
    println!("All cores    {:.0}", r.multi_core.score);
    println!("Memory       {:.0}", r.memory.score);
    if let Some(g) = &r.gpu {
        println!("GPU          {:.0}", g.score);
    }
    if let Some(l) = r.throttle_percent_lost() {
        println!("Sustained    −{l}%");
    }
    0
}

fn awake(args: &[String]) -> i32 {
    let minutes: u64 = positional(args, 0).and_then(|v| v.parse().ok()).unwrap_or(0);
    let mut k = blip_platform::KeepAwake::new();
    k.engage(blip_platform::AwakeOptions {
        keep_display_on: flag(args, "--display"),
        ignore_lid: false,
        jiggle: false,
    });
    if let Some(e) = &k.last_error {
        eprintln!("{e}");
        return 2;
    }
    if minutes == 0 {
        eprintln!("Keeping this PC awake — press Ctrl+C to stop.");
        loop {
            std::thread::sleep(Duration::from_secs(3600));
        }
    }
    eprintln!("Keeping this PC awake for {minutes} min…");
    std::thread::sleep(Duration::from_secs(minutes * 60));
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn line_report_lists_verdict_numbers_and_findings() {
        use blip_core::linetest::*;
        let m = Measurements {
            target: Target::G10,
            link: Some(LinkInfo {
                interface: "Ethernet".into(),
                speed_mbps: Some(2500),
                full_duplex: Some(true),
                wifi: false,
                ..Default::default()
            }),
            down: Some(TcpResult {
                mbps: 2300.0,
                bytes: 1_000_000_000,
                streams: 4,
                retransmits: None,
                intervals: vec![2300.0; 10],
                ..Default::default()
            }),
            ..Default::default()
        };
        let verdict = evaluate(&m);
        let r = Report {
            host: "nas".into(),
            port: 5201,
            tcp_secs: 10,
            udp_secs: 5,
            streams: 4,
            measurements: m,
            verdict,
        };
        let text = line_report_text(&r);
        assert!(text.starts_with("Not qualified for 10G"), "{text}");
        assert!(text.contains("2.5 Gbit/s"), "{text}");
        assert!(text.contains("retransmits not reported"), "{text}");
        assert!(text.contains("[FAIL]"), "{text}");
    }

    #[test]
    fn line_test_argument_errors_exit_3() {
        let a = |v: &[&str]| -> Vec<String> { v.iter().map(|s| s.to_string()).collect() };
        let s = Settings::default();
        assert_eq!(line_test(&a(&["h", "--target", "40g"]), &s), 3);
        assert_eq!(line_test(&a(&["h", "--duration", "2"]), &s), 3);
        assert_eq!(line_test(&a(&["h", "--streams", "99"]), &s), 3);
        assert_eq!(line_test(&a(&["h", "--port", "x"]), &s), 3);
        assert_eq!(line_test(&a(&[]), &s), 1);
    }

    fn args(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| s.to_string()).collect()
    }

    /// A Pro entitlement that needs no license or Store.
    fn pro() -> blip_core::entitlement::Entitlement {
        struct Always;
        impl blip_core::entitlement::Provider for Always {
            fn grant(&self) -> Option<blip_core::entitlement::Source> {
                Some(blip_core::entitlement::Source::Suite)
            }
        }
        blip_core::entitlement::Entitlement::new(vec![Box::new(Always)])
    }

    #[test]
    fn every_command_is_locked_without_pro_and_never_crashes() {
        let none = blip_core::entitlement::Entitlement::none();
        // Every command word, with and without arguments, exits 2 before doing anything.
        for cmd in blip_core::entitlement::CLI_COMMANDS {
            for extra in [vec![], vec!["x"], vec!["x", "y"], vec!["--json"]] {
                let mut a = vec![*cmd];
                a.extend(extra);
                assert_eq!(run_with(args(&a), Settings::default(), &none), 2, "{a:?}");
            }
        }
        // The documented spot checks.
        for a in [
            vec!["set", "showCPU", "off"],
            vec!["trace", "1.1.1.1"],
            vec!["line-test", "nas"],
            vec!["awake", "5"],
            vec!["bench", "--quick"],
            vec!["get", "showCPU"],
            vec!["settings"],
            vec!["snapshot"],
            vec!["ping", "1.1.1.1"],
            vec!["metric", "cpu.usage"],
            vec!["speedtest"],
            vec!["disktest"],
        ] {
            assert_eq!(run_with(args(&a), Settings::default(), &none), 2, "{a:?}");
        }
    }

    #[test]
    fn gate_text_names_automation_and_the_command() {
        let none = blip_core::entitlement::Entitlement::none();
        for cmd in blip_core::entitlement::CLI_COMMANDS {
            let t = none.cli_gate(cmd).unwrap();
            assert!(
                t.contains(&format!("blip-cli {cmd}")) && t.contains("Blip Pro"),
                "{t}"
            );
        }
    }

    #[test]
    fn help_version_license_and_demo_stay_free() {
        let none = blip_core::entitlement::Entitlement::none();
        assert_eq!(run_with(args(&["help"]), Settings::default(), &none), 0);
        assert_eq!(run_with(args(&["--help"]), Settings::default(), &none), 0);
        assert_eq!(run_with(args(&["--version"]), Settings::default(), &none), 0);
        // `blip-cli` alone prints the help and exits 1 (usage), not the Pro message.
        assert_eq!(run_with(args(&[]), Settings::default(), &none), 1);
        assert_eq!(run_with(args(&["--demo"]), Settings::default(), &none), 1);
        assert!(none.cli_gate("license").is_none());
        // How this copy was installed is a diagnostic, and launch at login is free in the app too.
        assert_eq!(run_with(args(&["install-info"]), Settings::default(), &none), 0);
        assert_eq!(
            run_with(args(&["set", "showCPU", "off"]), Settings::default(), &none),
            2
        );
        // An unknown word is a usage error (exit 1), not a Pro message.
        assert_eq!(run_with(args(&["frobnicate"]), Settings::default(), &none), 1);
    }

    /// The live sources, as a Pro user runs them, on every platform the tests run on.
    #[test]
    fn live_sources_answer_with_pro() {
        let p = pro();
        for a in [
            vec!["metric", "cpu.usage"],
            vec!["metric", "memory.usage", "--raw"],
            vec!["snapshot", "--json"],
            vec!["ping", "127.0.0.1", "--count", "2"],
        ] {
            assert_eq!(run_with(args(&a), Settings::default(), &p), 0, "{a:?}");
        }
    }

    #[test]
    fn commands_run_with_pro() {
        let p = pro();
        for cmd in blip_core::entitlement::CLI_COMMANDS {
            assert!(p.cli_gate(cmd).is_none(), "{cmd}");
        }
        // The quick ones, for real: the gate is open and the commands behave as before.
        assert_eq!(run_with(args(&["get", "showCPU"]), Settings::default(), &p), 0);
        assert_eq!(run_with(args(&["get", "nope"]), Settings::default(), &p), 2);
        assert_eq!(run_with(args(&["settings"]), Settings::default(), &p), 0);
        assert_eq!(run_with(args(&["metrics"]), Settings::default(), &p), 0);
        assert_eq!(run_with(args(&["install-info"]), Settings::default(), &p), 0);
        // Missing arguments: usage (1), proving it got past the gate.
        for c in ["set", "trace", "ping", "metric", "line-test", "get"] {
            assert_eq!(run_with(args(&[c]), Settings::default(), &p), 1, "{c}");
        }
        assert_eq!(
            run_with(args(&["metric", "no.such.metric"]), Settings::default(), &p),
            2
        );
    }

    #[test]
    fn positional_skips_option_values() {
        let a: Vec<String> = ["metric", "--seconds", "5", "cpu.usage", "--avg"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        assert_eq!(positional(&a, 0), Some("metric"));
        assert_eq!(positional(&a, 1), Some("cpu.usage"));
        assert_eq!(opt(&a, "--seconds"), Some("5"));
    }
}
