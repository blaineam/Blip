use super::license::{verify_with, LicenseError, GRACE_SECS};
use super::*;
use ed25519_dalek::{Signer, SigningKey};

fn b64(bytes: &[u8]) -> String {
    const A: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    let mut out = String::new();
    for c in bytes.chunks(3) {
        let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
        for i in 0..=c.len() {
            out.push(A[((n >> (18 - 6 * i)) & 63) as usize] as char);
        }
    }
    out
}

fn key() -> SigningKey {
    SigningKey::from_bytes(&[7u8; 32])
}

fn pubkey() -> String {
    b64(key().verifying_key().as_bytes())
}

fn mint_with(prefix: &str, claims: &str) -> String {
    let payload = b64(claims.as_bytes());
    let signed = format!("{prefix}.{payload}");
    let sig = key().sign(signed.as_bytes());
    format!("{signed}.{}", b64(&sig.to_bytes()))
}

fn mint(claims: &str) -> String {
    mint_with("BLP1", claims)
}

const NOW: u64 = 1_800_000_000;
const GOOD: &str =
    r#"{"v":1,"id":"lic_1","p":"blip-desktop","f":["pro"],"a":"acct_1","iat":1700000000,"exp":1801000000}"#;

fn check(token: &str) -> Result<license::Verified, LicenseError> {
    verify_with(token, &[&pubkey()], NOW, &[])
}

#[test]
fn b64_roundtrip_and_strictness() {
    for n in 0..40usize {
        let data: Vec<u8> = (0..n as u8).map(|i| i.wrapping_mul(37)).collect();
        assert_eq!(license::b64url_decode(&b64(&data)).unwrap(), data);
    }
    assert!(license::b64url_decode("AA==").is_none(), "padding refused");
    assert!(
        license::b64url_decode("A+/A").is_none(),
        "standard alphabet refused"
    );
    assert!(
        license::b64url_decode("AB").is_none(),
        "non-canonical trailing bits refused"
    );
    assert!(license::b64url_decode("A").is_none());
}

#[test]
fn pinned_endpoints_are_valid_and_release_builds_use_live() {
    use super::endpoints::{active, parse};
    let raw = include_str!("endpoints.json");
    let test = parse(raw, Some("test")).unwrap();
    let live = parse(raw, Some("live")).unwrap();
    assert_eq!(test.base_url, "https://licensed-test.wemiller.com");
    assert_eq!(live.base_url, "https://licensed.wemiller.com");
    for e in [&test, &live] {
        assert!(!e.keys.is_empty());
        for k in &e.keys {
            assert_eq!(license::b64url_decode(k).unwrap().len(), 32, "{}", e.name);
        }
    }
    assert_ne!(test.keys, live.keys, "each environment has its own signing key");
    // The service has been live since 2026-12-13: the shipped default is live, with the live key.
    let default = parse(raw, None).unwrap();
    assert_eq!(default.name, "live");
    assert_eq!(default.keys, vec!["z9RNhJ6Qevnl3Zp3mw3nLZ-NJtcx1kmNEAU_s5m2PAQ"]);
    assert_eq!(parse(raw, Some("bogus")).unwrap().name, "live");
    let _ = active();
}

#[test]
fn a_release_build_can_never_pin_the_test_service_or_key() {
    use super::endpoints::resolve;
    let raw = include_str!("endpoints.json");
    let test_key = parse_keys(raw, "test");
    // Release: the override is ignored, whatever the environment says.
    let release = resolve(raw, Some("test"), false).unwrap();
    assert_eq!(release.name, "live");
    assert_eq!(release.base_url, "https://licensed.wemiller.com");
    for k in &test_key {
        assert!(
            !release.keys.contains(k),
            "a release build must not trust the test key"
        );
    }
    // Debug and test builds may still choose the test service.
    assert_eq!(resolve(raw, Some("test"), true).unwrap().name, "test");
    // And the cfg that guards the real call is what we expect: tests are not release builds.
    #[cfg(not(debug_assertions))]
    assert_eq!(super::endpoints::active().name, "live");
}

fn parse_keys(raw: &str, env: &str) -> Vec<String> {
    super::endpoints::parse(raw, Some(env)).unwrap().keys
}

#[test]
fn the_old_issuer_key_is_gone() {
    // The first design pinned a single issuer key. Nothing was ever released with it; keys signed
    // by it must not verify against the Worker's pins.
    let old = "SigdiZ4tG9fr8ChOcbqfGXfmQS3iuk92VtxJw0GGdJ4";
    let env = super::endpoints::parse(include_str!("endpoints.json"), None).unwrap();
    assert!(!env.keys.iter().any(|k| k == old));
    assert!(!include_str!("endpoints.json").contains(old));
}

