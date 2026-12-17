//! Line Test: qualify an Ethernet run against an iperf3 server, speed-test style — one big Start,
//! live gauges (download, then upload), a per-second graph, then a result with a shareable card.
//! The measuring is `blip_core::linetest`; the card is `crate::linecard`.

use std::time::Instant;

use eframe::egui::{self, epaint::PathStroke, Color32, FontId, Pos2, RichText, Shape, Stroke, Vec2};

use blip_core::linetest::card::{self, ShareCard};
use blip_core::linetest::{Category, Config, Length, LineState, Phase, Severity, Target, MAX_STREAMS};
use blip_core::{fmt, t, tf, Icon};

use super::{divider, Ctx};
use crate::linecard::{self, overall_color, split_rate, title_text, DOWN, UP};
use crate::sections::Section;
use crate::theme::{self, secondary};
use crate::widgets;

fn phase_label(p: Phase) -> String {
    match p {
        Phase::Link => t("Reading the link…"),
        Phase::Latency => t("Measuring latency…"),
        Phase::Download => t("TCP download"),
        Phase::Upload => t("TCP upload"),
        Phase::UdpUp => t("UDP upload"),
        Phase::UdpDown => t("UDP download"),
        Phase::Idle | Phase::Done => String::new(),
    }
}

/// Mean of a finished phase's per-second samples, ignoring the 2 s ramp when there is room.
fn steady_mean(v: &[f64]) -> Option<f64> {
    let s = if v.len() > 4 { &v[2..] } else { v };
    (!s.is_empty()).then(|| s.iter().sum::<f64>() / s.len() as f64)
}

/// What a gauge shows while running: live for the active phase, the phase's mean once it is done.
fn gauge_value(st: &LineState, phase: Phase) -> Option<f64> {
    if st.phase == phase {
        return Some(st.live_mbps);
    }
    st.past
        .iter()
        .find(|(p, _)| *p == phase)
        .and_then(|(_, v)| steady_mean(v))
}

/// The per-second series of the run so far: download, then upload.
fn run_series(st: &LineState) -> Vec<f64> {
    let mut v: Vec<f64> = st
        .past
        .iter()
        .filter(|(p, _)| matches!(p, Phase::Download | Phase::Upload))
        .flat_map(|(_, c)| c.iter().copied())
        .collect();
    if matches!(st.phase, Phase::Download | Phase::Upload) {
        v.extend(&st.curve);
    }
    v
}

/// A 240° dial. `frac` is 0..=1 of the target's line rate.
fn gauge(
    ui: &mut egui::Ui,
    size: Vec2,
    frac: f32,
    value: Option<f64>,
    caption: &str,
    color: Color32,
    active: bool,
) {
    let (rect, _) = ui.allocate_exact_size(size, egui::Sense::hover());
    let p = ui.painter();
    let center = Pos2::new(rect.center().x, rect.top() + size.x * 0.5);
    let r = size.x * 0.5 - 8.0;
    let arc = |from: f32, to: f32| -> Vec<Pos2> {
        let n = 56;
        (0..=n)
            .map(|i| {
                let a = (150.0 + 240.0 * (from + (to - from) * i as f32 / n as f32)).to_radians();
                center + Vec2::new(a.cos(), a.sin()) * r
            })
            .collect()
    };
    let track = Color32::from_gray(128).gamma_multiply(0.22);
    p.add(Shape::line(arc(0.0, 1.0), PathStroke::new(7.0, track)));
    if frac > 0.002 {
        let c = if active { color } else { color.gamma_multiply(0.75) };
        p.add(Shape::line(
            arc(0.0, frac.clamp(0.0, 1.0)),
            PathStroke::new(7.0, c),
        ));
    }
    let (num, unit) = match value {
        Some(m) if m > 0.0 || active => {
            let (n, u) = split_rate(m);
            (n, u.to_string())
        }
        _ => ("—".to_string(), String::new()),
    };
    p.text(
        center + Vec2::new(0.0, -2.0),
        egui::Align2::CENTER_CENTER,
        num,
        theme::bold(21.0),
        ui.visuals().strong_text_color(),
    );
    p.text(
        center + Vec2::new(0.0, 16.0),
        egui::Align2::CENTER_CENTER,
        unit,
        FontId::proportional(10.0),
        secondary(ui),
    );
    p.text(
        Pos2::new(center.x, center.y + r * 0.78),
        egui::Align2::CENTER_CENTER,
        caption,
        theme::bold(11.5),
        if active { color } else { secondary(ui) },
    );
}

