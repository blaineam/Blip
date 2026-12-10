//! Offscreen renders of the popover and every panel (wgpu, no window). Writes PNGs to
//! `$BLIP_SHOTS_DIR` when set; always checks that nothing panics while drawing.

use eframe::egui;
use egui_kittest::Harness;

use crate::panels::{self, GeoCache};
use crate::sections::ALL;
use crate::state::Shared;
use crate::widgets::IconCache;

fn save(h: &mut Harness, name: &str) {
    let Ok(dir) = std::env::var("BLIP_SHOTS_DIR") else {
        return;
    };
    if let Ok(img) = h.render() {
        let _ = std::fs::create_dir_all(&dir);
        img.save(format!("{dir}/{name}.png")).expect("save png");
    }
}

/// Pixels per point: 2 for the tests; the Store screenshots ask for more.
fn scale() -> f32 {
    std::env::var("BLIP_SHOTS_SCALE")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(2.0)
}

fn setup(ctx: &egui::Context, dark: bool) {
    crate::theme::install_fonts(ctx);
    crate::theme::install_styles(ctx);
    ctx.set_theme(if dark {
        egui::Theme::Dark
    } else {
        egui::Theme::Light
    });
}

#[test]
fn render_popover_and_panels() {
    let app = Shared::new();
    if let Ok(lang) = std::env::var("BLIP_SHOTS_LANG") {
        blip_core::i18n::set_language(&lang);
    }
    {
        let mut live = app.live.write().unwrap();
        live.snapshot = crate::demo::snapshot();
        live.history = crate::demo::histories();
        live.samples = 60;
    }
    for dark in [true, false] {
        let suffix = if dark { "dark" } else { "light" };
        let snap = app.snapshot();
        let settings = app.settings();
        let a = app.clone();
        let mut h = Harness::builder()
            .with_size(egui::vec2(260.0, 460.0))
            .with_pixels_per_point(scale())
            .build_ui(move |ui| {
                setup(ui.ctx(), dark);
                egui::Frame::new()
                    .fill(ui.visuals().panel_fill)
                    .inner_margin(egui::Margin::symmetric(0, 6))
                    .show(ui, |ui| {
                        ui.set_width(260.0);
                        crate::popover::show(
                            ui,
                            &a,
                            &snap,
                            &settings,
                            Some(crate::sections::Section::Cpu),
                            &mut |_, _| {},
                        );
                    });
            });
        eprintln!("render popover ({suffix})");
        h.run();
        save(&mut h, &format!("popover-{suffix}"));

        for sec in ALL {
            eprintln!("render panel {} ({suffix})", sec.key());
            let a = app.clone();
            let mut icons = IconCache::default();
            let mut geo = GeoCache::default();
            let mut h = Harness::builder()
                .with_size(egui::vec2(324.0, 900.0))
                .with_pixels_per_point(scale())
                .build_ui(move |ui| {
                    setup(ui.ctx(), dark);
                    let snap = a.snapshot();
                    let hist = a.live.read().unwrap().history.clone();
                    let settings = a.settings();
                    let mut actions = Vec::new();
                    egui::Frame::new()
                        .fill(ui.visuals().panel_fill)
                        .inner_margin(12.0)
                        .show(ui, |ui| {
                            let mut c = panels::Ctx {
                                app: &a,
                                snap: &snap,
                                hist: &hist,
                                settings: &settings,
                                icons: &mut icons,
                                geo: &mut geo,
                                actions: &mut actions,
                                width: panels::WIDTH,
                                detached: false,
                            };
                            panels::show(ui, sec, &mut c);
                        });
                });
            h.run();
            save(&mut h, &format!("panel-{}-{suffix}", sec.key()));
        }
    }
}

/// The Line Test section in its three looks: ready, mid-run, finished (with the share card open).
#[test]
fn render_line_test_states() {
    use blip_core::linetest::verdict::*;
    use blip_core::linetest::{LineState, Phase, Report, Target};

    let tcp = |mbps: f64| TcpResult {
        mbps,
        bytes: 11_000_000_000,
        streams: 4,
        retransmits: Some(0),
        intervals: (0..10).map(|i| mbps * (0.9 + 0.01 * i as f64)).collect(),
        client_cpu_pct: None,
        server_cpu_pct: None,
    };
    let m = Measurements {
        target: Target::G10,
        link: Some(LinkInfo {
            interface: "Ethernet".into(),
            speed_mbps: Some(10_000),
            full_duplex: Some(true),
            ..Default::default()
        }),
        latency: Some(LatencyResult::from_samples(&[Some(0.4), Some(0.5), Some(0.45)])),
        down: Some(tcp(9410.0)),
        up: Some(tcp(2300.0)),
        udp_down: None,
        udp_up: None,
        notes: vec![],
        note_tpls: vec![],
    };
    let verdict = evaluate(&m);
    let report = Report {
        host: "10.0.0.10".into(),
        port: 5201,
        tcp_secs: 10,
        udp_secs: 5,
        streams: 4,
        measurements: m,
        verdict,
    };
    let running = LineState {
        phase: Phase::Upload,
        live_mbps: 6200.0,
        curve: vec![1500.0, 4200.0, 5900.0, 6200.0],
        past: vec![(
            Phase::Download,
            (0..10).map(|i| 9000.0 + i as f64 * 40.0).collect(),
        )],
        ..Default::default()
    };
    let done = LineState {
        phase: Phase::Done,
        report: Some(report),
        ..Default::default()
    };
    for (name, state) in [
        ("ready", LineState::default()),
        ("running", running),
        ("result", done),
    ] {
        for dark in [true, false] {
            let suffix = if dark { "dark" } else { "light" };
            let app = Shared::new();
            if let Ok(lang) = std::env::var("BLIP_SHOTS_LANG") {
                blip_core::i18n::set_language(&lang);
            }
            app.line.preview(state.clone());
            {
                let mut live = app.live.write().unwrap();
                live.snapshot = crate::demo::snapshot();
            }
            let mut settings = app.settings();
            settings.line_test_host = "10.0.0.10".into();
            settings.line_test_recent = vec!["nas.local".into(), "192.168.1.5".into()];
            settings.line_test_advanced = name == "ready";
            settings.line_test_expanded = true;
            let a = app.clone();
            let mut icons = IconCache::default();
            let mut geo = GeoCache::default();
            let mut h = Harness::builder()
                .with_size(egui::vec2(324.0, if name == "result" { 1500.0 } else { 520.0 }))
                .with_pixels_per_point(scale())
                .build_ui(move |ui| {
                    setup(ui.ctx(), dark);
                    // The share card is shown from the first frame in this render.
                    let id = crate::panels::share_open_id();
                    ui.data_mut(|d| d.insert_temp(id, true));
                    let snap = a.snapshot();
                    let hist = a.live.read().unwrap().history.clone();
                    let mut actions = Vec::new();
                    egui::Frame::new()
                        .fill(ui.visuals().panel_fill)
                        .inner_margin(12.0)
                        .show(ui, |ui| {
                            let mut c = panels::Ctx {
                                app: &a,
                                snap: &snap,
                                hist: &hist,
                                settings: &settings,
                                icons: &mut icons,
                                geo: &mut geo,
                                actions: &mut actions,
                                width: panels::WIDTH,
                                detached: false,
                            };
                            panels::show_line_test(ui, &mut c);
                        });
                });
            // The running view animates forever, so step a fixed number of frames.
            h.run_steps(if name == "running" { 8 } else { 4 });
            save(&mut h, &format!("line-test-{name}-{suffix}"));
        }
    }
}
