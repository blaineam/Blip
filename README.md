# Blip

**A featherlight macOS menu bar system monitor.** CPU, memory, disk, GPU, network, battery — all in a tiny, beautiful package.

![macOS](https://img.shields.io/badge/macOS-14.0+-black?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple_Silicon-arm64-blue)
![License](https://img.shields.io/badge/license-MIT-green)
![App Size](https://img.shields.io/badge/app-~2MB-purple)

---

## 💡 Why Blip?

Existing system monitors are either bloated, expensive, or missing key features. Blip takes the best ideas from iStats Menus and Stats Panel, strips away the fluff, and delivers a monitor that's:

- **Tiny** — ~2 MB app bundle, ~42 MB memory footprint
- **Fast** — async/await throughout, polls every 2 seconds
- **Pretty** — clean layout, smooth charts, hover detail panels
- **Focused** — system metrics only, no weather or clock widgets
- **Localized** — English plus German, Spanish, French, Italian, Japanese, Korean, Brazilian Portuguese, and Simplified Chinese, on Mac, iPhone, iPad and in the Home Screen widgets
- **Free to use** — open source under MIT, notarized releases on GitHub. The basic monitor is free: every panel, Blip Bench, widgets and 2 internet speed tests a day. Everything beyond that is an optional one-time [Blip Pro](#-blip-pro-optional) unlock, and the free version never nags

## ✨ Features

| Category | Menu Bar | Detail Panel |
|----------|----------|-------------|
| **CPU** | Usage bar + percentage | Per-core bars, user/system/idle split, load averages (1m/5m/15m), P-core and E-core counts, top processes with accurate delta-based CPU and app icons |
| **Memory** | Usage bar + percentage | Total memory, active/wired/compressed/app breakdown, swap usage, memory pressure (factors in swap), top processes with accurate `phys_footprint` memory and app icons |
| **Disk** | Usage bar + percentage | Internal disk space used/free, real-time read/write speeds, total data read/written since boot, I/O history chart with Y-axis labels, **external disks** *(Blip Pro)*, **S.M.A.R.T. drive health** *(Blip Pro)* — SSD life remaining, available spare, drive temperature, lifetime bytes written/read, power-on hours, power cycles, unsafe shutdowns (NVMe health log, internal + NVMe enclosures), **disk speed test** — uncached sequential write/read + random IOPS benchmark free for 2 runs a day (the internet and disk tests each count their own); unlimited runs and optional interval testing *(Blip Pro)*; on any volume *(Blip Pro)*, in one click via its gauge button |
| **Network** | Connectivity dot | Upload/download speeds, accurate session totals up/down (64-bit, wrap-corrected), WAN and router ping latency (configurable target), bandwidth history chart with Y-axis labels, all active interfaces (Wi-Fi + Ethernet), IPv4/IPv6, LAN IP, router IP, MAC address, WAN IP reveal, VPN detection (Tailscale, WireGuard), click-to-copy addresses, **live Traceroute / MTR** with per-hop loss & latency and the geolocated hop map *(Blip Pro)*, **multi-gig speed test** (download/upload throughput against Cloudflare or a self-hosted OpenSpeedTest LAN server), 2 runs a day free, unlimited runs and optional interval testing *(Blip Pro)*, **Cable Speed Test** *(Blip Pro)* — the local sibling of the speed test, beside it in the Network panel (Mac) and the Speed tab (iPhone/iPad): press Go against any `iperf3 -s` to qualify an Ethernet run at 1/2.5/5/10 Gbit/s, with live download/upload gauges and a throughput graph, then a result with big figures against the target, latency/jitter/loss, link speed and duplex, and a pass / marginal / host-limited / fail verdict that separates cable problems from host limits (including a phone's USB 2.0 port); share it as an image card with no addresses on it. On iPhone/iPad with a USB-C Ethernet adapter the test is bound to the wired interface |
| **Processes** | — | Top processes by CPU and memory with app icons; **kill a process** *(Blip Pro)* right from the list (user-owned processes; routed through the helper when sandboxed) |
| **GPU** | Usage bar + percentage *(optional, off by default)* | Apple Silicon GPU utilization, renderer name, GPU core count, historical usage chart |
| **Battery** | — | Charge %, health %, cycle count, temperature, time remaining, charging status |
| **Fans** | — | RPM per fan with min/max range bars, CPU and GPU temperatures |
| **Keep Awake** *(Blip Pro)* | Cup icon while on | Stop the Mac sleeping for 30 min – 4 h or until turned off; keep the display on or let it sleep; **stay awake with the lid closed** (one admin prompt per launch, auto-restored when Keep Awake ends, Blip quits, or at 10% battery); **jiggle the mouse when idle** so apps don't mark you away |
| **System** | — | Mac model, macOS version, uptime, thermal state, Blip's own memory usage |

Plus:
- **Historical charts** — sparklines for CPU, memory, GPU; dual-line charts for disk I/O and network bandwidth with auto-scaled Y-axis labels
- **Live detail panels** — hover any row in the popover to reveal a detailed sub-panel that updates in real-time (like iStats Menus), or switch to **inline details** to expand them inside the menu on click
- **Pin it open** — keep the menu up while you work, drag it off into its own floating window, or pin any detail panel into a live window of its own
- **Two layouts** — horizontal (default, wide side-by-side) or stacked (compact vertical bars)
- **Customizable** — category colors free; monochrome or a custom color picker *(Blip Pro)*; separate measurement and value label toggles; optional utilization colorization
- **Saved history and export** *(Blip Pro)*
- **Launch at login** — one toggle in settings
- **Shortcuts support (App Intents)** *(every action is Blip Pro)* — automate Blip from the Shortcuts app: **Get System Metric** (37 metrics, chainable numeric results, optional 2-minute average/min/max for charted metrics), **Run Drive Speed Test** on any mounted volume, **Run Network Speed Test** (public or self-hosted OpenSpeedTest), **Run/Stop Traceroute** with an MTR summary, **Open Traceroute Map**, **Keep Mac Awake** / **Let Mac Sleep**, and **Get/Set Setting** over a curated, validated settings catalog

## 📱 Blip for iOS / iPadOS

Blip 2.0 brings a native companion app (`BlipMobile/`) to iPhone and iPad — the honest subset of what iOS exposes to a sandboxed app, plus the things a phone does best:

- **Overview** — CPU, memory, storage, battery, thermal, network and device cards, each opening a full detail screen; tap-to-copy on reference values, tap-to-reveal WAN IP, VPN + radio (5G/LTE) awareness, boot-derived uptime, human device names, and honest suggestions when a real signal fires (storage nearly full, throttling, Low Data Mode…)
- **Blip Bench** — the same fixed-reference-unit benchmark as the Mac (scores are comparable across every device running Blip), with an animated running view and sustained-phase throttle measurement
- **Speed** — public OpenSpeedTest service or your own server, live curve, capped history, share cards; 2 runs a day free, unlimited and scheduled runs and the Cable Speed Test *(Blip Pro)*
- **Network** — ping free; traceroute and the offline GeoIP hop map *(Blip Pro)*, over sandbox-legal ICMP datagram sockets (same DB-IP database as the Mac)
- **Storage** — disk speed tests on internal storage; any Files-accessible external volume and drive health *(Blip Pro)*
- **Widgets** — bench score, storage, last speed test; every fact stamped with its age
- **Shortcuts** *(Blip Pro)* — Run Benchmark, Run Speed Test, Get Device Snapshot (Markdown)
- **History and snapshot export** *(Blip Pro)* — one file with everything Blip knows, ready for the share sheet

Same repo, same `xcodegen` project: build the `BlipMobile` scheme. Ships on the App Store as **Blip Stats** for iOS.

## 🪟 Blip for Windows

Blip runs on **Windows 10 and 11 (x64 and ARM64) without administrator rights**: no installer, no driver, no background service. It lives in the notification area and opens the same popover and live detail panels as the Mac. The source is in `desktop/`, a Rust workspace shared with the Linux build.

- **Notification area:** mini bars (CPU / memory / disk / GPU, plus a connectivity dot), one icon per metric showing its number, or the logo alone. The tooltip carries the numbers.
- **Popover + panels:** hover a row for its live panel, or switch to inline. You can pin the popover open, drag it off, or pin any panel into its own window.
- **CPU:** total, user and kernel time, per-core load, a Unix-style load average derived from the run queue, P- and E-core counts on hybrid CPUs, and clock speed versus base (Windows' honest throttling signal). Top processes show app icons, and you can end your own processes.
- **Memory:** in use, available, cached, committed versus commit limit, page file, paged and non-paged pool, and a pressure level.
- **Disk:** every volume, live I/O and active time. Drive health without admin: model, bus, SSD or HDD, temperature, and for NVMe the full SMART/Health log (life remaining, spare, data written and read, power-on hours, unsafe shutdowns). The uncached disk speed test runs on any drive.
- **Network:** 64-bit throughput counters, WAN and router ping (IcmpSendEcho, unprivileged), adapters, Wi-Fi name and signal, VPN detection, metered-connection awareness, and the WAN IP on request. Also the OpenSpeedTest speed test (the public test runs through WebView2) with connection grades, and live traceroute/MTR with the offline DB-IP map.
- **GPU:** per-engine load and dedicated/shared memory from the same counters Task Manager reads, plus NVIDIA temperature through NVML.
- **Battery:** charge, wear (full versus design capacity), cycle count, temperature, power draw and chemistry.
- **Blip Bench:** the same workloads and frozen reference units as the Mac and iPhone, with the GPU leg on Direct3D 11 compute.
- **Keep Awake:** timed or until turned off, optionally keeping the display on. "Stay awake with the lid closed" sets the lid action for the session and restores it afterwards, even after a crash. There's also an idle mouse jiggle.
- **`blip-cli`:** the Windows counterpart of the Mac's Shortcuts actions. It covers `metric <id>` (the same 37 ids), `snapshot`, `ping`, `trace`, `speedtest`, `disktest`, `bench`, `awake`, and `get`/`set` for settings.
- **Localized** in the same nine languages as the Mac.
- **Blip Pro on Windows:** traceroute and the hop map, unlimited and scheduled speed tests, the Cable Speed Test, Keep Awake, drive health, external disks, monochrome and custom colours, history and export, every `blip-cli` command and ending processes are [Blip Pro](#-blip-pro-optional) (a license key, bought through the licensing service, in the direct download and the Microsoft Store build alike). The basic monitor, Blip Bench and 2 speed tests a day are free.

**What Windows keeps behind admin rights or drivers:** fan RPM and CPU die temperature need a kernel driver, so Blip shows ACPI thermal zones, GPU and drive temperatures, and clock throttling instead. SATA drives report temperature and the SMART pass/fail prediction; their full attribute tables need admin. Windows has no OS-shipped ML model, so the benchmark's Neural leg drops out.

**[Get Blip from the Microsoft Store](https://apps.microsoft.com/detail/9NQL1M5QNMPD)**, which keeps it up to date, or **[download Blip for Windows 2.1.6](https://github.com/blaineam/blip/releases/tag/windows-v2.1.6)** (x64 and ARM64). Unzip and run `Blip.exe`. It offers to install itself for your user (no admin): Start menu, Settings › Apps with an uninstaller, launch at login, `blip-cli` on your PATH, and updates from newer downloads. You can also choose No and run it portably. It isn't code-signed, so SmartScreen may ask: **More info › Run anyway**.

```powershell
# Build from source (Rust stable)
cd desktop
cargo build --release -p blip-desktop      # target\release\Blip.exe + blip-cli.exe
cargo test --workspace
```

## 🐧 Blip for Linux (beta)

The same Rust app runs on **Linux without root**: x64, arm64 and armv7, one build per architecture for every distribution with glibc 2.28 or newer. That covers Ubuntu, Debian and Raspberry Pi OS (64- and 32-bit), Fedora, Rocky/Alma/RHEL 8+, Arch and SteamOS desktop mode. It sits in the system tray (StatusNotifierItem) and opens the same popover and panels. On a desktop without a tray, such as stock GNOME without the AppIndicator extension, it opens as a window.

- **More than Windows can show without admin:** real fan RPM and CPU die temperatures (hwmon), drive S.M.A.R.T. and NVMe health through UDisks2, true load averages, memory pressure stall info (PSI) and zram, and since-boot disk totals.
- **GPU:** AMD (busy %, VRAM, GTT), Intel (busy from RC6 residency), Raspberry Pi 4/5 V3D per-queue load, and NVIDIA through NVML. Blip Bench's GPU leg runs the same 1024³ matrix multiply as Windows, on Vulkan or GLES compute.
- **Network:** Wi-Fi name, signal and bitrate plus metered networks from NetworkManager. Ping and traceroute/MTR use unprivileged ICMP ping sockets, the same way `tracepath` does.
- **Keep Awake:** a systemd-logind inhibitor (sleep, plus the lid switch if you ask), which logind drops automatically if Blip quits or crashes. The desktop's idle timer is held through the XDG portal. The idle mouse jiggle works on X11 sessions.
- **Blip Pro on Linux:** the same split as Windows; the direct download unlocks with a license key (see [Blip Pro](#-blip-pro-optional)).
- **Installs per user:** extract the tarball and run `./install.sh`, which writes only to `~/.local`. It adds the app-menu entry and icons, and Settings can turn on launch at login (XDG autostart).

**Limits:** Wayland doesn't let apps place their own windows, so Blip prefers XWayland where a display exists. The public OpenSpeedTest test opens in your browser; self-hosted servers are measured and graphed in Blip.

**[Download Blip for Linux 2.1.7 beta](https://github.com/blaineam/blip/releases/tag/linux-v2.1.7-beta.1)** (x64, arm64 and armv7). Extract it and run `./install.sh`, or run `./Blip` in place.

> **It's a beta, so please [open an issue](https://github.com/blaineam/blip/issues/new?template=linux-beta.yml) for anything you run into.** It passes CI on x64 and arm64 Linux but hasn't been tried on real Linux desktops or devices yet, and the 32-bit ARM build is compiled only. Reports that it works on your distribution help too.

```bash
tar -xzf Blip-2.1.7-beta.1-linux-x64.tar.gz
cd Blip-2.1.7-beta.1-linux-x64 && ./install.sh
```

```bash
# Build from source on Linux (Rust stable)
cd desktop
cargo build --release -p blip-desktop      # target/release/Blip + blip-cli
cargo test --workspace
```

## 🤖 Blip for Android

A native Android app (Android 10 or newer; arm64, 32-bit ARM and x86_64) modelled on Blip for iPhone. It needs no runtime permissions, and shares its benchmark, network tests and offline map data code with the Windows and Linux apps. The source is in `android/` (Kotlin and Jetpack Compose) and `desktop/crates/android` (the Rust core).

- **Overview and detail screens:** CPU clock against maximum per core cluster, memory and zram, storage, network and Wi-Fi signal, battery health and current, thermal status and headroom, and device details. Suggestions appear only when Android reports a real signal.
- **Tools:** Blip Bench, speed tests (OpenSpeedTest public or self-hosted), a disk speed test, ping, and traceroute with offline hop locations *(Blip Pro)*.
- **Cable Speed Test (Line Test)** *(Blip Pro)*: a Line tab that qualifies an Ethernet run at 1, 2.5, 5 or 10 Gbit/s against your own iperf3 server: one big Start once a server is set, recent servers, live download/upload gauges and graph, then a verdict with latency, jitter and loss tiles and readable reasons, plus a share-sheet card (PNG, no addresses) and a plain-text report. With a USB Ethernet adapter the test is bound to the wired interface even while Wi-Fi is on, and an adapter or port limited to USB 2.0 (about 480 Mbit/s) reads as a host limit, never a bad cable. Android hides the negotiated link speed from most apps, so when it can't be read the verdict says so and leans on throughput, retransmits and loss.
- **Blip Pro on Android:** traceroute and the hop map, the Cable Speed Test, unlimited and scheduled speed tests, drive health, external disks, history and export are [Blip Pro](#-blip-pro-optional) (the Google Play build has the free features only and leaves these out; the direct APK takes a license key). The basic monitor, Blip Bench and 2 speed tests a day are free.
- **Android extras:** home-screen widgets for the bench score, storage and last speed test, launcher shortcuts, and a Markdown snapshot you can share.
- **Localized** in the same nine languages as the Mac.

**What Android keeps from apps:** other apps' CPU time, so Blip shows how hard the cores are clocked instead of a usage figure, and the Wi-Fi network name, which needs location access that Blip doesn't ask for.

**[Download Blip for Android 2.1.0 beta](https://github.com/blaineam/blip/releases?q=android&expanded=true)** (APK, the newest `android-v` release). The APK doesn't come from Google Play: open the downloaded file and allow your browser or file app to install apps when Android asks. You can check the download against `SHA256SUMS.txt`.

> **It's a beta, so please [open an issue](https://github.com/blaineam/blip/issues/new) for anything you run into.** It passes its tests on Android emulators but hasn't been tried on a physical device yet. Reports that it works on your phone help too.

### Join the Android closed beta

Android is a closed beta on Google Play, for people in the Apps By Blaine Testers Google group. The [APK on GitHub](https://github.com/blaineam/blip/releases?q=android&expanded=true) works for anyone, and is the one that can unlock Blip Pro.

1. [Join the Apps By Blaine Testers group](https://groups.google.com/g/appsbyblaine-testers) with the Google Account your phone uses for Google Play.
2. [Opt in on Google Play](https://play.google.com/apps/testing/com.blainemiller.blip) with the same account. Choose **Become a tester**. If it says the app isn't available, check that you're using the same account, or try again later.
3. Install Blip from Google Play, and please stay opted in for at least 14 days. Google requires a closed test to run that long before Blip can be released to everyone.

On Google Play, Blip is listed as **Blip System Monitor**. It has the free features only (no Line tab, traceroute, launcher shortcuts or snapshot file), and its public speed test opens in your browser.

### Google Play uploads (maintainer)

The **Play** workflow runs only when started by hand and uses the `PLAY_SERVICE_ACCOUNT_JSON` secret (a service account with access to Blip only). Without `commit`, it changes nothing.

- `gh workflow run play.yml -f action=check`
- `gh workflow run play.yml -f action=listings` (add `-f commit=true` to apply `android/play/listings/`)
- `gh workflow run play.yml -f action=images` (add `-f commit=true` to replace each language’s icon, feature graphic and phone screenshots with those in `android/play/`)
- `gh workflow run play.yml -f action=bundle -f run_id=<Android run>` (closed testing, as a draft; only the Apps By Blaine Testers Google group can install it, set up once by hand: [`android/PLAY_CLOSED_TESTING.md`](android/PLAY_CLOSED_TESTING.md))

### Signed builds (maintainer)

1. Once, on your own Mac: `android/tools/setup-signing.sh`. It creates the release key in `~/.android-keys/blip` with a random password it never shows, stores the four `ANDROID_*` secrets on GitHub, and records the certificate's fingerprint in `android/signing-cert.sha256`. Commit that file, and back up the key folder: updates must be signed with the same key.
2. A signed APK: `gh workflow run android.yml`, then take `Blip-android-signed-apk` from the run (the Google Play bundle is `Blip-android-play-bundle`). It's built only after the emulator tests pass, and CI refuses an APK signed with any other key.
3. A release: push a tag such as `android-v2.1.0-beta.1` (dispatch the workflow at that tag if the commit has `[ci skip]`). The tag decides who gets it: `android-vX.Y.Z-rc.N` (or `-beta.N`) goes to testers only, as a GitHub prerelease and to the closed test on Google Play; `android-vX.Y.Z` is a full release for everyone. The same holds for `v*`, `windows-v*` and `linux-v*` tags, and `.github/release-channels.yml` lists where each kind goes. `android/tools/version.sh` turns the tag into the version name and an ever-rising version code.

```bash
# Needs JDK 17, the Android SDK with NDK 27.1, Rust with the Android targets, and cargo-ndk
cd android
./gradlew :app:assembleDebug                 # every ABI; add -PblipAbis=arm64-v8a for one
./gradlew :app:testDebugUnitTest :app:lintDebug
tools/smoke.sh path/to/app.apk shots         # on a running emulator or device
```

## 📦 Install

### Mac App Store

Blip is a free download on the Mac App Store as **Blip Stats**, with the optional [Blip Pro](#-blip-pro-optional) in-app purchase. This is the only Mac build that can unlock Pro: the direct download and Homebrew builds are the free version.

[![Download on the Mac App Store](docs/assets/badges/download-on-the-mac-app-store.svg)](https://apps.apple.com/us/app/blip-stats/id6762329495)

The App Store build is sandboxed, so some advanced features (fan speeds, temperatures, GPU utilization, disk I/O, top processes) need the free [Blip Helper](https://github.com/blaineam/blip/releases/latest/download/BlipHelper.dmg) companion app. The direct download and Homebrew builds read them on their own, and have the free features only.

### Homebrew (Recommended for Direct Download)

The cask installs the free version: the basic monitor, with no Pro and no license key. For Blip Pro, use the App Store version.

```bash
brew install --cask blaineam/tap/blip
brew install --cask blaineam/tap/blip-helper   # only for the App Store build
```

### Download DMG

Grab the latest notarized [**Blip.dmg**](https://github.com/blaineam/blip/releases/latest/download/Blip.dmg) (or [**BlipHelper.dmg**](https://github.com/blaineam/blip/releases/latest/download/BlipHelper.dmg) for the companion helper). Open it, drag to Applications, done. Like the cask, it is the free version (no Pro, no key).

### Build from Source

```bash
# Prerequisites
brew install xcodegen

# Clone and build
git clone https://github.com/blaineam/blip.git
cd blip
xcodegen generate
xcodebuild -scheme Blip -configuration Release -arch arm64
```

The app lands in `.build/DerivedData/Build/Products/Release/Blip.app`.

### Run the Tests

```bash
xcodegen generate                    # the .xcodeproj is generated, not committed
xcodebuild test -scheme Blip -destination 'platform=macOS,arch=arm64'

# The same Mac tests compiled as the App Store variant (exercises the #if APPSTORE paths):
xcodebuild test -scheme Blip -destination 'platform=macOS,arch=arm64' \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG APPSTORE' -derivedDataPath /tmp/blip-appstore-dd

# iOS app + widgets (also runs the cross-platform tests in BlipTests/CrossPlatform):
xcodebuild test -scheme BlipMobile -destination 'platform=iOS Simulator,name=iPhone 17 Pro'

# Coverage ratchet (fails below the gated minimum):
./Scripts/coverage-check.sh

# Localization + website consistency (string catalogs, Info.plist dev region, docs/ i18n):
node --test Scripts/checks.test.mjs

# UI tests (XCUITest). iOS/iPadOS — the same bundle on both idioms:
# (Soren runs these on dedicated "Blip UI …" simulators — see soren.config.mjs.)
xcodebuild test -scheme BlipMobileUITests -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'
xcodebuild test -scheme BlipMobileUITests -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5),OS=27.0'
# macOS — against the Debug-only BlipUITestHost ("Blip UITest", its own bundle id). The runner
# must be signed (ad-hoc is fine) and may need Developer Tools access (`DevToolsSecurity -enable`)
# — a runner that "hung before establishing connection" is waiting on that authorization:
xcodebuild test -scheme BlipUITests -destination 'platform=macOS' CODE_SIGN_IDENTITY=-
```

Everything above is wired into Soren (`soren.config.mjs`): `unit`, `appstore-unit`, `mobile`,
`ui-macos`, `ui-ios`, `ui-ipad`, `appstore`, `helper`, `coverage`, `l10n`, `web-syntax` and `web`.
All tests are hermetic — network tests use in-process loopback servers, privileged paths (password
prompt, `pmset`, the helper) use fakes. The UI tests launch the app with the DEBUG-only
`-UITestMode` argument (`Shared/UITestMode.swift`): isolated defaults seeded with the screenshot
fixtures, stubbed bench / speed-test / ping / traceroute runners, no network, animations off.
Release builds compile it out.

### Build DMG Locally

```bash
chmod +x Scripts/build-dmg.sh
./Scripts/build-dmg.sh              # full build + notarize
./Scripts/build-dmg.sh --skip-notarize  # unsigned local build
```

## 💎 Blip Pro (optional)

Blip is free and MIT-licensed. The free app is the basic monitor. **Blip Pro** is one optional, one-time purchase that unlocks everything else. It funds new features and the fixes each new device and OS release needs, and it is never required to look at your system. The full split lives in [docs/PRO.md](docs/PRO.md).

**Free:**

- the menu bar (tray, popover) and the panels for CPU, memory, GPU, network throughput and ping, internal disk usage and I/O, battery, thermals, system info and the top-processes list
- layouts and category colours, widgets, Blip Bench
- the internet speed test and disk speed test, up to **2 runs a day** each

**Blip Pro unlocks:**

- unlimited speed tests, and scheduled (interval) speed and disk tests
- the Cable Speed Test
- live traceroute/MTR and the geolocated hop map with its offline location database
- Keep Awake
- drive health (SMART / NVMe) and external disks
- monochrome and custom menu-bar colours
- saved history and export
- every Shortcuts action, and every `blip-cli` command on desktop
- ending a process from the list

**No grandfathering.** People who had Blip before Pro get no free unlock. If you are using something that is now Pro, Blip tells you once and offers two buttons: unlock Pro, or turn those features off in one click.

**Honest by design.** Blip is open source, so anyone can build it with the checks removed, and we do not try to stop that: no obfuscation, no server round-trips, no anti-tamper. The checks are the supported way to pay for the official build. What the purchase buys is the official, signed, updated build and the maintainer's time.

**How you get it.**

| Build | Pro |
|---|---|
| Mac App Store, iPhone, iPad | One in-app purchase, universal across all three |
| **Mac direct download and Homebrew cask** | Free features, no purchase. Pro is sold in the App Store version; Miller Suite and Ultimate subscribers can paste a license key to unlock it |
| Windows, Microsoft Store | License key (licensing service, Stripe checkout) |
| Windows and Linux direct downloads | Offline license key `BLP1.<claims>.<signature>`, verified on your device with no account and no phone-home |
| Android, Google Play | Free features only (no Play Billing, no purchase in the app) |
| Android, direct APK | License key |

Miller Suite and Ultimate subscribers get Blip Pro free (App Store builds read the subscription on the device; the other builds use the same license-key flow).

## ❤️ Support future development

Blip is free to use — no ads, no tracking, no subscription. Blip Pro is optional and the free app stays free either way. If it earns a place on your Mac, you can help fund what comes next.

[**Sponsor on GitHub**](https://github.com/sponsors/blaineam) · [**Buy me a coffee on Ko-fi**](https://ko-fi.com/wemiller)

[All the ways to support →](https://wemiller.com/support/)

## 🔧 How It Works

```
+-----------------------------------------------------------+
|                   Menu Bar (NSStatusItem)                  |
|   [CPU]  [MEM]  [HD]  *                                   |
+----------------------------+------------------------------+
                             | click
                  +----------v-----------+
                  |  Popover             |  hover  +--------+
                  |   CPU     45%     >  | ------> | Detail |
                  |   Memory  67%     >  |         | Panel  |
                  |   Disk    34%     >  |         +--------+
                  |   Network  v^     >  |         | Cores  |
                  |   GPU     12%     >  |         | Loads  |
                  |   Battery 89%     >  |         | Procs  |
                  |                      |         | Charts |
                  |  MacBook Pro (M4)    |         +--------+
                  |  Up 3d 2h | Nominal  |
                  |  Blip v1.4.7         |
                  +----------------------+
```

## 🗂 Project Structure

```
Blip/
├── Blip/
│   ├── Sources/
│   │   ├── App/BlipApp.swift            # Entry point, NSStatusItem, popover
│   │   ├── Models/
│   │   │   ├── SystemStats.swift        # All data models
│   │   │   └── HistoryBuffer.swift      # Ring buffer for charts
│   │   ├── Services/
│   │   │   ├── SystemMonitor.swift      # Async coordinator
│   │   │   ├── CPUMonitor.swift         # host_processor_info
│   │   │   ├── MemoryMonitor.swift      # host_statistics64
│   │   │   ├── DiskMonitor.swift        # Volume stats + IOKit I/O
│   │   │   ├── GPUMonitor.swift         # IOAccelerator + Metal
│   │   │   ├── NetworkMonitor.swift     # NWPathMonitor + getifaddrs
│   │   │   ├── BatteryMonitor.swift     # IOPSCopyPowerSourcesInfo
│   │   │   ├── FanMonitor.swift         # SMC fan keys
│   │   │   ├── ProcessMonitor.swift     # proc_pidinfo + proc_pid_rusage
│   │   │   └── SMCKit.swift             # IOKit SMC interface
│   │   ├── Intents/                     # App Intents (Shortcuts): metrics,
│   │   │                                #   speed tests, traceroute, settings
│   │   └── Views/
│   │       ├── StatusItemView.swift     # Menu bar layout (stacked/horizontal)
│   │       ├── PopoverView.swift        # Main overview + detail routing
│   │       ├── SettingsView.swift       # Preferences window
│   │       ├── Panels/                  # Detail panels per category
│   │       └── Components/              # Charts, bars, process rows
│   └── Resources/
│       ├── Assets.xcassets
│       ├── Info.plist
│       └── Blip.entitlements
├── BlipTests/                           # Hermetic Mac unit tests
│   ├── CrossPlatform/                   #   also compiled into BlipMobileTests
│   └── Support/                         #   MMDB fixture builder, loopback HTTP server
├── BlipMobileTests/                     # iOS unit tests (simulator)
├── Scripts/
│   ├── build-dmg.sh                     # Local build + package
│   ├── coverage-check.sh                # App-logic coverage ratchet (xccov)
│   ├── check-l10n.mjs                   # String catalog / Info.plist gate
│   ├── check-site-i18n.mjs              # docs/ i18n + manifest gate
│   └── generate-assets.swift            # App icon generator
├── .github/workflows/
│   ├── ci.yml                           # PR build + QA checks
│   └── release.yml                      # Tag → build → notarize → release
├── docs/                                # GitHub Pages site
├── project.yml                          # XcodeGen project definition
├── CHANGELOG.md
└── LICENSE                              # MIT
```

## 🤝 Contributing

1. Fork and clone the repo
2. `brew install xcodegen && xcodegen generate`
3. Open `Blip.xcodeproj` in Xcode or build from the command line
4. Make your changes, test on Apple Silicon hardware
5. Open a PR

### Guidelines

- Keep it tiny — no external dependencies
- Match the existing code style (SwiftUI, async/await, value types)
- Test on actual hardware — simulators can't read SMC or IOKit sensors
- Open an issue first for large changes

## 🖥 Requirements

- **macOS 14.0** (Sonoma) or later
- **Apple Silicon** (M1, M2, M3, M4, or newer)
- Xcode 16+ and XcodeGen (for building from source)

## ❓ FAQ

<details>
<summary><strong>Does Blip work on Intel Macs?</strong></summary>
<br>
No. Blip targets Apple Silicon exclusively. It uses ARM64-specific page sizes and Apple Silicon IOKit interfaces for GPU and thermal monitoring.
</details>

<details>
<summary><strong>Why does it need to run unsandboxed?</strong></summary>
<br>
Blip reads hardware sensors (SMC for fans, IOKit for GPU/disk I/O, process list for top apps) which require unsandboxed access. The app is fully open source — you can audit every line, and every release is notarized by Apple.
</details>

<details>
<summary><strong>How much memory does Blip use?</strong></summary>
<br>
Typically around 42 MB physical footprint. Blip shows its own memory usage in the popover footer so you can always verify.
</details>

<details>
<summary><strong>Why does the menu bar readout look blurry on one of my displays?</strong></summary>
<br>
When two displays run at different pixel densities (a Retina MacBook next to a standard-DPI external, say), macOS renders a status item once — at the scale of the display whose menu bar is currently active — and mirrors a scaled copy to the other display. Every menu bar app with a custom view behaves this way; it isn't something Blip can override. The workaround is to run both displays at the same backing scale: give the external a HiDPI ("Retina") scaled resolution in System Settings → Displays, or with a tool like BetterDisplay.
</details>

<details>
<summary><strong>Is Blip really free?</strong></summary>
<br>
The basic monitor is free: every panel, Blip Bench, widgets and 2 internet speed tests a day, with no ads and no tracking. The Mac direct download and the Homebrew cask are the free version only. [Blip Pro](#-blip-pro-optional) is an optional one-time purchase that unlocks the rest (unlimited and scheduled speed tests, the Cable Speed Test, traceroute and the hop map, Keep Awake, drive health, external disks, monochrome and custom colours, history and export, Shortcuts and CLI actions, ending processes). On the Mac it is in the App Store version; Windows and Linux direct downloads and the sideloaded Android APK use a license key. Nothing core is behind it, and because the source is open, anyone can build without the check. If you'd like to support development, use the links in the Support future development section above.
</details>

## 🤝 Contributors

Blip is better because people send patches — thank you!

[![Contributors](https://contrib.rocks/image?repo=blaineam/Blip)](https://github.com/blaineam/Blip/graphs/contributors)

Made with [contrib.rocks](https://contrib.rocks); updates automatically as PRs land.

## 📄 License

MIT — free as in beer and free as in freedom. See [LICENSE](LICENSE) for details.

---

Built by [Blaine Miller](https://github.com/blaineam). If Blip saves you from installing a 200 MB monitoring suite, consider starring the repo.