pub fn show(ui: &mut egui::Ui, c: &mut Ctx) {
    let color = c.color(Section::Network);
    let mut open = c.settings.line_test_expanded;
    if widgets::disclosure(ui, Icon::Ethernet, color, &t("Cable Speed Test"), &mut open) {
        c.app.update_settings(|s| s.line_test_expanded = open);
    }
    if !open {
        return;
    }
    if !c.app.pro.allows(blip_core::entitlement::Feature::CableSpeedTest) {
        crate::pro_ui::locked_block(ui, blip_core::entitlement::Feature::CableSpeedTest);
        return;
    }
    let st = c.app.line.state();
    let running = st.phase.is_running();
    let target = Target::parse(&c.settings.line_test_target).unwrap_or_default();
    let length = Length::parse(&c.settings.line_test_length).unwrap_or_default();

    if running {
        running_view(ui, c, &st, target, length);
    } else {
        setup_view(ui, c, target, length, st.report.is_some());
    }
    if let Some(e) = &st.error {
        ui.label(RichText::new(e).size(10.5).color(theme::RED));
    }
    if !running {
        if let Some(r) = &st.report {
            result_view(ui, c, r);
        }
    }
}

fn setup_view(ui: &mut egui::Ui, c: &mut Ctx, target: Target, length: Length, has_result: bool) {
    ui.label(
        RichText::new(t(
            "Checks an Ethernet run against an iperf3 server on your network (iperf3 -s).",
        ))
        .size(10.0)
        .color(theme::tertiary(ui)),
    );
    // The server: remembered, editable, with the recent ones one tap away.
    let id = ui.make_persistent_id("line_test_host");
    let mut host: String = ui
        .data_mut(|d| d.get_temp(id))
        .unwrap_or_else(|| c.settings.line_test_host.clone());
    let r = ui.add(
        egui::TextEdit::singleline(&mut host)
            .hint_text(t("iperf3 server address"))
            .desired_width(c.width - 24.0),
    );
    ui.data_mut(|d| d.insert_temp(id, host.clone()));
    if r.lost_focus() {
        let h = host.trim().to_string();
        c.app.update_settings(|s| s.line_test_host = h);
    }
    let recent: Vec<String> = c
        .settings
        .line_test_recent
        .iter()
        .filter(|h| !h.eq_ignore_ascii_case(host.trim()))
        .cloned()
        .collect();
    if !recent.is_empty() {
        ui.horizontal_wrapped(|ui| {
            ui.label(RichText::new(t("Recent")).size(10.0).color(theme::tertiary(ui)));
            for h in recent {
                if ui.small_button(RichText::new(&h).size(10.5)).clicked() {
                    ui.data_mut(|d| d.insert_temp(id, h.clone()));
                    c.app.update_settings(|s| s.line_test_host = h);
                }
            }
        });
    }

    ui.add_space(4.0);
    if host.trim().is_empty() {
        ui.label(
            RichText::new(t("Enter your iperf3 server's address to begin."))
                .size(10.5)
                .color(secondary(ui)),
        );
    } else {
        let label = if has_result { t("Run again") } else { t("Go") };
        let btn = egui::Button::new(RichText::new(label).font(theme::bold(16.0)).color(Color32::WHITE))
            .fill(theme::BLUE)
            .corner_radius(10.0)
            .min_size(Vec2::new(c.width - 24.0, 44.0));
        if ui.add(btn).clicked() {
            let streams = c.settings.line_test_streams.clamp(1, MAX_STREAMS);
            let mut cfg = Config::new(&host, target, length, streams, c.snap.network.interfaces.clone());
            cfg.pinger = Some(std::sync::Arc::new(blip_platform::ping));
            let h = host.trim().to_string();
            c.app.update_settings(|s| {
                s.line_test_host = h.clone();
                card::remember_server(&mut s.line_test_recent, &h);
            });
            c.app.start_line_test(cfg);
            ui.ctx().request_repaint();
        }
    }

    // Advanced: target, length, streams.
    let mut adv = c.settings.line_test_advanced;
    if widgets::disclosure(ui, Icon::Settings, secondary(ui), &t("Options"), &mut adv) {
        c.app.update_settings(|s| s.line_test_advanced = adv);
    }
    if adv {
        egui::Grid::new("line_adv")
            .num_columns(2)
            .spacing([10.0, 4.0])
            .show(ui, |ui| {
                egui::ComboBox::new("line_target", t("Target speed"))
                    .selected_text(target.label())
                    .width(90.0)
                    .show_ui(ui, |ui| {
                        for tg in Target::ALL {
                            if ui.selectable_label(tg == target, tg.label()).clicked() {
                                c.app.update_settings(|s| {
                                    s.line_test_target = tg.label().to_ascii_lowercase()
                                });
                            }
                        }
                    });
                ui.end_row();
                egui::ComboBox::new("line_length", t("Length"))
                    .selected_text(if length == Length::Sustained {
                        t("Sustained")
                    } else {
                        t("Quick")
                    })
                    .width(90.0)
                    .show_ui(ui, |ui| {
                        for (l, label) in [(Length::Quick, t("Quick")), (Length::Sustained, t("Sustained"))] {
                            if ui.selectable_label(length == l, label).clicked() {
                                c.app.update_settings(|s| s.line_test_length = l.label());
                            }
                        }
                    });
                ui.end_row();
                let mut streams = c.settings.line_test_streams.clamp(1, MAX_STREAMS);
                if ui
                    .add(
                        egui::DragValue::new(&mut streams)
                            .range(1..=MAX_STREAMS)
                            .suffix(" ×"),
                    )
                    .changed()
                {
                    c.app.update_settings(|s| s.line_test_streams = streams);
                }
                ui.label(
                    RichText::new(t("Parallel streams"))
                        .size(11.0)
                        .color(secondary(ui)),
                );
                ui.end_row();
            });
    }
}

