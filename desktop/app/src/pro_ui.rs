//! Blip Pro in the UI: the Settings section (what Pro adds, Buy, license key, restore, the
//! optional-support note) and the small "Blip Pro" badge that locked controls elsewhere show.
//! All decisions come from `blip_core::entitlement`; nothing here knows how Pro was obtained.

use std::sync::atomic::{AtomicBool, Ordering};

use eframe::egui::{self, RichText};

use blip_core::entitlement::{Feature, Source, FEATURES, SUPPORT_NOTE};
use blip_core::{t, tf};

use crate::settings_ui::{group, note};
use crate::state::{App, StoreTask};
use crate::theme::{self, secondary};

static OPEN: AtomicBool = AtomicBool::new(false);
static SCROLL: AtomicBool = AtomicBool::new(false);

/// Asks the shell to open Settings at the Blip Pro section (any thread, any window).
pub fn request_open() {
    OPEN.store(true, Ordering::Relaxed);
    SCROLL.store(true, Ordering::Relaxed);
}

/// True once per `request_open()`: the shell opens the Settings window.
pub fn open_requested() -> bool {
    OPEN.swap(false, Ordering::Relaxed)
}

/// "Traceroute map is part of Blip Pro."
pub fn locked_text(f: Feature) -> String {
    tf("%@ is part of Blip Pro.", &[&f.name()])
}

#[derive(Default)]
pub struct Draft {
    key: String,
    /// (text, accepted)
    message: Option<(String, bool)>,
}

/// The small "Blip Pro" pill. Clicking it opens the Pro section of Settings.
pub fn badge(ui: &mut egui::Ui) -> egui::Response {
    let r = ui
        .add(
            egui::Button::new(RichText::new(t("Blip Pro")).size(9.5).color(theme::BLUE))
                .small()
                .corner_radius(8.0),
        )
        .on_hover_cursor(egui::CursorIcon::PointingHand);
    if r.clicked() {
        request_open();
    }
    r
}

/// A checkbox for a Pro feature: normal when unlocked; otherwise an unticked, disabled box with
/// the badge. Returns true when the value changed.
pub fn feature_checkbox(
    ui: &mut egui::Ui,
    app: &App,
    feature: Feature,
    value: &mut bool,
    label: String,
) -> bool {
    if app.pro.allows(feature) {
        return ui.checkbox(value, label).changed();
    }
    ui.horizontal(|ui| {
        ui.add_enabled(false, egui::Checkbox::new(&mut false, label));
        badge(ui);
    });
    false
}

/// What replaces the Run button once today's free speed tests are spent: the plain message and an
/// Unlock button (docs/PRO.md).
pub fn speed_limit_row(ui: &mut egui::Ui) {
    ui.label(
        RichText::new(blip_core::entitlement::limit_message())
            .size(11.0)
            .color(theme::ORANGE),
    );
    if ui.button(t("Unlock Blip Pro")).clicked() {
        request_open();
    }
}

/// What a locked panel shows in place of its content: the feature, the badge, one line.
pub fn locked_block(ui: &mut egui::Ui, feature: Feature) {
    ui.horizontal(|ui| {
        ui.label(RichText::new(feature.name()).strong());
        badge(ui);
    });
    ui.label(
        RichText::new(t(feature.info().blurb))
            .size(10.5)
            .color(secondary(ui)),
    );
}