#[test]
fn a_good_key_verifies() {
    let c = check(&mint(GOOD)).unwrap();
    assert_eq!(
        (c.claims.id.as_str(), c.claims.f.as_slice(), c.grace),
        ("lic_1", ["pro".to_string()].as_slice(), false)
    );
    let all = r#"{"v":1,"id":"lic_2","p":"blip-desktop","f":["all"],"a":"acct_2","iat":1,"exp":0,"h":"j***@example.com"}"#;
    let c = check(&mint(all)).unwrap();
    assert_eq!(c.claims.h.as_deref(), Some("j***@example.com"));
    assert_eq!(c.claims.exp, 0, "exp 0 never expires");
    // Surrounding whitespace from a paste is fine.
    assert!(check(&format!("  {}\n", mint(GOOD))).is_ok());
}

#[test]
fn refuses_tampered_expired_wrong_product_and_esl1() {
    let good = mint(GOOD);
    // Tampered claims (re-encoded payload, old signature).
    let parts: Vec<&str> = good.split('.').collect();
    let forged = format!(
        "BLP1.{}.{}",
        b64(GOOD.replace("\"pro\"", "\"all\"").as_bytes()),
        parts[2]
    );
    assert_eq!(check(&forged), Err(LicenseError::BadSignature));
    // Tampered signature.
    let mut sig = license::b64url_decode(parts[2]).unwrap();
    sig[0] ^= 1;
    assert_eq!(
        check(&format!("BLP1.{}.{}", parts[1], b64(&sig))),
        Err(LicenseError::BadSignature)
    );
    // Signed by somebody else.
    let pinned = super::endpoints::active();
    let pinned: Vec<&str> = pinned.keys.iter().map(String::as_str).collect();
    assert_eq!(
        verify_with(&good, &pinned, NOW, &[]),
        Err(LicenseError::BadSignature)
    );
    // Expired.
    let expired = mint(&format!(
        r#"{{"v":1,"id":"k","p":"blip-desktop","f":["pro"],"a":"a","iat":1,"exp":{}}}"#,
        NOW - GRACE_SECS
    ));
    assert_eq!(check(&expired), Err(LicenseError::Expired));
    // Another product, correctly signed.
    for app in ["enterspace", "blip-android", "blip"] {
        let other = mint(&format!(
            r#"{{"v":1,"id":"k","p":"{app}","f":["pro"],"a":"a","iat":1,"exp":0}}"#
        ));
        assert_eq!(check(&other), Err(LicenseError::WrongProduct), "{app}");
    }
    // Unknown tier.
    assert!(check(&mint(
        r#"{"v":1,"id":"k","p":"blip-desktop","f":["lite"],"a":"a","iat":1}"#
    ))
    .is_err());
    // The first design's single-string feature claim is not the Worker's format.
    assert!(check(&mint(r#"{"v":1,"id":"k","p":"blip","f":"pro","iat":1}"#)).is_err());
    // An ESL1 token (even with blip claims) never verifies as BLP1: wrong prefix, and the
    // signature covers the prefix, so swapping the prefix breaks it too.
    let esl = mint_with("ESL1", GOOD);
    assert_eq!(check(&esl), Err(LicenseError::WrongProduct));
    let swapped = esl.replacen("ESL1", "BLP1", 1);
    assert_eq!(check(&swapped), Err(LicenseError::BadSignature));
    // Garbage.
    for bad in [
        "",
        "BLP1",
        "BLP1.a.b",
        "BLP1.a.b.c",
        "nonsense",
        "BLP1..",
        "BLP1.e30.AAAA",
    ] {
        assert!(check(bad).is_err(), "{bad}");
    }
    // Wrong version and empty id.
    assert!(check(&mint(
        r#"{"v":2,"id":"k","p":"blip-desktop","f":["pro"],"a":"a","iat":1}"#
    ))
    .is_err());
    assert!(check(&mint(
        r#"{"v":1,"id":"","p":"blip-desktop","f":["pro"],"a":"a","iat":1}"#
    ))
    .is_err());
    assert!(check(&mint(
        r#"{"v":1,"id":"k","p":"blip-desktop","f":["pro"],"a":"","iat":1}"#
    ))
    .is_err());
}

#[test]
fn license_provider_grants_and_follows_the_token() {
    let p = LicenseProvider::with_keys(Some(mint(GOOD)), vec![pubkey()]);
    assert_eq!(p.grant(), Some(Source::License));
    p.set_token(Some("junk".into()));
    assert_eq!(p.grant(), None);
    p.set_token(None);
    assert_eq!(p.grant(), None);
}

#[test]
fn feature_table_is_complete_and_consistent() {
    let ids: Vec<&str> = FEATURES.iter().map(|i| i.id).collect();
    assert_eq!(
        ids,
        [
            "speedTests",
            "scheduledTests",
            "cableSpeedTest",
            "traceroute",
            "keepAwake",
            "driveHealth",
            "externalDisks",
            "customColors",
            "historyExport",
            "automation",
            "processControl"
        ]
    );
    for i in FEATURES {
        assert_eq!(i.feature.info().id, i.id);
        assert_eq!(Feature::from_id(i.id), Some(i.feature));
        assert!(i.paid, "{} is Pro per docs/PRO.md", i.id);
        assert!(!i.name.is_empty() && !i.blurb.is_empty());
    }
    assert_eq!(Feature::from_id("ping"), None);
    assert_eq!(Feature::from_id("tracerouteMap"), None, "the old id is gone");
}

#[test]
fn nothing_is_granted_without_a_provider() {
    let e = Entitlement::none();
    assert_eq!(e.source(), Source::None);
    for i in FEATURES {
        assert!(!e.allows(i.feature));
    }
}

#[test]
fn there_is_no_grandfathering() {
    // An old settings file (with the first version's keys) loads, keeps nothing of them and grants nothing.
    let s: Settings = serde_json::from_str(
        r#"{"showCPU":false,"installedBuild":"2.2.0","grandfathered":true,"storeOwned":false}"#,
    )
    .unwrap();
    assert_eq!(s.pro, ProState::default());
    let json = serde_json::to_value(&s).unwrap();
    assert!(json.get("installedBuild").is_none() && json.get("grandfathered").is_none());
    assert_eq!(json["migrationHandled"], false);
    let back: Settings = serde_json::from_value(json).unwrap();
    assert_eq!(back.pro, s.pro);
}

#[test]
fn settings_keys_for_the_cli_do_not_touch_pro_state() {
    let mut s = Settings::default();
    assert!(s.set("storeOwned", "true").is_err());
    assert!(s.set("migrationHandled", "true").is_err());
}

struct Suite(bool);
impl Provider for Suite {
    fn grant(&self) -> Option<Source> {
        self.0.then_some(Source::Suite)
    }
}

#[test]
fn providers_union_and_refresh() {
    let store = Arc::new(StoreProvider::new(false));
    let license = Arc::new(LicenseProvider::with_keys(None, vec![pubkey()]));
    let e = Entitlement::new(vec![
        Box::new(license.clone()),
        Box::new(store.clone()),
        Box::new(Suite(false)),
    ]);
    assert!(!e.allows(Feature::Automation));
    store.set_owned(true);
    assert!(!e.allows(Feature::Automation), "cached until refresh");
    e.refresh();
    assert_eq!(e.source(), Source::Store);
    store.set_owned(false);
    license.set_token(Some(mint(GOOD)));
    e.refresh();
    assert_eq!(e.source(), Source::License);
    // A Suite-style provider added later grants without any gate changing.
    let e = Entitlement::new(vec![Box::new(Suite(true))]);
    assert_eq!(e.source(), Source::Suite);
    for i in FEATURES {
        assert!(e.allows(i.feature));
    }
    // First registered provider wins the label when several grant.
    let e = Entitlement::new(vec![Box::new(StoreProvider::new(true)), Box::new(Suite(true))]);
    assert_eq!(e.source(), Source::Store);
}

/// A Suite grant a test can switch off.
struct SwitchedSuite(std::sync::atomic::AtomicBool);
impl Provider for SwitchedSuite {
    fn grant(&self) -> Option<Source> {
        self.0
            .load(std::sync::atomic::Ordering::SeqCst)
            .then_some(Source::Suite)
    }
}

#[test]
fn own_licence_and_suite_each_unlock_and_neither_revokes_the_other() {
    use std::sync::atomic::Ordering;
    // Blip Pro is free for Miller Suite and Ultimate subscribers (the licensing service mints the same BLP1
    // licence for them) and a one-time purchase for everyone else. Whichever grants, losing the other changes nothing.
    let license = Arc::new(LicenseProvider::with_keys(None, vec![pubkey()]));
    let suite = Arc::new(SwitchedSuite(std::sync::atomic::AtomicBool::new(true)));
    let e = Entitlement::new(vec![Box::new(license.clone()), Box::new(suite.clone())]);
    assert_eq!(e.source(), Source::Suite, "only the Suite grants");

    license.set_token(Some(mint(GOOD)));
    e.refresh();
    assert_eq!(
        e.source(),
        Source::License,
        "both grant: the purchase is the stronger label"
    );

    suite.0.store(false, Ordering::SeqCst); // the Suite lapses: the purchase still unlocks
    e.refresh();
    assert_eq!(e.source(), Source::License);
    for i in FEATURES {
        assert!(e.allows(i.feature));
    }

    suite.0.store(true, Ordering::SeqCst);
    license.set_token(None); // the licence goes: the Suite still unlocks
    e.refresh();
    assert_eq!(e.source(), Source::Suite);
    for i in FEATURES {
        assert!(e.allows(i.feature));
    }

    suite.0.store(false, Ordering::SeqCst); // both gone: only now is it locked
    e.refresh();
    assert_eq!(e.source(), Source::None);
    assert!(!e.allows(Feature::Automation));
}

#[test]
fn locks_turn_gated_settings_off_and_leave_free_ones() {
    let s = Settings {
        accent_color_override: "#112233".into(),
        disk_speed_auto_run: true,
        net_speed_auto_run: true,
        trace_map_shown: true,
        show_gpu: true,
        ..Settings::default()
    };
    let mut locked = s.clone();
    Entitlement::none().apply_locks(&mut locked);
    assert_eq!(
        locked.accent_color_override, "",
        "custom colour falls back to category"
    );
    assert!(!locked.disk_speed_auto_run && !locked.net_speed_auto_run);
    assert!(!locked.geoip_auto_update && !locked.trace_map_shown);
    assert!(locked.show_gpu);
    // Monochrome is Pro too; only category colours are free.
    let mut m = s.clone();
    m.accent_color_override = "monochrome".into();
    Entitlement::none().apply_locks(&mut m);
    assert_eq!(m.accent_color_override, "");
    let pro = Entitlement::new(vec![Box::new(Suite(true))]);
    let mut open = s.clone();
    pro.apply_locks(&mut open);
    assert_eq!(open, s);
}

#[test]
fn history_export_is_gated() {
    let snap = crate::model::Snapshot::default();
    let none = Entitlement::none();
    assert_eq!(
        none.export_snapshot_markdown(&snap, &[], None),
        Err(Locked(Feature::HistoryExport))
    );
    let pro = Entitlement::new(vec![Box::new(Suite(true))]);
    assert!(pro
        .export_snapshot_markdown(&snap, &[], None)
        .unwrap()
        .contains("# Blip snapshot"));
    // The printing export the CLI uses stays free.
    assert!(crate::export::markdown(&snap, &[], None).contains("# Blip snapshot"));
}

#[test]
fn cli_gate_locks_every_command_except_help_version_license_demo() {
    let none = Entitlement::none();
    assert_eq!(
        CLI_COMMANDS,
        [
            "metric",
            "metrics",
            "snapshot",
            "ping",
            "trace",
            "speedtest",
            "line-test",
            "disktest",
            "bench",
            "awake",
            "get",
            "set",
            "settings",
            "open"
        ]
    );
    for cmd in CLI_COMMANDS {
        let msg = none.cli_gate(cmd).unwrap_or_else(|| panic!("{cmd} is Pro"));
        assert!(msg.contains("Automation"), "{msg}");
        assert!(msg.contains(&format!("blip-cli {cmd}")), "{msg}");
        assert!(msg.contains("completely optional"), "{msg}");
    }
    for cmd in [
        "help",
        "version",
        "license",
        "install-info",
        "--demo",
        "",
        "frobnicate",
    ] {
        assert!(none.cli_gate(cmd).is_none(), "{cmd} is not gated");
    }
    let pro = Entitlement::new(vec![Box::new(Suite(true))]);
    for cmd in CLI_COMMANDS {
        assert!(pro.cli_gate(cmd).is_none(), "{cmd} unlocked with Pro");
    }
}

#[test]
fn pro_decides_every_feature_through_one_function() {
    let none = Entitlement::none();
    let pro = Entitlement::new(vec![Box::new(Suite(true))]);
    for i in FEATURES {
        assert!(!none.allows(i.feature), "{}", i.id);
        assert!(pro.allows(i.feature), "{}", i.id);
    }
}

#[test]
fn speed_allowance_two_a_day_per_kind() {
    let mut a = SpeedAllowance::default();
    let (d1, d2) = ("2026-12-10", "2026-12-11");
    for k in [SpeedKind::Internet, SpeedKind::Disk] {
        assert_eq!(a.used(k, d1), 0);
        assert_eq!(a.remaining(k, d1, false), Some(2));
        assert!(a.can_run(k, d1, false));
    }
    assert!(a.consume(SpeedKind::Internet, d1, false));
    assert_eq!(a.remaining(SpeedKind::Internet, d1, false), Some(1));
    assert!(a.consume(SpeedKind::Internet, d1, false));
    assert!(!a.can_run(SpeedKind::Internet, d1, false));
    assert!(!a.consume(SpeedKind::Internet, d1, false));
    assert_eq!(a.used(SpeedKind::Internet, d1), 2);
    assert_eq!(a.remaining(SpeedKind::Internet, d1, false), Some(0));
    // Disk is counted on its own.
    assert_eq!(a.used(SpeedKind::Disk, d1), 0);
    assert!(a.consume(SpeedKind::Disk, d1, false));
    assert_eq!(a.used(SpeedKind::Disk, d1), 1);
    // A new calendar day starts again; the old day's count is gone.
    assert_eq!(a.used(SpeedKind::Internet, d2), 0);
    assert!(a.can_run(SpeedKind::Internet, d2, false));
    assert!(a.consume(SpeedKind::Internet, d2, false));
    assert_eq!(a.used(SpeedKind::Internet, d2), 1);
    assert_eq!(a.used(SpeedKind::Internet, d1), 0);
    // Pro: unlimited, nothing is recorded.
    let mut p = SpeedAllowance::default();
    for _ in 0..10 {
        assert!(p.consume(SpeedKind::Internet, d1, true));
    }
    assert_eq!(p.used(SpeedKind::Internet, d1), 0);
    assert_eq!(p.remaining(SpeedKind::Internet, d1, true), None);
    assert!(p.can_run(SpeedKind::Disk, d1, true));
    // A spent free day still blocks without Pro and not with it.
    let mut spent = SpeedAllowance::default();
    spent.consume(SpeedKind::Internet, d1, false);
    spent.consume(SpeedKind::Internet, d1, false);
    assert!(spent.can_run(SpeedKind::Internet, d1, true));
    assert!(!spent.can_run(SpeedKind::Internet, d1, false));
}

#[test]
fn speed_allowance_round_trips_through_json() {
    let mut a = SpeedAllowance::default();
    a.consume(SpeedKind::Internet, "2026-12-10", false);
    let back: SpeedAllowance = serde_json::from_str(&serde_json::to_string(&a).unwrap()).unwrap();
    assert_eq!(back, a);
    let empty: SpeedAllowance = serde_json::from_str("{}").unwrap();
    assert_eq!(empty, SpeedAllowance::default());
    assert!(limit_message().contains('2'));
}

#[test]
fn migration_detects_what_is_in_use_and_turns_exactly_those_off() {
    use super::migration::*;
    let ext = vec!["E:\\".to_string(), "/media/usb".to_string()];
    assert!(features_in_use(&Settings::default(), &ext).is_empty());

    let s = Settings {
        net_speed_auto_run: true,
        accent_color_override: "monochrome".into(),
        disk_speed_target: "E:\\tests".into(),
        keep_awake_lid_closed: true,
        ..Settings::default()
    };
    assert_eq!(
        features_in_use(&s, &ext),
        [
            Feature::ScheduledTests,
            Feature::KeepAwake,
            Feature::ExternalDisks,
            Feature::CustomColors
        ]
    );
    // A folder on the system drive is free.
    let free = Settings {
        disk_speed_target: "C:\\Users\\me\\tests".into(),
        ..Settings::default()
    };
    assert!(features_in_use(&free, &ext).is_empty());
    assert!(is_on_external("/media/usb/x", &ext) && is_on_external("e:/", &ext));
    assert!(
        !is_on_external("/media/usbstick", &ext),
        "a prefix is not a mount"
    );
    let more = Settings {
        accent_color_override: "#112233".into(),
        keep_awake_minutes: 30,
        trace_map_shown: true,
        disk_speed_auto_run: true,
        ..Settings::default()
    };
    let used = features_in_use(&more, &[]);
    for f in [
        Feature::CustomColors,
        Feature::KeepAwake,
        Feature::Traceroute,
        Feature::ScheduledTests,
    ] {
        assert!(used.contains(&f), "{f:?}");
    }

    assert!(should_prompt(false, &[Feature::KeepAwake], false));
    assert!(!should_prompt(true, &[Feature::KeepAwake], false), "Pro: never");
    assert!(!should_prompt(false, &[], false), "nothing in use");
    assert!(
        !should_prompt(false, &[Feature::KeepAwake], true),
        "already handled"
    );

    // Turn off: exactly the listed features, then the handled flag.
    let mut t = s.clone();
    turn_off(&mut t, &[Feature::ScheduledTests, Feature::CustomColors]);
    assert!(!t.net_speed_auto_run && t.accent_color_override.is_empty());
    assert!(
        t.keep_awake_lid_closed && t.disk_speed_target == "E:\\tests",
        "others untouched"
    );
    assert!(t.pro.migration_handled);
    let mut all = s.clone();
    turn_off(&mut all, &features_in_use(&s, &ext));
    assert!(features_in_use(&all, &ext).is_empty());
    assert!(all.pro.migration_handled);
    assert!(!should_prompt(
        false,
        &features_in_use(&all, &ext),
        all.pro.migration_handled
    ));
    // Nothing else about the settings changed.
    let mut expect = s.clone();
    expect.net_speed_auto_run = false;
    expect.accent_color_override.clear();
    expect.disk_speed_target.clear();
    expect.keep_awake_lid_closed = false;
    expect.pro.migration_handled = true;
    assert_eq!(all, expect);
}

#[test]
fn support_note_is_translated_into_all_nine_locales() {
    let (_, row) = crate::strings::TABLE
        .iter()
        .find(|(k, _)| *k == SUPPORT_NOTE)
        .expect("support note is in the string table");
    assert_eq!(crate::strings::LANGS.len(), 8);
    for (lang, text) in crate::strings::LANGS.iter().zip(row.iter()) {
        assert!(text.len() > 40, "{lang}");
        assert_ne!(*text, SUPPORT_NOTE, "{lang} is untranslated");
    }
    // English is the key itself, and matches docs/PRO.md.
    assert!(SUPPORT_NOTE.starts_with("Blip Pro is completely optional."));
    // Every locale resolves through the lookup path the UI uses.
    for tag in ["de", "es", "fr", "it", "ja", "ko", "pt-BR", "zh-Hans"] {
        let col = crate::i18n::column_for(tag).unwrap();
        assert_ne!(row[col], SUPPORT_NOTE, "{tag}");
    }
}

#[test]
fn every_pro_string_has_all_locales() {
    let mut keys: Vec<&str> = vec![
        SUPPORT_NOTE,
        "Blip Pro",
        "Pro",
        "What Blip Pro adds",
        "You have used today's %lld free speed tests.",
        "Unlock Blip Pro",
        "Some of what you use is now part of Blip Pro",
        "Blip is free for the basics. These features now need Blip Pro:",
        "Turn Off Pro Features",
        "Free: every monitor, the top-processes list, Blip Bench and two speed tests a day.",
    ];
    for i in FEATURES {
        keys.push(i.name);
        keys.push(i.blurb);
    }
    for s in [Source::Store, Source::License, Source::Suite] {
        keys.push(s.label());
    }
    for e in [
        LicenseError::Malformed,
        LicenseError::WrongProduct,
        LicenseError::BadSignature,
        LicenseError::Expired,
    ] {
        keys.push(e.message());
    }
    for k in keys {
        let (_, row) = crate::strings::TABLE
            .iter()
            .find(|(t, _)| *t == k)
            .unwrap_or_else(|| panic!("{k:?} missing from the string table"));
        assert!(row.iter().all(|s| !s.is_empty()), "{k:?}");
    }
}

#[test]
fn grace_covers_a_missed_refresh_for_seven_days() {
    let claims = r#"{"v":1,"id":"lic_g","p":"blip-desktop","f":["pro"],"a":"acct_1","iat":1,"exp":1000}"#;
    let tok = mint(claims);
    let at = |now| verify_with(&tok, &[&pubkey()], now, &[]);
    assert!(!at(999).unwrap().grace);
    assert!(at(1000).unwrap().grace, "past exp, inside grace: still unlocked");
    assert!(at(1000 + GRACE_SECS - 1).unwrap().grace);
    assert_eq!(at(1000 + GRACE_SECS), Err(LicenseError::Expired));
}

#[test]
fn a_revoked_licence_stops_unlocking() {
    let tok = mint(GOOD);
    assert_eq!(
        verify_with(&tok, &[&pubkey()], NOW, &["lic_1".to_string()]),
        Err(LicenseError::Revoked)
    );
    assert!(verify_with(&tok, &[&pubkey()], NOW, &["lic_other".to_string()]).is_ok());
}

fn mint_list(iat: u64, ids: &[&str]) -> String {
    let body = format!(r#"{{"iat":{iat},"ids":{}}}"#, serde_json::to_string(ids).unwrap());
    mint_with("BLPR1", &body)
}

#[test]
fn the_revocation_list_keeps_only_newer_validly_signed_lists() {
    use super::revocation::{newest, parse, Revocations};
    let keys = [pubkey()];
    let keys: Vec<&str> = keys.iter().map(String::as_str).collect();
    let one = parse(&mint_list(10, &["lic_1"]), &keys).unwrap();
    assert_eq!(
        one,
        Revocations {
            iat: 10,
            ids: vec!["lic_1".into()]
        }
    );
    // Equal or older never replaces (an old list cannot un-revoke); newer does.
    assert_eq!(newest(one.clone(), parse(&mint_list(10, &[]), &keys)), one);
    assert_eq!(newest(one.clone(), parse(&mint_list(9, &[]), &keys)), one);
    assert_eq!(
        newest(one.clone(), parse(&mint_list(11, &["lic_1", "lic_2"]), &keys))
            .ids
            .len(),
        2
    );
    // Forged, wrong-prefix and junk lists are ignored.
    assert!(parse(&mint_list(10, &["lic_1"]).replace("BLPR1", "BLP1"), &keys).is_none());
    assert!(parse(
        &mint_with("BLPR1", r#"{"iat":5,"ids":[]}"#),
        &["TGxAhmjlQ5D795-w0d1RqMVeQQ-PywzZf3SWma90D-k"]
    )
    .is_none());
    assert!(parse("junk", &keys).is_none());
    assert_eq!(newest(one.clone(), None), one);
}

struct Fake {
    refresh_to: Option<String>,
    calls: std::sync::Mutex<Vec<String>>,
}

impl service::Http for Fake {
    fn get(&self, url: &str) -> Result<(u16, String), String> {
        self.calls.lock().unwrap().push(format!("GET {url}"));
        Err("offline".into())
    }
    fn post(&self, url: &str, bearer: Option<&str>, json: &str) -> Result<(u16, String), String> {
        self.calls
            .lock()
            .unwrap()
            .push(format!("POST {url} bearer={} {json}", bearer.is_some()));
        match (&self.refresh_to, url.ends_with("/v1/licence/refresh")) {
            (Some(t), true) => Ok((200, format!(r#"{{"licence":"{t}"}}"#))),
            _ if url.ends_with("/v1/claim") => Ok((202, r#"{"status":"pending"}"#.into())),
            _ if url.ends_with("/v1/checkout") => Ok((
                200,
                r#"{"url":"https://checkout.stripe.com/c/pay/x","session_id":"cs_1"}"#.into(),
            )),
            _ => Err("offline".into()),
        }
    }
}

fn endpoint() -> super::endpoints::Endpoint {
    super::endpoints::Endpoint {
        name: "test".into(),
        base_url: "https://w.example".into(),
        keys: vec![pubkey()],
    }
}

#[test]
fn sync_refreshes_only_near_expiry_and_never_removes_on_failure() {
    let near = format!(
        r#"{{"v":1,"id":"lic_n","p":"blip-desktop","f":["pro"],"a":"a","iat":1,"exp":{}}}"#,
        NOW + 3600
    );
    let far = format!(
        r#"{{"v":1,"id":"lic_f","p":"blip-desktop","f":["pro"],"a":"a","iat":1,"exp":{}}}"#,
        NOW + 12 * 24 * 3600
    );
    let fresh = mint(&format!(
        r#"{{"v":1,"id":"lic_n2","p":"blip-desktop","f":["pro"],"a":"a","iat":1,"exp":{}}}"#,
        NOW + 14 * 24 * 3600
    ));
    let http = Fake {
        refresh_to: Some(fresh.clone()),
        calls: Default::default(),
    };
    // Near expiry: refreshed, with the old licence as bearer.
    assert_eq!(
        service::sync(&http, &endpoint(), Some(&mint(&near)), NOW),
        Some(fresh.clone())
    );
    assert!(http
        .calls
        .lock()
        .unwrap()
        .iter()
        .any(|c| c.contains("/v1/licence/refresh")
            && c.contains("bearer=true")
            && c.contains("blip-desktop")));
    // Far from expiry: nothing to do.
    let http = Fake {
        refresh_to: Some(fresh.clone()),
        calls: Default::default(),
    };
    assert_eq!(service::sync(&http, &endpoint(), Some(&mint(&far)), NOW), None);
    // Refresh answers a token that doesn't verify: ignored.
    let http = Fake {
        refresh_to: Some("BLP1.x.y".into()),
        calls: Default::default(),
    };
    assert_eq!(service::sync(&http, &endpoint(), Some(&mint(&near)), NOW), None);
    // Offline: nothing changes, and no token is not an error.
    let http = Fake {
        refresh_to: None,
        calls: Default::default(),
    };
    assert_eq!(service::sync(&http, &endpoint(), Some(&mint(&near)), NOW), None);
    assert_eq!(service::sync(&http, &endpoint(), None, NOW), None);
}

fn ends_at(exp: u64) -> String {
    mint(&format!(
        r#"{{"v":1,"id":"lic_x","p":"blip-desktop","f":["pro"],"a":"a","iat":1,"exp":{exp}}}"#
    ))
}

#[test]
fn sync_refreshes_a_licence_past_its_grace_for_as_long_as_the_service_does() {
    const DAY: u64 = 24 * 3600;
    let fresh = ends_at(NOW + 14 * DAY);
    let fake = || Fake {
        refresh_to: Some(fresh.clone()),
        calls: Default::default(),
    };
    for days in [1, 8, 29] {
        let old = ends_at(NOW - days * DAY);
        assert_eq!(
            service::sync(&fake(), &endpoint(), Some(&old), NOW),
            Some(fresh.clone()),
            "{days} days past its date"
        );
    }
    // Too old for the service, bought once, or not a licence: no refresh.
    for token in [ends_at(NOW - 31 * DAY), ends_at(0), "junk".to_string()] {
        let http = fake();
        assert_eq!(service::sync(&http, &endpoint(), Some(&token), NOW), None);
        assert!(!http.calls.lock().unwrap().iter().any(|c| c.contains("refresh")));
    }
}

#[test]
fn no_licence_and_no_purchase_means_no_call() {
    let http = Fake {
        refresh_to: Some(ends_at(0)),
        calls: Default::default(),
    };
    assert_eq!(service::sync(&http, &endpoint(), None, NOW), None);
    let (list, _) = checkouts("none");
    assert_eq!(list.claim(&http, &endpoint(), NOW), None);
    assert!(http.calls.lock().unwrap().is_empty());
}

/// Answers a checkout with `url` and a claim by its session: `paid…`, `gone…`, `down…`, or pending.
struct Till {
    url: String,
    asked: std::sync::Mutex<Vec<String>>,
}

fn till(url: &str) -> Till {
    Till {
        url: url.into(),
        asked: Default::default(),
    }
}

impl service::Http for Till {
    fn get(&self, _: &str) -> Result<(u16, String), String> {
        Err("offline".into())
    }
    fn post(&self, url: &str, _: Option<&str>, json: &str) -> Result<(u16, String), String> {
        if url.ends_with("/v1/checkout") {
            let body = serde_json::json!({ "url": self.url, "session_id": "cs_1" });
            return Ok((200, body.to_string()));
        }
        let body: serde_json::Value = serde_json::from_str(json).unwrap();
        let session = body["session_id"].as_str().unwrap().to_string();
        self.asked.lock().unwrap().push(session.clone());
        match session.trim_start_matches("cs_") {
            s if s.starts_with("paid") => Ok((200, format!(r#"{{"licence":"{}"}}"#, ends_at(0)))),
            s if s.starts_with("gone") => Ok((404, r#"{"error":"unknown_session"}"#.into())),
            s if s.starts_with("down") => Err("offline".into()),
            _ => Ok((202, r#"{"status":"pending"}"#.into())),
        }
    }
}

/// An empty list in its own file, and that file's path.
fn checkouts(name: &str) -> (super::checkouts::Checkouts, std::path::PathBuf) {
    let file = std::env::temp_dir().join(format!("blip-checkouts-{}-{name}.txt", std::process::id()));
    let _ = std::fs::remove_file(&file);
    (super::checkouts::Checkouts::at(file.clone()), file)
}

#[test]
fn a_checkout_paid_while_blip_was_closed_is_claimed_later() {
    let (list, file) = checkouts("restart");
    list.add("cs_open").unwrap();
    list.add("cs_paid").unwrap();
    drop(list);
    // The next start reads the same file, and an unpaid one does not hide the paid one.
    let list = super::checkouts::Checkouts::at(file);
    let http = till("");
    assert_eq!(list.claim(&http, &endpoint(), NOW), Some(ends_at(0)));
    assert_eq!(*http.asked.lock().unwrap(), ["cs_open", "cs_paid"]);
    // Still listed until the licence is stored; then it is cleared.
    assert_eq!(list.list(), ["cs_open", "cs_paid"]);
    list.clear();
    assert!(list.list().is_empty());
}

#[test]
fn a_checkout_is_dropped_only_when_the_service_no_longer_knows_it() {
    let (list, _) = checkouts("drop");
    for s in ["cs_gone", "cs_open", "cs_down", "cs_open"] {
        list.add(s).unwrap();
    }
    assert_eq!(list.claim(&till(""), &endpoint(), NOW), None);
    assert_eq!(list.list(), ["cs_down", "cs_open"], "nothing else lost");
    // A licence signed by another key is not taken, and the purchase is kept.
    list.add("cs_paid").unwrap();
    let mut other = endpoint();
    other.keys = vec!["TGxAhmjlQ5D795-w0d1RqMVeQQ-PywzZf3SWma90D-k".into()];
    assert_eq!(list.claim(&till(""), &other, NOW), None);
    assert_eq!(list.list().len(), 3);
    // The list stays short: the oldest goes first.
    for n in 0..5 {
        list.add(&format!("cs_{n}")).unwrap();
    }
    assert_eq!(list.list(), ["cs_0", "cs_1", "cs_2", "cs_3", "cs_4"]);
    list.clear();
}

#[test]
fn only_stripes_checkout_page_is_opened() {
    let page = "https://checkout.stripe.com/c/pay/cs_live_1#x";
    assert_eq!(
        service::checkout(&till(page), &endpoint(), "https://example.com")
            .unwrap()
            .url,
        page
    );
    for url in [
        "http://checkout.stripe.com/x",
        "https://checkout.stripe.com.example.com/x",
        "https://checkout.stripe.com@example.com/x",
        "https://checkout.stripe.com:8443/x",
        "https://example.com/checkout.stripe.com",
        "https://checkout.stripe.com/x y",
        "file:///etc/hosts",
        "",
    ] {
        assert!(
            service::checkout(&till(url), &endpoint(), "https://example.com").is_err(),
            "{url}"
        );
    }
}

#[test]
fn a_slow_refresh_does_not_replace_a_newer_key() {
    let l = LicenseProvider::with_keys(Some("old".into()), vec![pubkey()]);
    let asked = l.token();
    l.set_token(Some("entered meanwhile".into()));
    assert!(!l.replace_token(asked.as_deref(), "late answer"));
    assert_eq!(l.token().as_deref(), Some("entered meanwhile"));
    l.set_token(None);
    assert!(!l.replace_token(asked.as_deref(), "late answer"));
    assert_eq!(l.token(), None, "a removed key stays removed");
    l.set_token(asked.clone());
    assert!(l.replace_token(asked.as_deref(), "fresh"));
    assert_eq!(l.token().as_deref(), Some("fresh"));
}

#[test]
fn checkout_and_claim_speak_the_workers_protocol() {
    let http = Fake {
        refresh_to: None,
        calls: Default::default(),
    };
    let c = service::checkout(&http, &endpoint(), "https://example.com/back").unwrap();
    assert_eq!(
        (c.url.as_str(), c.session_id.as_str()),
        ("https://checkout.stripe.com/c/pay/x", "cs_1")
    );
    let calls = http.calls.lock().unwrap().clone();
    assert!(calls[0].contains(r#""product":"blip""#) && calls[0].contains(r#""plan":"pro""#));
    assert!(
        !calls[0].contains("price"),
        "no price is sent or shown by the app"
    );
    assert_eq!(
        service::claim(&http, &endpoint(), "cs_1").unwrap(),
        service::Claim::Pending
    );
    assert!(http
        .calls
        .lock()
        .unwrap()
        .last()
        .unwrap()
        .contains(r#""app":"blip-desktop""#));
}