fn running_view(ui: &mut egui::Ui, c: &mut Ctx, st: &LineState, target: Target, length: Length) {
    ui.ctx()
        .request_repaint_after(std::time::Duration::from_millis(33));
    // Seconds into this phase, for the progress bar.
    let pid = ui.make_persistent_id("line_phase_start");
    let (last, since): (Phase, Instant) = ui
        .data_mut(|d| d.get_temp(pid))
        .unwrap_or((Phase::Idle, Instant::now()));
    let since = if last != st.phase { Instant::now() } else { since };
    ui.data_mut(|d| d.insert_temp(pid, (st.phase, since)));
    let frac = card::progress(st.phase, since.elapsed().as_secs_f64(), length);

    // Two dials: download, then upload.
    let gw = (c.width - 24.0) / 2.0;
    ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = 0.0;
        for (phase, caption, col) in [
            (Phase::Download, t("Download"), DOWN),
            (Phase::Upload, t("Upload"), UP),
        ] {
            let v = gauge_value(st, phase);
            let aid = ui.make_persistent_id(("line_gauge", caption.as_str()));
            let want = v
                .map(|m| card::fraction_of_target(m, target) as f32)
                .unwrap_or(0.0);
            let shown = ui.ctx().animate_value_with_time(aid, want, 0.35);
            gauge(
                ui,
                Vec2::new(gw, gw * 0.98),
                shown,
                v,
                &caption,
                col,
                st.phase == phase,
            );
        }
    });

    ui.horizontal(|ui| {
        ui.spinner();
        ui.label(
            RichText::new(phase_label(st.phase))
                .size(11.5)
                .color(secondary(ui)),
        );
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button(t("Stop")).clicked() {
                c.app.line.cancel();
            }
            ui.label(RichText::new(format!("{:.0}%", frac * 100.0)).font(FontId::monospace(11.5)));
        });
    });
    widgets::progress(ui, c.width - 24.0, frac, theme::BLUE);
    ui.add_space(4.0);
    let series = run_series(st);
    if series.len() >= 2 {
        let max = series.iter().copied().fold(1.0, f64::max);
        let col = if matches!(st.phase, Phase::Upload) || st.past.iter().any(|(p, _)| *p == Phase::Upload) {
            UP
        } else {
            DOWN
        };
        widgets::sparkline(ui, Vec2::new(c.width - 24.0, 52.0), &series, Some(max), col);
    } else {
        ui.allocate_space(Vec2::new(c.width - 24.0, 52.0));
    }
}

