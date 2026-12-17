//! The Line Test's share card: drawn with egui (so it is what the preview shows) and rasterized
//! on the CPU into a PNG — no window or GPU involved, so Save PNG / Copy image work from the tray
//! popover and the render tests run headless.
//!
//! What goes on the card is decided by `blip_core::linetest::card::ShareCard`, which has no field
//! for an address, hostname or MAC.

use std::collections::HashMap;

use eframe::egui::{
    self, epaint::PathStroke, Align2, Color32, FontId, Painter, Pos2, Rect, Shape, Stroke, TextureId, Vec2,
};

use blip_core::linetest::card::ShareCard;
use blip_core::linetest::Overall;
use blip_core::{fmt, t};

use crate::theme;

/// Design size in points; the preview scales it to fit, the PNG renders it at 3x.
pub const CARD_W: f32 = 360.0;
pub const CARD_H: f32 = 440.0;
const PNG_SCALE: f32 = 3.0;

const BG: Color32 = Color32::from_rgb(0x12, 0x14, 0x1A);
const TEXT: Color32 = Color32::from_rgb(0xF2, 0xF4, 0xF8);
const DIM: Color32 = Color32::from_rgb(0x9A, 0xA1, 0xB0);
pub const DOWN: Color32 = theme::BLUE;
pub const UP: Color32 = theme::MINT;

pub fn overall_color(o: Overall) -> Color32 {
    match o {
        Overall::Pass => theme::GREEN,
        Overall::HostLimited => theme::BLUE,
        Overall::Warn => theme::MARGINAL,
        Overall::Fail => theme::RED,
    }
}

/// The verdict title in the user's language (the core's titles are English).
pub fn title_text(overall: Overall, target: blip_core::linetest::Target) -> String {
    let tg = target.label();
    match overall {
        Overall::Pass => blip_core::tf("Qualified for %@", &[&tg]),
        Overall::Fail => blip_core::tf("Not qualified for %@", &[&tg]),
        Overall::Warn => t("Marginal"),
        Overall::HostLimited => t("Line clean, host-limited"),
    }
}

/// "9.41" and "Gbps" for a big figure.
pub fn split_rate(mbps: f64) -> (String, &'static str) {
    if mbps >= 1000.0 {
        (format!("{:.2}", mbps / 1000.0), "Gbps")
    } else {
        (format!("{mbps:.0}"), "Mbps")
    }
}

fn dash_or(v: Option<f64>, f: impl Fn(f64) -> String) -> String {
    v.map(f).unwrap_or_else(|| "—".into())
}

