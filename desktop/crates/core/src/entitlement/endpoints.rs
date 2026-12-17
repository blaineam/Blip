//! The licensing Worker's address and pinned public keys, read from `endpoints.json` (a copy of
//! the Licensing repo's `clients/endpoints.json`: one switch for every client). `active` ("live") picks the
//! environment; `LICENSING_ENV=test|live` overrides it in debug and test builds only. Licences are verified offline against the
//! pinned keys, never against whatever a server says.

use serde::Deserialize;
use std::collections::BTreeMap;

const RAW: &str = include_str!("endpoints.json");

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Environment {
    pub base_url: String,
    pub public_keys: Vec<String>,
}

/// The environment in force: its address and the keys a licence must verify against.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Endpoint {
    pub name: String,
    pub base_url: String,
    pub keys: Vec<String>,
}

#[derive(Deserialize)]
struct File {
    active: String,
    environments: BTreeMap<String, Environment>,
}

/// Picks `env` (or the file's `active`) out of `raw`.
pub fn parse(raw: &str, env: Option<&str>) -> Option<Endpoint> {
    let file: File = serde_json::from_str(raw).ok()?;
    let name = env
        .filter(|e| file.environments.contains_key(*e))
        .unwrap_or(&file.active);
    let e = file.environments.get(name)?;
    Some(Endpoint {
        name: name.to_string(),
        base_url: e.base_url.trim_end_matches('/').to_string(),
        keys: e.public_keys.clone(),
    })
}

/// The override applies only to debug and test builds. A release build always uses the file's
/// `active` environment, so a shipped app can never be pointed at the test service or its key.
pub fn resolve(raw: &str, over: Option<&str>, allow_override: bool) -> Option<Endpoint> {
    parse(raw, if allow_override { over } else { None })
}

pub fn active() -> Endpoint {
    let over = std::env::var("LICENSING_ENV").ok();
    resolve(RAW, over.as_deref(), cfg!(debug_assertions) || cfg!(test))
        .expect("endpoints.json is valid (checked by a test)")
}