fn result_view(ui: &mut egui::Ui, c: &mut Ctx, r: &blip_core::linetest::Report) {
    let v = &r.verdict;
    let m = &r.measurements;
    let col = overall_color(v.overall);
    ui.add_space(6.0);
    egui::Frame::group(ui.style()).show(ui, |ui| {
        ui.set_width(c.width - 28.0);
        // Verdict header.
        ui.horizontal(|ui| {
            let (dot, _) = ui.allocate_exact_size(Vec2::splat(14.0), egui::Sense::hover());
            ui.painter().circle_filled(dot.center(), 6.0, col);
            ui.label(
                RichText::new(title_text(v.overall, m.target))
                    .font(theme::bold(15.5))
                    .color(col),
            );
        });
        ui.label(
            RichText::new(tf("Target %@", &[&fmt::throughput(m.target.mbps())]))
                .size(10.5)
                .color(secondary(ui)),
        );
        ui.add_space(6.0);

        // Big figures, each against the target's line rate.
        for (cap, res, accent) in [(t("Download"), &m.down, DOWN), (t("Upload"), &m.up, UP)] {
            let Some(x) = res else { continue };
            ui.label(RichText::new(cap).size(10.5).color(secondary(ui)));
            ui.horizontal(|ui| {
                let (num, unit) = split_rate(x.mbps);
                ui.label(RichText::new(num).font(theme::bold(30.0)).color(accent));
                ui.label(RichText::new(unit).size(12.0).color(secondary(ui)));
            });
            widgets::progress(
                ui,
                c.width - 40.0,
                card::fraction_of_target(x.mbps, m.target),
                accent,
            );
            let pct = (card::fraction_of_target(x.mbps, m.target) * 100.0).round() as i64;
            ui.label(
                RichText::new(tf("%lld%% of %@", &[&pct, &fmt::throughput(m.target.mbps())]))
                    .size(10.0)
                    .color(theme::tertiary(ui)),
            );
            ui.add_space(3.0);
        }

        // Link badge.
        if let Some(l) = &m.link {
            let ok =
                l.speed_mbps.is_some_and(|s| s as f64 >= m.target.mbps()) && l.full_duplex != Some(false);
            let speed = l
                .speed_mbps
                .map(|s| fmt::throughput(s as f64))
                .unwrap_or_else(|| t("Link speed unknown"));
            let text = match l.full_duplex {
                Some(true) => format!("{} · {speed} · {}", t("Link"), t("Full duplex")),
                Some(false) => format!("{} · {speed} · {}", t("Link"), t("Half duplex")),
                None => format!("{} · {speed}", t("Link")),
            };
            let bc = if l.speed_mbps.is_none() {
                secondary(ui)
            } else if ok {
                theme::GREEN
            } else {
                theme::RED
            };
            widgets::badge(ui, &text, bc);
            ui.add_space(4.0);
        }

        // Latency / jitter / loss tiles.
        let card = share_card(c, r);
        let tiles = [
            (t("Latency"), fmt::ms(card.latency_ms)),
            (t("Jitter"), fmt::ms(card.jitter_ms)),
            (
                t("Loss"),
                card.loss_pct
                    .map(|v| format!("{v:.2}%"))
                    .unwrap_or_else(|| "—".into()),
            ),
        ];
        let tw = (c.width - 40.0 - 12.0) / 3.0;
        ui.horizontal(|ui| {
            ui.spacing_mut().item_spacing.x = 6.0;
            for (cap, val) in tiles {
                let (rect, _) = ui.allocate_exact_size(Vec2::new(tw, 40.0), egui::Sense::hover());
                ui.painter()
                    .rect_filled(rect, 6.0, Color32::from_gray(128).gamma_multiply(0.14));
                ui.painter().text(
                    rect.min + Vec2::new(7.0, 6.0),
                    egui::Align2::LEFT_TOP,
                    cap,
                    FontId::proportional(9.5),
                    secondary(ui),
                );
                ui.painter().text(
                    rect.min + Vec2::new(7.0, 20.0),
                    egui::Align2::LEFT_TOP,
                    val,
                    theme::bold(12.5),
                    ui.visuals().strong_text_color(),
                );
            }
        });
        ui.add_space(4.0);

        // Reasons, worst first.
        for f in v
            .findings
            .iter()
            .filter(|f| f.severity != Severity::Pass || f.category == Category::Info)
        {
            // A host or server limit is not the cable's fault: never paint it red (the overall
            // verdict reads "host-limited", not "fail").
            let dot = match f.severity {
                Severity::Fail if matches!(f.category, Category::Host | Category::Server) => theme::MARGINAL,
                Severity::Fail => theme::RED,
                Severity::Warn => theme::MARGINAL,
                Severity::Pass => secondary(ui),
            };
            ui.horizontal_top(|ui| {
                // Painted, not the "●" glyph: egui panics on a glyph missing from the fonts it
                // has (a Linux box with no system fonts has no U+25CF).
                let (rect, _) = ui.allocate_exact_size(egui::vec2(10.0, 14.0), egui::Sense::hover());
                ui.painter().circle_filled(rect.center(), 3.5, dot);
                ui.add(egui::Label::new(RichText::new(f.localized()).size(10.5)).wrap());
            });
        }
    });
    share_view(ui, c, r);
}