/// Paints the card into `rect` (scaled from the 360x440 design).
pub fn paint_card(p: &Painter, rect: Rect, card: &ShareCard) {
    let k = rect.width() / CARD_W;
    let at = |x: f32, y: f32| rect.min + Vec2::new(x * k, y * k);
    let font = |size: f32| FontId::proportional(size * k);
    let bold = |size: f32| theme::bold(size * k);
    let col = overall_color(card.overall);

    p.rect_filled(rect, 22.0 * k, BG);
    p.rect_stroke(
        rect,
        22.0 * k,
        Stroke::new(1.0, Color32::from_white_alpha(20)),
        egui::StrokeKind::Inside,
    );

    // Verdict + target.
    p.circle_filled(at(34.0, 40.0), 7.0 * k, col);
    p.text(
        at(50.0, 26.0),
        Align2::LEFT_TOP,
        title_text(card.overall, card.target),
        bold(20.0),
        TEXT,
    );
    let target = blip_core::tf("Target %@", &[&fmt::throughput(card.target.mbps())]);
    let sub = if card.label.is_empty() {
        target
    } else {
        format!("{} · {target}", card.label)
    };
    p.text(at(50.0, 56.0), Align2::LEFT_TOP, sub, font(12.0), DIM);

    // Big figures.
    for (x, cap, v, c) in [
        (24.0, t("Download"), card.down_mbps, DOWN),
        (190.0, t("Upload"), card.up_mbps, UP),
    ] {
        p.text(at(x, 94.0), Align2::LEFT_TOP, cap, font(12.0), DIM);
        match v {
            Some(m) => {
                let (num, unit) = split_rate(m);
                let g = p.layout_no_wrap(num, bold(40.0), c);
                let w = g.size().x;
                p.galley(at(x, 110.0), g, c);
                p.text(
                    at(x, 110.0) + Vec2::new(w + 4.0 * k, 24.0 * k),
                    Align2::LEFT_TOP,
                    unit,
                    font(13.0),
                    DIM,
                );
            }
            None => {
                p.text(at(x, 110.0), Align2::LEFT_TOP, "—", bold(40.0), DIM);
            }
        }
    }

    // Link chip.
    let link = match (card.link_mbps, card.full_duplex) {
        (Some(s), Some(d)) => format!(
            "{} · {}",
            fmt::throughput(s as f64),
            if d { t("Full duplex") } else { t("Half duplex") }
        ),
        (Some(s), None) => fmt::throughput(s as f64),
        _ => t("Link speed unknown"),
    };
    let link = format!("{}  {link}", t("Link"));
    let g = p.layout_no_wrap(link, font(12.0), TEXT);
    let chip = Rect::from_min_size(at(24.0, 178.0), g.size() + Vec2::new(20.0 * k, 10.0 * k));
    p.rect_filled(chip, 8.0 * k, Color32::from_white_alpha(18));
    p.galley(chip.min + Vec2::new(10.0 * k, 5.0 * k), g, TEXT);

    // Latency / jitter / loss tiles.
    let tiles = [
        (t("Latency"), dash_or(card.latency_ms, |v| format!("{v:.2} ms"))),
        (t("Jitter"), dash_or(card.jitter_ms, |v| format!("{v:.2} ms"))),
        (t("Loss"), dash_or(card.loss_pct, |v| format!("{v:.2}%"))),
    ];
    for (i, (cap, val)) in tiles.into_iter().enumerate() {
        let r = Rect::from_min_size(at(24.0 + i as f32 * 108.0, 226.0), Vec2::new(96.0, 58.0) * k);
        p.rect_filled(r, 10.0 * k, Color32::from_white_alpha(12));
        p.text(
            r.min + Vec2::new(10.0, 9.0) * k,
            Align2::LEFT_TOP,
            cap,
            font(11.0),
            DIM,
        );
        p.text(
            r.min + Vec2::new(10.0, 28.0) * k,
            Align2::LEFT_TOP,
            val,
            bold(17.0),
            TEXT,
        );
    }

    // The run, per second: download then upload on one timeline.
    let graph = Rect::from_min_size(at(24.0, 302.0), Vec2::new(312.0, 84.0) * k);
    p.rect_filled(graph, 10.0 * k, Color32::from_white_alpha(8));
    let all = card
        .graph_down
        .iter()
        .chain(&card.graph_up)
        .copied()
        .fold(1.0, f64::max);
    let n = card.graph_down.len() + card.graph_up.len();
    if n >= 2 {
        let inner = graph.shrink2(Vec2::new(8.0, 8.0) * k);
        let step = inner.width() / (n - 1) as f32;
        let pt = |i: usize, v: f64| {
            Pos2::new(
                inner.left() + i as f32 * step,
                inner.bottom() - (v / all).clamp(0.0, 1.0) as f32 * inner.height(),
            )
        };
        let nd = card.graph_down.len();
        for (series, offset, c) in [(&card.graph_down, 0, DOWN), (&card.graph_up, nd, UP)] {
            let pts: Vec<Pos2> = series
                .iter()
                .enumerate()
                .map(|(i, v)| pt(offset + i, *v))
                .collect();
            if pts.len() >= 2 {
                let fill = c.gamma_multiply(0.22);
                for w in pts.windows(2) {
                    p.add(Shape::convex_polygon(
                        vec![
                            w[0],
                            w[1],
                            Pos2::new(w[1].x, inner.bottom()),
                            Pos2::new(w[0].x, inner.bottom()),
                        ],
                        fill,
                        Stroke::NONE,
                    ));
                }
                p.add(Shape::line(pts, PathStroke::new(2.0 * k, c)));
            }
        }
    }

    // Footer: date and the Blip mark.
    p.text(at(24.0, 404.0), Align2::LEFT_TOP, &card.date, font(11.0), DIM);
    let mark = Rect::from_min_size(at(292.0, 400.0), Vec2::splat(18.0) * k);
    p.rect_filled(mark, 5.0 * k, theme::BLUE);
    let m = |x: f32, y: f32| mark.min + Vec2::new(x, y) * k;
    p.add(Shape::line(
        vec![
            m(3.0, 10.0),
            m(7.0, 10.0),
            m(9.0, 4.5),
            m(11.0, 13.5),
            m(13.0, 10.0),
            m(15.0, 10.0),
        ],
        PathStroke::new(1.5 * k, Color32::WHITE),
    ));
    p.text(at(314.0, 402.0), Align2::LEFT_TOP, "Blip", bold(13.0), TEXT);
}

