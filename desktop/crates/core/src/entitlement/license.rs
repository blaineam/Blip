//! Offline license keys: `BLP1.<base64url JSON claims>.<base64url Ed25519 signature>`.
//!
//! Same shape as Enter Space Light's `ESL1` keys, signed by the same issuer. The signature covers
//! the ASCII text `BLP1.<payload>`, so a token minted for another product can never be replayed
//! here (its prefix differs). No account, no network.

use ed25519_dalek::{Signature, VerifyingKey};
use serde::Deserialize;

pub const PREFIX: &str = "BLP1";
pub const PRODUCT: &str = "blip";

/// Issuer public keys (base64url, raw 32 bytes). More than one so a key can be rotated.
pub const PUBLIC_KEYS: &[&str] = &["SigdiZ4tG9fr8ChOcbqfGXfmQS3iuk92VtxJw0GGdJ4"];

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Claims {
    pub v: u32,
    pub id: String,
    pub p: String,
    pub f: String,
    pub iat: u64,
    #[serde(default)]
    pub exp: Option<u64>,
    #[serde(default)]
    pub h: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LicenseError {
    /// Not three dot-separated parts, bad base64url, or unreadable claims.
    Malformed,
    /// A token for another product or another format (for example `ESL1`).
    WrongProduct,
    /// The signature doesn't verify against any embedded key.
    BadSignature,
    Expired,
}

impl LicenseError {
    /// English UI text (also the i18n key).
    pub fn message(self) -> &'static str {
        match self {
            LicenseError::Expired => "That license key has expired.",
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

/// Verifies `token` against `keys` (base64url public keys) at time `now` (Unix seconds).
pub fn verify_with(token: &str, keys: &[&str], now: u64) -> Result<Claims, LicenseError> {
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
    let claims_json = b64url_decode(payload).ok_or(LicenseError::Malformed)?;
    let signed = format!("{PREFIX}.{payload}");
    let verified = keys.iter().any(|k| {
        b64url_decode(k)
            .and_then(|b| <[u8; 32]>::try_from(b).ok())
            .and_then(|b| VerifyingKey::from_bytes(&b).ok())
            .is_some_and(|key| key.verify_strict(signed.as_bytes(), &signature).is_ok())
    });
    if !verified {
        return Err(LicenseError::BadSignature);
    }
    let claims: Claims = serde_json::from_slice(&claims_json).map_err(|_| LicenseError::Malformed)?;
    if claims.v != 1 || claims.id.is_empty() {
        return Err(LicenseError::Malformed);
    }
    if claims.p != PRODUCT {
        return Err(LicenseError::WrongProduct);
    }
    if claims.f != "pro" && claims.f != "all" {
        return Err(LicenseError::WrongProduct);
    }
    if claims.exp.is_some_and(|e| e <= now) {
        return Err(LicenseError::Expired);
    }
    Ok(claims)
}

pub fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Verifies against the embedded issuer keys, now.
pub fn verify(token: &str) -> Result<Claims, LicenseError> {
    verify_with(token, PUBLIC_KEYS, now_secs())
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