/// Where the "Share result" disclosure keeps its state.
pub fn share_open_id() -> egui::Id {
    egui::Id::NULL.with("line_share_open")
}

fn share_card(c: &Ctx, r: &blip_core::linetest::Report) -> ShareCard {
    let date = chrono::Local::now().format("%b %-d, %Y").to_string();
    ShareCard::from_report(r, &date, &c.settings.line_test_label)
}

fn share_view(ui: &mut egui::Ui, c: &mut Ctx, r: &blip_core::linetest::Report) {
    let sid = share_open_id();
    let mut open: bool = ui.data_mut(|d| d.get_temp(sid)).unwrap_or(false);
    if widgets::disclosure(ui, Icon::Share, secondary(ui), &t("Share result"), &mut open) {
        ui.data_mut(|d| d.insert_temp(sid, open));
    }
    if !open {
        return;
    }
    let card = share_card(c, r);
    let w = c.width - 24.0;
    let (rect, _) = ui.allocate_exact_size(
        Vec2::new(w, w * linecard::CARD_H / linecard::CARD_W),
        egui::Sense::hover(),
    );
    linecard::paint_card(ui.painter(), rect, &card);
    ui.painter().rect_stroke(
        rect,
        22.0 * w / linecard::CARD_W,
        Stroke::new(0.5, Color32::from_gray(90)),
        egui::StrokeKind::Outside,
    );

    ui.label(
        RichText::new(t(
            "The card shows no addresses or names; only the label below, if you add one.",
        ))
        .size(10.0)
        .color(theme::tertiary(ui)),
    );
    let lid = ui.make_persistent_id("line_label");
    let mut label: String = ui
        .data_mut(|d| d.get_temp(lid))
        .unwrap_or_else(|| c.settings.line_test_label.clone());
    let lr = ui.add(
        egui::TextEdit::singleline(&mut label)
            .hint_text(t("Label (optional)"))
            .char_limit(card::LABEL_MAX_CHARS)
            .desired_width(w),
    );
    ui.data_mut(|d| d.insert_temp(lid, label.clone()));
    if lr.lost_focus() {
        let l = card::clean_label(&label);
        c.app.update_settings(|s| s.line_test_label = l);
    }
    ui.horizontal_wrapped(|ui| {
        if ui.button(t("Save PNG")).clicked() {
            let mut card = card.clone();
            card.label = card::clean_label(&label);
            let bytes = linecard::png(&card);
            if let Some(path) = crate::shell::save_png(&bytes, "Blip Line Test") {
                c.actions.push(super::Action::Toast(tf("Saved to %@", &[&path])));
            }
        }
        if ui.button(t("Copy image")).clicked() {
            let mut card = card.clone();
            card.label = card::clean_label(&label);
            ui.ctx().copy_image(linecard::render(&card, 2.0));
            c.actions.push(super::Action::Toast(t("Copied")));
        }
        if ui.button(t("Copy report")).clicked() {
            ui.ctx().copy_text(crate::cli::line_report_text(r));
            c.actions.push(super::Action::Toast(t("Copied")));
        }
    });
    divider(ui);
}