/// The card as pixels, rendered on the CPU. `scale` is pixels per point.
pub fn render(card: &ShareCard, scale: f32) -> egui::ColorImage {
    let ctx = egui::Context::default();
    theme::install_fonts(&ctx);
    theme::install_styles(&ctx);
    ctx.set_theme(egui::Theme::Dark);
    ctx.set_pixels_per_point(scale);
    let size = Vec2::new(CARD_W, CARD_H);
    let input = || egui::RawInput {
        screen_rect: Some(Rect::from_min_size(Pos2::ZERO, size)),
        ..Default::default()
    };
    // Fonts and the scale apply from the next pass on.
    let mut textures: HashMap<TextureId, egui::ColorImage> = HashMap::new();
    let mut apply = |out: &mut egui::FullOutput| {
        for (id, deltas) in std::mem::take(&mut out.textures_delta.set) {
            let id = &id;
            for d in &deltas {
                let egui::ImageData::Color(img) = &d.image;
                match d.pos {
                    None => {
                        textures.insert(*id, (**img).clone());
                    }
                    Some([x0, y0]) => {
                        if let Some(dst) = textures.get_mut(id) {
                            for row in 0..img.resolution()[1] {
                                let from = row * img.resolution()[0];
                                let to = (y0 + row) * dst.resolution()[0] + x0;
                                dst.pixels_mut()[to..to + img.resolution()[0]]
                                    .copy_from_slice(&img.pixels()[from..from + img.resolution()[0]]);
                            }
                        }
                    }
                }
            }
        }
    };
    let mut warm = ctx.run_ui(input(), |_| {});
    apply(&mut warm);
    warm.textures_delta.clear();
    let mut out = ctx.run_ui(input(), |ui| {
        paint_card(ui.painter(), Rect::from_min_size(Pos2::ZERO, size), card);
    });
    apply(&mut out);
    out.textures_delta.clear();
    let ppp = out.pixels_per_point;
    let prims = ctx.tessellate(out.shapes, ppp);
    let (w, h) = ((CARD_W * ppp).round() as usize, (CARD_H * ppp).round() as usize);
    let mut img = egui::ColorImage::filled([w, h], Color32::TRANSPARENT);
    for prim in &prims {
        let egui::epaint::Primitive::Mesh(mesh) = &prim.primitive else {
            continue;
        };
        raster_mesh(
            &mut img,
            mesh,
            &prim.clip_rect,
            ppp,
            textures.get(&mesh.texture_id),
        );
    }
    img
}

