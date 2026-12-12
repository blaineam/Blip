# Blip for Windows and Linux: port ledger

Rust workspace: native metrics (Win32 on Windows; /proc, /sys and D-Bus on Linux), egui UI,
tray icon, no admin/root anywhere.

## Layout
- `crates/core`: models, formatting, history, recommendations, grades, MTR stats, BenchKit
  (frozen Blip 2.0 references), OpenSpeedTest tester (+ `ExternalRun` for the public widget),
  uncached disk test, GeoIP, settings (Mac keys), metric catalog (Mac ids), Markdown export,
  i18n (`tools/gen_strings.py`: Mac catalog + `tools/desktop_strings.json`).
- `crates/platform`: `Sampler` (sysinfo base + `win/` overrides), pinger, MTR, Keep Awake, kill,
  autostart, fonts, exe icons. `win/`: pdh, icmp, adapters (+WLAN, metered), battery IOCTLs,
  storage (NVMe health log with zero-access handle), gpu (DXGI + PDH + NVML), d3d (bench GEMM),
  power (request, lid override with crash restore, jiggle), system, process, icons.
  `tests/windows_live.rs` exercises every source on a real Windows runner.
- `crates/platform/src/linux/`: procfs (CPU split, meminfo, diskstats, PSI, zram), hwmon
  (CPU/GPU/drive temps, fan RPM, clocks, Intel + Pi throttling), gpu (amdgpu, i915/xe RC6,
  Pi V3D gpu_stats, NVML via dlopen), gpubench (WGSL GEMM on wgpu Vulkan/GLES), storage
  (/sys/block + UDisks2 NVMe/ATA SMART), netinfo (route, DNS, NetworkManager SSID/signal/
  metered), icmp (ping sockets + IP_RECVERR traceroute), power (logind inhibitor fd, portal /
  ScreenSaver idle inhibit, XTest jiggle, `_NET_WORKAREA`), system (DMI / device tree / Steam
  Deck names, ARM core names, hybrid topology, XDG autostart, fontconfig, SNI host check),
  icons (.desktop → hicolor PNG). `tests/linux_live.rs` runs on Linux CI.
- `linux/`: `.desktop` entry, hicolor icons (from `app/res/blip.ico`), per-user `install.sh`,
  tarball README and prerelease notes.
- `app`: `Blip.exe` (tray app) + `blip-cli.exe`. `app.rs` shell, `popover.rs`, `panels/`,
  `settings_ui.rs`, `tray.rs` (bars/numbers/logo icons), `publictest.rs` (hidden WebView2),
  `screens.rs` offscreen renders (`BLIP_SHOTS_DIR=… cargo test -p blip-desktop render`),
  `demo.rs` sample data.

## Dev loop (macOS host)
- Toolchain: rustup's cargo first in PATH (`export PATH=$HOME/.cargo/bin:$PATH` — Homebrew's
  rust has no cross targets); `CARGO_TARGET_DIR` outside iCloud.
- `cargo clippy --workspace --all-targets --target x86_64-pc-windows-msvc -- -D warnings`
  (and `aarch64-pc-windows-msvc`, and the host) — all must be clean.
- Linux via zig (`brew install zig`, `cargo install cargo-zigbuild`):
  `cargo-zigbuild clippy --workspace --all-targets --target x86_64-unknown-linux-gnu.2.28 -- -D warnings`
  (and `aarch64-…`); `cargo-zigbuild zigbuild --release --target <t>.2.28 -p blip-desktop`
  builds the shipping binaries. Their only DT_NEEDED is glibc; X11/Wayland/GL/Vulkan/NVML are
  dlopened.
- `cargo test --workspace` on the host; Windows and Linux behaviour are verified by
  `windows.yml` and `linux.yml` (dispatch them: pushes carry `[ci skip]` because Blip's Xcode
  Cloud builds every main push).
- `cargo fmt --all`, `python3 tools/gen_strings.py` after adding UI strings.

