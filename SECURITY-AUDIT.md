# Security Audit

- **Last audit:** 2026-12-13 (AI-assisted, Claude, iterative loop)
- **Audited commit:** 4482332df6e1bce2aaf1a9e2e0d2667ef6281a7b
- **Result:** clean with accepted risks
- **Method:** see AUDIT-PROMPT.md template (checklist + fix-until-clean loop)

## Findings fixed
| # | Severity | Area | Summary | Fix commit |
|---|----------|------|---------|------------|
| 1 | Medium | Auth / helper IPC | The helper's loopback TCP port was authenticated by a TOTP whose key came only from a public compiled-in seed (and the 6-digit code space has no rate limit), so any local process, sandboxed apps and other users included, could mint valid tokens and read the process/network snapshot, kill processes or start traceroute. The HMAC key now also mixes in a random 32-byte per-install key (`bliphelper_key`, mode 0600, in the shared container). Shared/TOTP.swift | see git log (`security:` TOTP) |
| 2 | Medium | Supply chain | serde_json 1.0.154 had three RustSec advisories (stack overflow on untrusted input, RawValue validation skip, non-UTF-8 error). Lockfile moved to 1.0.157; yanked serde 1.0.229 moved to 1.0.230. | see git log (`security:` serde_json) |
| 3 | Low | Transport | iOS set `NSAllowsArbitraryLoads`, so any URL could be loaded over plain HTTP. Removed: plain HTTP is now limited to the local network (`NSAllowsLocalNetworking`: IP literals, `.local`, single-label names). The self-hosted speed test server address defaults to https:// for public names and refuses an explicit http:// to one; the OpenSpeedTest widget is https only. Test: testServerAddressDefaultsAndRefusals (compiled-only locally, typechecked helper run standalone). | 7f2191a |
| 4 | Info | Supply chain | `Casks/blip.rb` in this repo was a stale 1.8.0 cask with `sha256 :no_check`; removed. The published cask in blaineam/homebrew-tap pins the real SHA-256 per release (verified equal to the v2.0.14 asset digest). | 7f2191a |
| 5 | Low | CI supply chain | 12 third-party and first-party actions across 17 workflows were pinned by mutable tag. All are now pinned to the commit the tag pointed at on 2026-12-13, with the tag as a comment; Dependabot (github-actions) updates SHA pins. | afb1c20 |
| 6 | Low | Data exposure | Android `allowBackup="true"` let Auto Backup and `adb backup` copy settings, saved speed-test server addresses and history off the device. Set to false (history and settings no longer restore on a new phone). | 4482332 |

## Accepted risks (do not re-raise)
- The direct (non-App-Store) Mac build and Blip Helper are not sandboxed, and the helper can signal the user's own processes: that is the product (process kill, traceroute, keep-awake).
- Blip Helper runs as the logged-in user, not root, so a caller of its port gains nothing beyond what that user can already do.
- Remaining cargo-audit output is "unmaintained" notices (chrono, zbus_names, zvariant) with no patched version.

## Owner action required
- Branch protection is the owner's call (not changed).

## History
| Date | Commit | Passes | Result |
|------|--------|--------|--------|
| 2026-12-09 | ad4c4723ebf8df8489533fd9ef5ea38ea6b2df17 | 2 | clean with accepted risks |
| 2026-12-13 | 7f2191a | 1 | clean with accepted risks (iOS tests not run locally) |
| 2026-12-13 | afb1c20 | 1 | clean with accepted risks (actions pinned) |
| 2026-12-13 | 4482332 | 1 | clean with accepted risks (allowBackup off) |