fn raster_mesh(
    img: &mut egui::ColorImage,
    mesh: &egui::epaint::Mesh,
    clip: &Rect,
    ppp: f32,
    tex: Option<&egui::ColorImage>,
) {
    let (w, h) = (img.resolution()[0] as f32, img.resolution()[1] as f32);
    let clip_min = Pos2::new((clip.min.x * ppp).max(0.0), (clip.min.y * ppp).max(0.0));
    let clip_max = Pos2::new((clip.max.x * ppp).min(w), (clip.max.y * ppp).min(h));
    for tri in mesh.indices.as_chunks::<3>().0.iter().map(|t| &t[..]) {
        let v = [
            mesh.vertices[tri[0] as usize],
            mesh.vertices[tri[1] as usize],
            mesh.vertices[tri[2] as usize],
        ];
        let p: Vec<Pos2> = v.iter().map(|v| v.pos * ppp).collect();
        let area = (p[1].x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (p[1].y - p[0].y);
        if area.abs() < 1e-6 {
            continue;
        }
        let x0 = p
            .iter()
            .map(|q| q.x)
            .fold(f32::MAX, f32::min)
            .floor()
            .max(clip_min.x) as i32;
        let x1 = p
            .iter()
            .map(|q| q.x)
            .fold(f32::MIN, f32::max)
            .ceil()
            .min(clip_max.x) as i32;
        let y0 = p
            .iter()
            .map(|q| q.y)
            .fold(f32::MAX, f32::min)
            .floor()
            .max(clip_min.y) as i32;
        let y1 = p
            .iter()
            .map(|q| q.y)
            .fold(f32::MIN, f32::max)
            .ceil()
            .min(clip_max.y) as i32;
        for y in y0..y1 {
            for x in x0..x1 {
                let c = Pos2::new(x as f32 + 0.5, y as f32 + 0.5);
                let e = |a: Pos2, b: Pos2| ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / area;
                let (w0, w1, w2) = (e(p[1], p[2]), e(p[2], p[0]), e(p[0], p[1]));
                // Inside, with a hair of slack so shared edges leave no seams.
                let eps = -1e-4;
                if w0 < eps || w1 < eps || w2 < eps {
                    continue;
                }
                let mix = |f: &dyn Fn(usize) -> f32| w0 * f(0) + w1 * f(1) + w2 * f(2);
                let mut s = [0.0f32; 4];
                let vc = |i: usize, ch: usize| {
                    let c = v[i].color;
                    [c.r(), c.g(), c.b(), c.a()][ch] as f32 / 255.0
                };
                for (ch, slot) in s.iter_mut().enumerate() {
                    *slot = mix(&|i| vc(i, ch));
                }
                if let Some(t) = tex {
                    let u = mix(&|i| v[i].uv.x);
                    let vv = mix(&|i| v[i].uv.y);
                    let tx = ((u * t.resolution()[0] as f32) as usize).min(t.resolution()[0] - 1);
                    let ty = ((vv * t.resolution()[1] as f32) as usize).min(t.resolution()[1] - 1);
                    let tc = t.pixels()[ty * t.resolution()[0] + tx];
                    for (slot, tv) in s.iter_mut().zip([tc.r(), tc.g(), tc.b(), tc.a()]) {
                        *slot *= tv as f32 / 255.0;
                    }
                }
                let idx = y as usize * img.resolution()[0] + x as usize;
                let dst = &mut img.pixels_mut()[idx];
                let d = [dst.r(), dst.g(), dst.b(), dst.a()];
                let out: Vec<u8> = (0..4)
                    .map(|ch| {
                        ((s[ch] + d[ch] as f32 / 255.0 * (1.0 - s[3])) * 255.0)
                            .round()
                            .clamp(0.0, 255.0) as u8
                    })
                    .collect();
                *dst = Color32::from_rgba_premultiplied(out[0], out[1], out[2], out[3]);
            }
        }
    }
}

/// PNG bytes of the card at 3x.
pub fn png(card: &ShareCard) -> Vec<u8> {
    encode_png(&render(card, PNG_SCALE))
}

pub fn encode_png(img: &egui::ColorImage) -> Vec<u8> {
    let mut out = Vec::new();
    let mut enc = png::Encoder::new(&mut out, img.resolution()[0] as u32, img.resolution()[1] as u32);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    let bytes: Vec<u8> = img
        .pixels()
        .iter()
        .flat_map(|c| c.to_srgba_unmultiplied())
        .collect();
    if let Ok(mut w) = enc.write_header() {
        let _ = w.write_image_data(&bytes);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use blip_core::linetest::Target;

    fn card() -> ShareCard {
        ShareCard {
            overall: Overall::Pass,
            title: "Qualified for 10G".into(),
            target: Target::G10,
            down_mbps: Some(9410.0),
            up_mbps: Some(9380.0),
            link_mbps: Some(10_000),
            full_duplex: Some(true),
            latency_ms: Some(0.42),
            jitter_ms: Some(0.03),
            loss_pct: Some(0.0),
            graph_down: (0..10).map(|i| 9000.0 + i as f64 * 40.0).collect(),
            graph_up: (0..10).map(|i| 9100.0 + i as f64 * 30.0).collect(),
            date: "Dec 9, 2026".into(),
            label: "Office run".into(),
        }
    }

    #[test]
    fn marginal_is_neither_yellow_nor_gold() {
        let c = overall_color(Overall::Warn);
        // Yellow/gold/amber live at hues of roughly 30-70 degrees; purple is far from that.
        let (r, g, b) = (c.r() as f32, c.g() as f32, c.b() as f32);
        let (max, min) = (r.max(g).max(b), r.min(g).min(b));
        let hue = if max == b {
            60.0 * (4.0 + (r - g) / (max - min))
        } else {
            0.0
        };
        assert!((240.0..300.0).contains(&hue), "hue {hue}");
        assert_ne!(c, theme::YELLOW);
        assert_ne!(c, theme::ORANGE);
    }

    #[test]
    fn splits_rates() {
        assert_eq!(split_rate(9410.0), ("9.41".into(), "Gbps"));
        assert_eq!(split_rate(940.4), ("940".into(), "Mbps"));
    }

    #[test]
    fn card_renders_to_a_valid_opaque_png() {
        let img = render(&card(), 1.0);
        assert_eq!(img.resolution(), [CARD_W as usize, CARD_H as usize]);
        // Centre of the card is background or content, never transparent.
        let opaque = img.pixels().iter().filter(|p| p.a() == 255).count();
        assert!(opaque > img.pixels().len() * 9 / 10, "{opaque}");
        // The verdict dot is drawn in the verdict colour.
        let dot = img.pixels()[40 * img.resolution()[0] + 34];
        assert!(dot.g() > dot.r() && dot.g() > 150, "{dot:?}");
        // Text and graph paint something other than the background.
        let busy = img.pixels().iter().filter(|p| **p != BG).count();
        assert!(busy > img.pixels().len() / 12, "{busy}");
        let bytes = encode_png(&img);
        assert_eq!(&bytes[..8], b"\x89PNG\r\n\x1a\n");
        let dec = png::Decoder::new(std::io::Cursor::new(&bytes));
        let r = dec.read_info().unwrap();
        assert_eq!((r.info().width, r.info().height), (360, 440));
    }

    /// Writes the card where the screenshot tooling looks (`BLIP_SHOTS_DIR`), for a human check.
    #[test]
    fn card_png_for_review() {
        let bytes = png(&card());
        assert!(bytes.len() > 5_000);
        if let Ok(dir) = std::env::var("BLIP_SHOTS_DIR") {
            let _ = std::fs::create_dir_all(&dir);
            std::fs::write(format!("{dir}/line-test-card.png"), bytes).unwrap();
        }
    }

    #[test]
    fn card_with_nothing_measured_still_renders() {
        let mut c = card();
        c.down_mbps = None;
        c.up_mbps = None;
        c.link_mbps = None;
        c.full_duplex = None;
        c.latency_ms = None;
        c.jitter_ms = None;
        c.loss_pct = None;
        c.graph_down.clear();
        c.graph_up.clear();
        c.label.clear();
        assert_eq!(render(&c, 1.0).resolution(), [360, 440]);
    }
}