## Microsoft Store package
`msix/AppxManifest.xml` + `msix/pack.ps1` (Windows SDK `makeappx`). `windows.yml` packs both
architectures, registers each package and checks package detection, the `blip-cli` alias and the
startup task, then uploads `Blip-windows-store-bundle` (`.msixbundle`, unsigned: the Store signs it).
The Store name is **Blip System Monitor** ("Blip" is taken; Store ID 9NQL1M5QNMPD).
The identity comes from the repository variables `BLIP_MSIX_NAME`, `BLIP_MSIX_PUBLISHER` and
`BLIP_MSIX_PUBLISHER_DISPLAY` (Partner Center › Product identity); without them it is a
development identity the Store would refuse. The Store needs a higher X.Y.Z for each update.
Packaged behaviour is `blip_platform::is_packaged()` (`crates/platform/src/win/package.rs`).

## Line quality (iperf3)
`crates/core/src/linetest/`: a std-only iperf3 client (`iperf3.rs`, control + N data streams, TCP/UDP,
both directions; retransmits from `TCP_INFO` on Linux/Android, unknown elsewhere), link lookup
(`link.rs`: interface list + sysfs duplex), the pure verdict (`verdict.rs`; same thresholds and finding
codes as the Swift side) and the runner (`mod.rs`: link, latency, TCP down/up, UDP up/down). Tests run
against an in-process mock iperf3 server (`iperf3/mock.rs`). `blip-cli line-test <host>` (exit 0 pass,
2 marginal/host-limited, 1 not qualified, 3 error), a "Line quality" section in the Network panel, and
the Android `lineTest` JNI entry (JSON in/out, blocking; no Kotlin UI). Real-server traps handled:
stock `iperf3 -s` refuses/denies connections for ~1 s after each test (retried for ~6 s once one test
has worked); data sockets must stay open until the results exchange is over (closing them early makes
the server reset the control connection); latency uses ICMP (`blip_platform::ping`), because TCP probes
to 5201 make the server drop its queued connections. UI strings fall back to English until
`tools/desktop_strings.json` gets translations for the new keys (gen_strings.py needs all 8 languages).

