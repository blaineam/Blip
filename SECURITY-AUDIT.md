# Security Audit

- **Last audit:** 2026-12-09 (AI-assisted, Claude, iterative loop)
- **Audited commit:** ad4c4723ebf8df8489533fd9ef5ea38ea6b2df17
- **Result:** clean with accepted risks
- **Method:** see AUDIT-PROMPT.md template (checklist + fix-until-clean loop)

## Findings fixed
| # | Severity | Area | Summary | Fix commit |
|---|----------|------|---------|------------|
| 1 | Medium | Auth / helper IPC | The helper's loopback TCP port was authenticated by a TOTP whose key came only from a public compiled-in seed (and the 6-digit code space has no rate limit), so any local process, sandboxed apps and other users included, could mint valid tokens and read the process/network snapshot, kill processes or start traceroute. The HMAC key now also mixes in a random 32-byte per-install key (`bliphelper_key`, mode 0600, in the shared container). Shared/TOTP.swift | see git log (`security:` TOTP) |
| 2 | Medium | Supply chain | serde_json 1.0.154 had three RustSec advisories (stack overflow on untrusted input, RawValue validation skip, non-UTF-8 error). Lockfile moved to 1.0.157; yanked serde 1.0.229 moved to 1.0.230. | see git log (`security:` serde_json) |

## Accepted risks (do not re-raise)
- The direct (non-App-Store) Mac build and Blip Helper are not sandboxed, and the helper can signal the user's own processes: that is the product (process kill, traceroute, keep-awake).
- Blip Helper runs as the logged-in user, not root, so a caller of its port gains nothing beyond what that user can already do.
- Remaining cargo-audit output is "unmaintained" notices (chrono, zbus_names, zvariant) with no patched version.

## Owner action required
- iOS `NSAllowsArbitraryLoads` (BlipMobile/Resources/Info.plist) exists so the speed test can reach a user-entered plain-HTTP server. Consider replacing it with `NSAllowsLocalNetworking` only if off-LAN HTTP servers need not be supported (behaviour change, App Review justification).
- Casks/blip.rb pins version 1.8.0 with `sha256 :no_check`; if the cask is published to a tap, pin the real checksum per release.
- Third-party GitHub Actions (softprops/action-gh-release, reactivecircus/android-emulator-runner) are pinned by major tag, not SHA; Dependabot updates them weekly. Pin to SHAs if you want a stricter posture.
- Android `allowBackup="true"`: app data is small; set false if any sensitive data is ever stored.
- Branch protection is the owner's call (not changed).

## History
| Date | Commit | Passes | Result |
|------|--------|--------|--------|
| 2026-12-09 | ad4c4723ebf8df8489533fd9ef5ea38ea6b2df17 | 2 | clean with accepted risks |
