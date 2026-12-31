//! Offline license keys: `BLP1.<base64url JSON claims>.<base64url Ed25519 signature>`.
//!
//! Issued by the shared licensing Worker (the Licensing repo, docs/LICENCE-FORMAT.md) and verified
//! here offline against the public keys pinned in `endpoints.json`. The signature covers the ASCII
//! text `BLP1.<payload>`, so a token minted for another product can never be replayed here. A
//! licence is short-lived (the Worker mints 14 days) and refreshed in the background; a failed
//! refresh never locks anyone out before `exp` plus a 7-day grace.

use ed25519_dalek::{Signature, VerifyingKey};
use serde::Deserialize;

pub const PREFIX: &str = "BLP1";
/// The catalog product id (what the Worker's `p`-less endpoints are keyed by).
pub const PRODUCT: &str = "blip";
/// The client app this build is: a licence's `p` claim must equal it. The Windows and Linux
/// direct builds are `blip-desktop`; the Android direct APK is `blip-android`.
pub const APP: &str = "blip-desktop";
/// How long a licence keeps unlocking after `exp` when it can't be refreshed (offline).
pub const GRACE_SECS: u64 = 7 * 24 * 3600;

/// The licensing Worker's licence claims (docs/LICENCE-FORMAT.md in the Licensing repo).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Claims {
    pub v: u32,
    /// The licence id (`lic_…`), the unit of revocation.
    pub id: String,
    /// The client app the licence is for.
    pub p: String,
    /// The features it unlocks (`pro`, or `all`).
    #[serde(default)]
    pub f: Vec<String>,
    /// The account id; binds the licence to an account, never a device.
    #[serde(default)]
    pub a: String,
    #[serde(default)]
    pub iat: u64,
    /// Expiry, Unix seconds; 0 = never.
    #[serde(default)]
    pub exp: u64,
    /// A masked holder hint such as `j***@example.com`, for display.
    #[serde(default)]
    pub h: Option<String>,
}

/// A licence that unlocks, and whether it is past `exp` and living on the offline grace.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Verified {
    pub claims: Claims,
    pub grace: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LicenseError {
    /// Not three dot-separated parts, bad base64url, or unreadable claims.
    Malformed,
    /// A token for another product or app (for example `ESL1`).
    WrongProduct,
    /// The signature doesn't verify against any pinned key.
    BadSignature,
    /// Past `exp` and past the offline grace.
    Expired,
    /// On the signed revocation list.
    Revoked,
}

impl LicenseError {
    /// English UI text (also the i18n key).
    pub fn message(self) -> &'static str {
        match self {
            LicenseError::Expired => "That license key has expired.",
            LicenseError::Revoked => "That license key has been revoked.",
            _ => "That license key isn't valid for Blip.",
        }
    }
}

/// Strict base64url: URL-safe alphabet, no padding, canonical (unused trailing bits are zero).
pub fn b64url_decode(s: &str) -> Option<Vec<u8>> {
    let val = |c: u8| -> Option<u32> {
        match c {
            b'A'..=b'Z' => Some((c - b'A') as u32),
            b'a'..=b'z' => Some((c - b'a') as u32 + 26),
            b'0'..=b'9' => Some((c - b'0') as u32 + 52),
            b'-' => Some(62),
            b'_' => Some(63),
            _ => None,
        }
    };
    let bytes = s.as_bytes();
    if bytes.len() % 4 == 1 {
        return None;
    }
    let mut out = Vec::with_capacity(bytes.len() * 3 / 4);
    for chunk in bytes.chunks(4) {
        let mut acc = 0u32;
        for &c in chunk {
            acc = (acc << 6) | val(c)?;
        }
        match chunk.len() {
            4 => out.extend_from_slice(&[(acc >> 16) as u8, (acc >> 8) as u8, acc as u8]),
            3 => {
                if acc & 0b11 != 0 {
                    return None;
                }
                out.extend_from_slice(&[(acc >> 10) as u8, (acc >> 2) as u8]);
            }
            2 => {
                if acc & 0b1111 != 0 {
                    return None;
                }
                out.push((acc >> 4) as u8);
            }
            _ => return None,
        }
    }
    Some(out)
}