## Blip Pro (optional paid unlock)
Spec: `docs/PRO.md` (owner policy 2026-12-10: free = the basic monitor, everything else is Pro, **no grandfathering**).
`crates/core/src/entitlement/`: `features.rs` (the one feature table, 11 ids, `paid` flips a feature free;
`CLI_COMMANDS`), `license.rs` (offline `BLP1.<claims>.<sig>` Ed25519 keys, strict base64url, the signature
covers the `BLP1.` prefix so `ESL1` can't be replayed; key kept in `<data dir>/license.key`), `mod.rs`
(`Provider` trait, `Entitlement` = union of providers + cached answer, `LicenseProvider`, `StoreProvider`,
`apply_locks`, the CLI gate), `allowance.rs` (`SpeedAllowance`: 2 internet + 2 disk speed tests per local
calendar day, Pro unlimited; pure, the caller passes `YYYY-MM-DD`; stored in `<data dir>/speed-allowance.json`,
which honours `BLIP_DATA_DIR`), `migration.rs` (pure: `features_in_use`, `should_prompt`, `turn_off`).
Add the Miller Suite later as one more `Provider` in `Entitlement::standard`; no gate changes.

Gates (feature -> where; each is checked at the entry point and again in the `Shared` model method):
- `speedTests`: `state.rs` `start_speed_test` / `start_disk_test` / `consume_speed`; the Run buttons in
  `panels/network.rs` and `panels/disk.rs` become the "You have used today's 2 free speed tests." message plus
  an Unlock button (`pro_ui::speed_limit_row`). `blip-cli speedtest|disktest` are Pro.
- `scheduledTests`: `apply_locks` (auto-run off), `pro_ui::feature_checkbox` in both panels and Settings.
- `cableSpeedTest`: the Line quality block in `panels/network.rs` + `Shared::start_line_test`.
- `traceroute`: the Traceroute block in `panels/network.rs`, `Shared::start_trace`, `panels/map.rs`, Settings
  › Traceroute Map, GeoIP refresh (`apply_locks`).
- `keepAwake`: `panels/system.rs::awake`, `Shared::start_awake`, `housekeeping` releases a session without Pro.
- `driveHealth`: the Drive Health section of `panels/disk.rs` and the drive temperatures in the thermal panel.
- `externalDisks`: `panels/disk.rs` lists the system volume only; `state::disk_target` ignores a test folder on
  another volume (`state::external_mounts`).
- `customColors`: Settings › Colors (Monochrome and Custom locked), `apply_locks` clears the colour.
- `historyExport`: `export::markdown_file` (the popover's Share a snapshot).
- `automation`: every `blip-cli` command except help / `--version` / `license` / `--demo` prints the Pro text
  and exits 2 (`Entitlement::cli_gate`).
- `processControl`: the End button in `widgets::process_row` and `Shared::kill_process`.
Migration: on the first sample (and, in a Store build, after the Store answered) `Shared::check_migration`
asks `migration::features_in_use`; if not Pro and something is in use, `app.rs` shows ONE window
(`pro_ui::migration_ui`) with Turn Off Pro Features (`migration::turn_off`, sets `migrationHandled` in
`settings.json`, never shown again) and Unlock Blip Pro (opens Settings › Blip Pro; flag stays unset, so it
returns next launch).
The Store add-on `blip_pro` is `crates/platform/src/win/store.rs` (Windows.Services.Store, run on a worker
thread, answer cached in settings as `storeOwned` so Blip starts offline; non-Store builds never call it).
UI: `app/src/pro_ui.rs` (Settings section, the small "Blip Pro" badge, locked blocks, migration window).
Strings are in `tools/desktop_strings.json`; the support note has a test that all nine locales carry it.

## Coverage
`sh tools/coverage.sh` (cargo-llvm-cov); the `coverage` jobs in `windows.yml` and `linux.yml`
hold each system's floor in `BLIP_COVERAGE_FLOOR`. Android: `android/tools/coverage.py`.

## Status
- [x] Core, platform, Windows layer, app shell, panels, Settings, CLI, CI.
- [x] Offscreen render check of popover + all 9 panels, light and dark.
- [x] First run on a real Windows desktop by the owner (previews 1–4 on an x64 gaming PC; ARM64 untested on hardware) (tray click → popover placement, focus /
      click-away, WebView2 public test, lid override on a laptop, NVMe health on real drives).
- [x] Prerelease wiring: a `windows-v*` tag makes windows.yml publish
      `Blip-<ver>-windows-{x64,arm64}.zip` + SHA256SUMS as a GitHub prerelease (notes from
      RELEASE_NOTES.md). If the tagged commit has `[ci skip]`, dispatch:
      `gh workflow run windows.yml --ref windows-v<ver>`.
- [x] `windows-v2.1.0` full release (2026-11-26), unsigned by the owner's choice; never GitHub
      "Latest" (Mac downloads use releases/latest). Landing page links the release tag.
- [ ] winget/Scoop manifests, if wanted.
- [x] No GTK/glib anywhere in Cargo.lock: tray-icon uses `ksni` (D-Bus SNI), wry has no
      `os-webview`. Keep it that way on Linux: SNI tray (KDE/SteamOS native; GNOME needs the
      AppIndicator extension), and the public speed test either skips WebKitGTK or uses webkit6.
- [x] Linux backend, x64 / arm64 / armv7, one glibc-2.28 build per arch (Ubuntu, Debian,
      Raspberry Pi OS, Fedora, Rocky/RHEL 8+, Arch, SteamOS). `linux.yml` lints, tests live
      sources, renders, launches the GUI under Xvfb, runs the CLI in Rocky 8 / Ubuntu / Debian /
      Fedora / Arch containers, and on a `linux-v*` tag publishes tarballs as a prerelease.
      Packaging: tarball + per-user `install.sh` — not Flatpak (its sandbox hides the host's
      process list) and not AppImage (FUSE 2 is missing on new distros).
- [x] `linux-v2.1.0-beta.2` published as a beta (2026-11-26; beta.1 misreported its version). Releases and docs ask users to
      open issues (`.github/ISSUE_TEMPLATE/linux-beta.yml`; `app/src/report.rs` prefills it).
      Keep the beta label until real desktops and devices have been confirmed.
- [ ] First run on real Linux desktops by the owner (SNI click position and popover
      placement per DE, click-away, UDisks SMART, Pi V3D, Keep Awake lid lock, jiggle on X11).

## Android (`../android`, bridge in `crates/android`)
- [x] App built and unit-tested; the shrunk release APK passes `android/tools/smoke.sh` on an
      emulator (`android.yml` repeats it on API 29 and 35). Local builds: queue with `buildq`,
      set `BLIP_ANDROID_BUILD_DIR` to keep output out of iCloud.
- [ ] A physical device: GPU bench leg (Vulkan/GLES; emulators have only software GPUs),
      cpufreq clusters, battery fields, thermal headroom, widgets on a real launcher.
- [x] Signed APKs in CI (`release` job; `android-v*` tags make a DRAFT prerelease). Key in
      `~/.android-keys/blip`, set up by the owner with `android/tools/setup-signing.sh`; the
      certificate fingerprint is pinned in `android/signing-cert.sha256`.
- [ ] Publishing (the owner's call): APK on GitHub and/or Play Store (an AAB and Play setup
      would be needed).

## Linux parity limits (no root)
- Tray needs a StatusNotifierItem host: stock GNOME (Fedora, Rocky) needs the AppIndicator
  extension; otherwise Blip runs as a window. SteamOS Game Mode has no tray.
- Wayland can't position client windows, so Blip prefers XWayland when a display exists
  (`BLIP_WAYLAND=1` opts out); on pure Wayland the popover opens where the compositor puts it,
  and the mouse jiggle is hidden (no client pointer control).
- The public OpenSpeedTest test opens in the browser: WebKitGTK would pull GTK back into the
  graph and add a runtime dependency. Self-hosted tests run natively, as on Windows.
- Intel GPU busy % comes from RC6 residency (engine counters need perf privileges). NVMe SMART
  needs UDisks ≥ 2.10 (Rocky 8 has 2.9: temperature only there).
- Ping/traceroute use ping sockets; where `net.ipv4.ping_group_range` excludes the user they
  fall back to the system `ping`/`traceroute`.

## Windows parity limits (no admin)
- No fan RPM and no CPU die temperature: both need a kernel driver. Blip shows ACPI thermal
  zones, NVIDIA GPU temperature and fan % (NVML), drive temperatures, and clock-vs-base throttling.
- SATA SMART attribute tables need admin, so SATA drives show temperature + pass/fail prediction.
- Bench has no Neural leg (no OS-shipped model); the GPU leg is D3D11 compute. Its scores are close
  to the Mac's, but they come from different libraries.
- SSID needs Windows location access on 24H2+; without it the Wi-Fi name stays hidden.

## QA with Soren

The `desktop-*` suites in `soren.config.mjs` run clippy, the workspace tests, a release build and
`Scripts/desktop-smoke.mjs`. `.github/workflows/desktop-qa.yml` runs them on Windows (x64, ARM64),
Ubuntu (x64, ARM64) and inside Debian, Fedora, Rocky 8, Arch and openSUSE containers (plus Debian
ARM64, standing in for Raspberry Pi OS). It is manual: `gh workflow run desktop-qa.yml --ref main`.
It needs the `ARK_DEPLOY_KEY` secret, a read-only deploy key for the repo that holds Soren.
Containers and hosted runners do not prove behavior on a real desktop session or real hardware.

