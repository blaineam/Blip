//! The signed revocation list: `BLPR1.<base64url {"iat":int,"ids":[…]}>.<signature>`. Only the
//! newest validly signed list is kept (a list whose `iat` is not strictly newer is ignored, so an
//! old list can't un-revoke and a forged one is ignored). A missing or failed fetch never locks
//! anyone out; revocation only ever adds ids.

use super::license::{any_key_verifies, b64url_decode, PREFIX};
use ed25519_dalek::Signature;
use serde::Deserialize;

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Revocations {
    pub iat: u64,
    pub ids: Vec<String>,
}

#[derive(Deserialize)]
struct Body {
    #[serde(default)]
    iat: u64,
    #[serde(default)]
    ids: Vec<String>,
}

fn list_prefix() -> String {
    format!("{}R1", &PREFIX[..PREFIX.len() - 1])
}

/// Parses and verifies a list text against `keys`; `None` when it is not a validly signed list.
pub fn parse(text: &str, keys: &[&str]) -> Option<Revocations> {
    let mut parts = text.trim().split('.');
    let (Some(prefix), Some(payload), Some(sig), None) =
        (parts.next(), parts.next(), parts.next(), parts.next())
    else {
        return None;
    };
    if prefix != list_prefix() {
        return None;
    }
    let sig: [u8; 64] = b64url_decode(sig)?.try_into().ok()?;
    let signed = format!("{prefix}.{payload}");
    if !any_key_verifies(keys, signed.as_bytes(), &Signature::from_bytes(&sig)) {
        return None;
    }
    let body: Body = serde_json::from_slice(&b64url_decode(payload)?).ok()?;
    Some(Revocations {
        iat: body.iat,
        ids: body.ids,
    })
}

/// Keeps `incoming` only when it is strictly newer than `current`.
pub fn newest(current: Revocations, incoming: Option<Revocations>) -> Revocations {
    match incoming {
        Some(i) if i.iat > current.iat => i,
        _ => current,
    }
}

fn file() -> std::path::PathBuf {
    crate::paths::data_dir().join("license.revocations")
}

/// The stored list (re-verified against the pinned keys each time, so a tampered file is ignored).
pub fn load() -> Revocations {
    let env = super::endpoints::active();
    let keys: Vec<&str> = env.keys.iter().map(String::as_str).collect();
    std::fs::read_to_string(file())
        .ok()
        .and_then(|t| parse(&t, &keys))
        .unwrap_or_default()
}

/// Stores `text` when it is a validly signed list newer than the stored one. True when it was kept.
pub fn accept(text: &str) -> bool {
    let env = super::endpoints::active();
    let keys: Vec<&str> = env.keys.iter().map(String::as_str).collect();
    let current = load();
    let incoming = parse(text, &keys);
    if !incoming.as_ref().is_some_and(|i| i.iat > current.iat) {
        return false;
    }
    crate::paths::write_atomic(&file(), text.trim().as_bytes()).is_ok()
}