/// Verifies `token` against `keys` (base64url public keys) at time `now` (Unix seconds), in the
/// order the format fixes: shape, signature, claims, app, revocation, expiry (then grace).
pub fn verify_with(
    token: &str,
    keys: &[&str],
    now: u64,
    revoked: &[String],
) -> Result<Verified, LicenseError> {
    let token = token.trim();
    let mut parts = token.split('.');
    let (Some(prefix), Some(payload), Some(sig), None) =
        (parts.next(), parts.next(), parts.next(), parts.next())
    else {
        return Err(LicenseError::Malformed);
    };
    if prefix != PREFIX {
        // Another product's key (ESL1, …) is a wrong-product error, anything else is malformed.
        return Err(
            if prefix.len() == 4 && prefix.ends_with('1') && prefix.bytes().all(|b| b.is_ascii_alphanumeric())
            {
                LicenseError::WrongProduct
            } else {
                LicenseError::Malformed
            },
        );
    }
    let sig_bytes = b64url_decode(sig).ok_or(LicenseError::Malformed)?;
    let sig: [u8; 64] = sig_bytes.try_into().map_err(|_| LicenseError::Malformed)?;
    let signature = Signature::from_bytes(&sig);
    let signed = format!("{PREFIX}.{payload}");
    if !any_key_verifies(keys, signed.as_bytes(), &signature) {
        return Err(LicenseError::BadSignature);
    }
    let claims_json = b64url_decode(payload).ok_or(LicenseError::Malformed)?;
    let claims: Claims = serde_json::from_slice(&claims_json).map_err(|_| LicenseError::Malformed)?;
    if claims.v != 1 || claims.id.is_empty() || claims.a.is_empty() {
        return Err(LicenseError::Malformed);
    }
    if claims.p != APP || !claims.f.iter().any(|f| f == "pro" || f == "all") {
        return Err(LicenseError::WrongProduct);
    }
    if revoked.contains(&claims.id) {
        return Err(LicenseError::Revoked);
    }
    if claims.exp == 0 || now < claims.exp {
        return Ok(Verified { claims, grace: false });
    }
    if now < claims.exp + GRACE_SECS {
        return Ok(Verified { claims, grace: true });
    }
    Err(LicenseError::Expired)
}

pub(crate) fn any_key_verifies(keys: &[&str], message: &[u8], signature: &Signature) -> bool {
    keys.iter().any(|k| {
        b64url_decode(k)
            .and_then(|b| <[u8; 32]>::try_from(b).ok())
            .and_then(|b| VerifyingKey::from_bytes(&b).ok())
            .is_some_and(|key| key.verify_strict(message, signature).is_ok())
    })
}

pub fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Verifies against the pinned keys of the active environment and the stored revocation list, now.
pub fn verify(token: &str) -> Result<Verified, LicenseError> {
    let env = super::endpoints::active();
    let keys: Vec<&str> = env.keys.iter().map(String::as_str).collect();
    verify_with(token, &keys, now_secs(), &super::revocation::load().ids)
}

/// Where the entered key is kept (next to settings; honours `BLIP_DATA_DIR`).
pub fn key_file() -> std::path::PathBuf {
    crate::paths::data_dir().join("license.key")
}

pub fn load_key() -> Option<String> {
    let s = std::fs::read_to_string(key_file()).ok()?;
    let s = s.trim();
    (!s.is_empty()).then(|| s.to_string())
}

pub fn save_key(token: &str) -> std::io::Result<()> {
    crate::paths::write_atomic(&key_file(), token.trim().as_bytes())
}

pub fn remove_key() {
    let _ = std::fs::remove_file(key_file());
}

/// The checkout that was opened and not claimed yet, so a payment made after Blip was closed can
/// still be claimed. Its own file: it is no key and unlocks nothing.
fn session_file() -> std::path::PathBuf {
    crate::paths::data_dir().join("checkout.session")
}

pub fn load_session() -> Option<String> {
    read_session(&session_file())
}

pub fn save_session(session: Option<&str>) {
    write_session(&session_file(), session);
}

fn read_session(file: &std::path::Path) -> Option<String> {
    let s = std::fs::read_to_string(file).ok()?;
    let s = s.trim();
    (!s.is_empty()).then(|| s.to_string())
}

fn write_session(file: &std::path::Path, session: Option<&str>) {
    let _ = match session {
        Some(s) => crate::paths::write_atomic(file, s.trim().as_bytes()),
        None => std::fs::remove_file(file),
    };
}

#[cfg(test)]
mod session_tests {
    use super::*;

    #[test]
    fn an_open_checkout_outlives_the_app_until_it_is_claimed() {
        let dir = std::env::temp_dir().join(format!("blip-session-{}", std::process::id()));
        let file = dir.join("checkout.session");
        std::fs::create_dir_all(&dir).unwrap();
        assert_eq!(read_session(&file), None);
        write_session(&file, Some("cs_1"));
        assert_eq!(read_session(&file).as_deref(), Some("cs_1"));
        write_session(&file, None);
        assert_eq!(read_session(&file), None);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
