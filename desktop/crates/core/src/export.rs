//! "Share a snapshot of all stats as one file" — the Markdown export the Mac and iPhone produce.

use crate::entitlement::{Entitlement, Feature, Locked};
use crate::fmt;
use crate::model::Snapshot;
use crate::speedtest::NetSpeedResult;

pub fn markdown(
    s: &Snapshot,
    speeds: &[NetSpeedResult],
    bench: Option<&crate::bench::BenchResult>,
) -> String {
    let mut o = String::new();
    let mut line = |k: &str, v: String| o.push_str(&format!("| {k} | {v} |\n"));
    let _ = &mut line;
    let mut out = format!(
        "# Blip snapshot — {}\n\n{} · {} {}\n\n",
        s.system.host_name, s.system.model, s.system.os_name, s.system.os_version
    );
    let mut table = |title: &str, rows: Vec<(&str, String)>| {
        out.push_str(&format!("## {title}\n\n| | |\n|---|---|\n"));
        for (k, v) in rows {
            out.push_str(&format!("| {k} | {v} |\n"));
        }
        out.push('\n');
    };
    table(
        "CPU",
        vec![
            ("Model", s.cpu.model.clone()),
            ("Usage", fmt::percent(s.cpu.total)),
            (
                "User / System",
                format!("{} / {}", fmt::percent(s.cpu.user), fmt::percent(s.cpu.system)),
            ),
            (
                "Cores",
                format!(
                    "{} physical, {} logical",
                    s.cpu.physical_cores, s.cpu.logical_cores
                ),
            ),
            (
                "Load",
                s.cpu
                    .load
                    .map(|l| format!("{:.2} {:.2} {:.2}", l[0], l[1], l[2]))
                    .unwrap_or_else(|| "—".into()),
            ),
        ],
    );
    table(
        "Memory",
        vec![
            (
                "Used",
                format!("{} of {}", fmt::bytes(s.memory.used), fmt::bytes(s.memory.total)),
            ),
            (
                "Committed",
                format!(
                    "{} of {}",
                    fmt::bytes(s.memory.committed),
                    fmt::bytes(s.memory.commit_limit)
                ),
            ),
            ("Cached", fmt::bytes(s.memory.cached)),
        ],
    );
    let mut disk_rows: Vec<(&str, String)> = Vec::new();
    for v in &s.disk.volumes {
        disk_rows.push((
            "Volume",
            format!(
                "{} {} — {} free of {}",
                v.mount,
                v.name,
                fmt::disk_bytes(v.free),
                fmt::disk_bytes(v.total)
            ),
        ));
    }
    for d in &s.disk.drives {
        let life = d
            .life_remaining()
            .map(|l| format!("{l}% life"))
            .unwrap_or_else(|| "life unknown".into());
        let temp = d.temperature_c.map(|t| format!(", {t}°C")).unwrap_or_default();
        disk_rows.push(("Drive", format!("{} — {life}{temp}", d.name)));
    }
    table("Disk", disk_rows);
    let mut net = vec![
        (
            "Down / Up",
            format!(
                "{} / {}",
                fmt::speed(s.network.down_bps),
                fmt::speed(s.network.up_bps)
            ),
        ),
        ("WAN ping", fmt::ms(s.network.ping_ms)),
        ("Router ping", fmt::ms(s.network.router_ping_ms)),
    ];
    if let Some(i) = s.network.primary_interface() {
        net.push(("Interface", i.name.clone()));
    }
    table("Network", net);
    if s.gpu.available {
        table(
            "GPU",
            vec![
                ("Name", s.gpu.name.clone()),
                ("Usage", fmt::percent(s.gpu.utilization)),
            ],
        );
    }
    if s.battery.present {
        table(
            "Battery",
            vec![
                ("Charge", fmt::percent(s.battery.level)),
                (
                    "Health",
                    s.battery
                        .health_pct
                        .map(fmt::percent)
                        .unwrap_or_else(|| "—".into()),
                ),
                (
                    "Cycles",
                    s.battery
                        .cycle_count
                        .map(|c| c.to_string())
                        .unwrap_or_else(|| "—".into()),
                ),
            ],
        );
    }
    if let Some(b) = bench {
        table(
            "Blip Bench",
            vec![
                ("Score", format!("{:.0}", b.composite)),
                ("Single-core", format!("{:.0}", b.single_core.score)),
                ("All cores", format!("{:.0}", b.multi_core.score)),
            ],
        );
    }
    if !speeds.is_empty() {
        out.push_str("## Speed tests\n\n| Down | Up | Ping |\n|---|---|---|\n");
        for r in speeds.iter().rev().take(5) {
            out.push_str(&format!(
                "| {} | {} | {} |\n",
                fmt::throughput(r.down_mbps),
                r.up_mbps.map(fmt::throughput).unwrap_or_else(|| "—".into()),
                fmt::ms(r.ping_ms)
            ));
        }
        out.push('\n');
    }
    out.push_str(&format!(
        "Uptime {} · generated by Blip\n",
        fmt::uptime(s.system.uptime_secs)
    ));
    out
}

/// The snapshot saved as a file, with the saved speed-test history: Blip Pro's history export.
/// (`markdown` itself stays free for `blip-cli snapshot --md`, which only prints.)
pub fn markdown_file(
    ent: &Entitlement,
    s: &Snapshot,
    speeds: &[NetSpeedResult],
    bench: Option<&crate::bench::BenchResult>,
) -> Result<String, Locked> {
    if !ent.allows(Feature::HistoryExport) {
        return Err(Locked(Feature::HistoryExport));
    }
    Ok(markdown(s, speeds, bench))
}