/// The Settings section.
pub fn section(ui: &mut egui::Ui, app: &App, draft: &mut Draft) {
    let store = blip_platform::is_packaged();
    group(ui, &t("Blip Pro"), |ui| {
        if SCROLL.swap(false, Ordering::Relaxed) {
            ui.scroll_to_cursor(Some(egui::Align::TOP));
        }
        let source = app.pro.source();
        if source != Source::None {
            ui.label(RichText::new(t("You have Blip Pro.")).strong());
            note(ui, &t(source.label()));
            if let Some(h) = app.pro.license_claims().and_then(|c| c.h) {
                note(ui, &h);
            }
        } else {
            note(ui, &t("Pay once. Blip Pro unlocks everything below."));
        }
        ui.add_space(4.0);
        for info in FEATURES.iter().filter(|i| i.paid) {
            ui.horizontal_wrapped(|ui| {
                ui.label(RichText::new(t(info.name)).strong());
                ui.label(RichText::new(t("Pro")).size(9.5).color(theme::BLUE));
            });
            note(ui, &t(info.blurb));
        }
        ui.add_space(4.0);
        note(
            ui,
            &t("Free: every monitor, the top-processes list, Blip Bench and two speed tests a day."),
        );

        let owned_by_store = source == Source::Store;
        if store && !owned_by_store {
            ui.separator();
            let info = app.store_info.lock().unwrap().clone();
            ui.horizontal_wrapped(|ui| {
                let label = match &info.price {
                    Some(p) => tf("Buy for %@", &[p]),
                    None => t("Buy Blip Pro"),
                };
                if ui.add_enabled(!info.busy, egui::Button::new(label)).clicked() {
                    app.store_task(StoreTask::Buy);
                }
                if ui
                    .add_enabled(!info.busy, egui::Button::new(t("Restore purchase")))
                    .clicked()
                {
                    app.store_task(StoreTask::Restore);
                }
                if info.busy {
                    ui.spinner();
                } else if info.price.is_none() && info.message.is_none() {
                    ui.label(RichText::new(t("Price loading…")).size(10.5).color(secondary(ui)));
                }
            });
            if let Some(m) = &info.message {
                note(ui, &t(m));
            }
        }

        if !store && source == Source::None {
            ui.separator();
            let info = app.license_info.lock().unwrap().clone();
            ui.horizontal_wrapped(|ui| {
                if ui
                    .add_enabled(!info.busy, egui::Button::new(t("Buy Blip Pro")))
                    .clicked()
                {
                    app.license_buy();
                }
                if info.session.is_some()
                    && ui
                        .add_enabled(!info.busy, egui::Button::new(t("I've paid")))
                        .clicked()
                {
                    app.license_claim();
                }
                if info.busy {
                    ui.spinner();
                }
            });
            if let Some(m) = &info.message {
                note(ui, &t(m));
            }
        }

        ui.separator();
        ui.label(RichText::new(t("License key")).strong());
        ui.horizontal(|ui| {
            ui.add(
                egui::TextEdit::singleline(&mut draft.key)
                    .hint_text(t("Paste your license key"))
                    .desired_width(ui.available_width() - 90.0),
            );
            if ui
                .add_enabled(!draft.key.trim().is_empty(), egui::Button::new(t("Activate")))
                .clicked()
            {
                draft.message = Some(match app.pro.enter_license(&draft.key) {
                    Ok(_) => {
                        draft.key.clear();
                        (t("License key accepted. Thank you!"), true)
                    }
                    Err(e) => (t(e.message()), false),
                });
            }
        });
        if let Some((m, ok)) = &draft.message {
            ui.label(
                RichText::new(m)
                    .size(10.5)
                    .color(if *ok { theme::GREEN } else { theme::RED }),
            );
        }
        if app.pro.license_claims().is_some() && ui.link(t("Remove license key")).clicked() {
            app.pro.remove_license();
            draft.message = None;
        }

        ui.separator();
        note(ui, &t(SUPPORT_NOTE));
    });
}

/// How the person answered the migration window.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MigrationChoice {
    TurnOff,
    Unlock,
}

/// The contents of the one-time 'Some of what you use is now part of Blip Pro' window.
pub fn migration_ui(ui: &mut egui::Ui, features: &[Feature]) -> Option<MigrationChoice> {
    let mut choice = None;
    ui.add_space(4.0);
    ui.label(
        RichText::new(t("Some of what you use is now part of Blip Pro"))
            .size(16.0)
            .strong(),
    );
    ui.add_space(6.0);
    ui.label(t(
        "Blip is free for the basics. These features now need Blip Pro:",
    ));
    ui.add_space(4.0);
    for f in features {
        ui.horizontal(|ui| {
            ui.label(RichText::new("•").color(theme::BLUE));
            ui.label(RichText::new(f.name()).strong());
        });
    }
    ui.add_space(8.0);
    note(ui, &t(SUPPORT_NOTE));
    ui.add_space(8.0);
    ui.horizontal(|ui| {
        if ui.button(t("Turn Off Pro Features")).clicked() {
            choice = Some(MigrationChoice::TurnOff);
        }
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui
                .add(egui::Button::new(t("Unlock Blip Pro")).fill(theme::BLUE))
                .clicked()
            {
                choice = Some(MigrationChoice::Unlock);
            }
        });
    });
    choice
}
