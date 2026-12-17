//! The licensing Worker's public endpoints, as a client uses them: buy (`/v1/checkout`), claim a
//! paid session (`/v1/claim`), refresh (`/v1/licence/refresh`) and fetch the signed revocation
//! list. Behind a small transport trait so tests run without a network. Nothing here ever removes
//! a stored licence: a failed call leaves the person exactly as they were.

use super::endpoints::Endpoint;
use super::license::{self, APP, PRODUCT};

/// One HTTP exchange: `(status, body)`, or an error text for a transport failure.
pub trait Http {
    fn get(&self, url: &str) -> Result<(u16, String), String>;
    fn post(&self, url: &str, bearer: Option<&str>, json: &str) -> Result<(u16, String), String>;
}

/// The real transport (ureq, the same TLS setup as the speed test).
pub struct Net;

impl Http for Net {
    fn get(&self, url: &str) -> Result<(u16, String), String> {
        let agent: ureq::Agent = crate::http_agent().http_status_as_error(false).build().into();
        let mut r = agent.get(url).call().map_err(|e| e.to_string())?;
        let status = r.status().as_u16();
        Ok((status, r.body_mut().read_to_string().map_err(|e| e.to_string())?))
    }

    fn post(&self, url: &str, bearer: Option<&str>, json: &str) -> Result<(u16, String), String> {
        let agent: ureq::Agent = crate::http_agent().http_status_as_error(false).build().into();
        let mut req = agent.post(url).header("Content-Type", "application/json");
        if let Some(b) = bearer {
            req = req.header("Authorization", &format!("Bearer {b}"));
        }
        let mut r = req.send(json).map_err(|e| e.to_string())?;
        let status = r.status().as_u16();
        Ok((status, r.body_mut().read_to_string().map_err(|e| e.to_string())?))
    }
}

fn json_str(body: &str, key: &str) -> Option<String> {
    serde_json::from_str::<serde_json::Value>(body)
        .ok()?
        .get(key)?
        .as_str()
        .map(str::to_string)
}

/// A started checkout: open `url`, then claim `session_id`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Checkout {
    pub url: String,
    pub session_id: String,
}

/// Starts the one-time Blip Pro checkout. The price is shown on Stripe's page, never in the app.
pub fn checkout(http: &dyn Http, ep: &Endpoint, return_url: &str) -> Result<Checkout, String> {
    let body = serde_json::json!({
        "product": PRODUCT, "plan": "pro", "success_url": return_url, "cancel_url": return_url,
    })
    .to_string();
    let (status, text) = http.post(&format!("{}/v1/checkout", ep.base_url), None, &body)?;
    if status != 200 {
        return Err(format!("checkout failed ({status})"));
    }
    match (json_str(&text, "url"), json_str(&text, "session_id")) {
        (Some(url), Some(session_id)) => Ok(Checkout { url, session_id }),
        _ => Err("checkout answered without a link".into()),
    }
}

/// What claiming a checkout session found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Claim {
    /// A licence token, still to be verified against the pinned keys.
    Licence(String),
    /// The payment has not been confirmed yet; ask again shortly.
    Pending,
}

pub fn claim(http: &dyn Http, ep: &Endpoint, session_id: &str) -> Result<Claim, String> {
    let body = serde_json::json!({ "session_id": session_id, "app": APP }).to_string();
    let (status, text) = http.post(&format!("{}/v1/claim", ep.base_url), None, &body)?;
    match status {
        200 => json_str(&text, "licence")
            .map(Claim::Licence)
            .ok_or_else(|| "claim answered without a licence".into()),
        202 => Ok(Claim::Pending),
        s => Err(format!("claim failed ({s})")),
    }
}

/// Trades the current licence for a fresh one.
pub fn refresh(http: &dyn Http, ep: &Endpoint, token: &str) -> Result<String, String> {
    let body = serde_json::json!({ "app": APP }).to_string();
    let (status, text) = http.post(
        &format!("{}/v1/licence/refresh", ep.base_url),
        Some(token.trim()),
        &body,
    )?;
    if status != 200 {
        return Err(format!("refresh failed ({status})"));
    }
    json_str(&text, "licence").ok_or_else(|| "refresh answered without a licence".into())
}

pub fn fetch_revocations(http: &dyn Http, ep: &Endpoint) -> Result<String, String> {
    let (status, text) = http.get(&format!("{}/v1/revocations/{PRODUCT}", ep.base_url))?;
    if status != 200 {
        return Err(format!("revocations failed ({status})"));
    }
    Ok(text)
}

/// Seconds before expiry at which a licence is refreshed in the background.
pub const REFRESH_WINDOW_SECS: u64 = 7 * 24 * 3600;

/// One background pass: take the newest revocation list, then refresh the stored licence when it
/// is within a week of expiry (or already in grace). Returns the new token when it was replaced.
/// Every failure is silent: a licence is never removed here.
pub fn sync(http: &dyn Http, ep: &Endpoint, token: Option<&str>, now: u64) -> Option<String> {
    if let Ok(list) = fetch_revocations(http, ep) {
        super::revocation::accept(&list);
    }
    let token = token?;
    let keys: Vec<&str> = ep.keys.iter().map(String::as_str).collect();
    let revoked = super::revocation::load().ids;
    let v = license::verify_with(token, &keys, now, &revoked).ok()?;
    let due = v.claims.exp != 0 && now + REFRESH_WINDOW_SECS >= v.claims.exp;
    if !due {
        return None;
    }
    let fresh = refresh(http, ep, token).ok()?;
    license::verify_with(&fresh, &keys, now, &revoked).ok()?;
    Some(fresh)
}
