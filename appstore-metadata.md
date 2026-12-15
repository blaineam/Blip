# Blip — App Store metadata

<!-- Pulled from App Store Connect. Edit, then: rocket meta Blip -->

## name
Blip Stats

## subtitle
System Stats & Bench

## description
Blip is a featherlight system monitor that lives in your menu bar. One click shows everything happening inside your Mac — CPU load, memory pressure, disk activity, network speeds, and more. No clutter, no subscriptions, no bloat. It uses about 42 MB of memory.

What you get:

CPU — Total usage bar in your menu bar. Click for per-core utilization, user/system/idle split, load averages, and P-core and E-core counts.
Memory — Usage percentage at a glance. Drill into total RAM, active/wired/compressed/app breakdown, swap, and memory pressure.
Network — Live connectivity in the menu bar. Tap for up/download speeds, bandwidth since boot, interfaces with IPs, VPN detection (Tailscale, WireGuard), tap-to-reveal public IP, and a history chart.
Disk — Your internal disk with space used and free, real-time read/write speeds, data transferred since boot, and a live I/O history chart. External disks and drive health (Pro, in-app purchase).*
GPU — Apple Silicon GPU utilization, renderer name, core count, and a historical chart.*
Battery — Charge, health, cycle count, temperature, time remaining, charging status, power source, and condition.*
Fans & Thermals — RPM per fan with min/max ranges, plus CPU and GPU temperatures read straight from the SMC.*
Top Processes — Top 5 by CPU and memory, with app icons and delta-based measurements that match Activity Monitor. Ending a process (Pro, in-app purchase).*
System — Mac model, macOS version, uptime, thermal state, and Blip's own memory footprint so you can verify it stays tiny.
Metrics marked * need hardware-level access. Install the free Blip Helper companion app to unlock them, at github.com/blaineam/blip.

Test and automate:

Speed tests built in — measure network throughput against OpenSpeedTest's public server or your own, and benchmark your internal drive. 2 runs a day are free; unlimited and scheduled tests (Pro, in-app purchase). Run a live traceroute (MTR) with per-hop loss and latency, mapped hop by hop on the Traceroute Map (Pro, in-app purchase). Cable Speed Test for Ethernet runs (Pro, in-app purchase).
Keep Awake (Pro, in-app purchase) — stop your Mac sleeping, with the display on or the lid closed.
Shortcuts support (Pro, in-app purchase) — Get System Metric exposes 37 live metrics as chainable numbers. Run speed tests, start or stop a traceroute, open the Traceroute Map, and read or change Blip's settings.

Designed to stay out of your way:

Two menu bar layouts, horizontal or stacked. Colors: category, or monochrome and your own (Pro, in-app purchase) — plus label toggles, colorization at high usage, and launch at login. Saved history and export (Pro, in-app purchase).

Blip Bench:

Blip Bench scores CPU (single and all cores), memory bandwidth and latency, GPU, and Neural Engine throughput in fixed reference units — one scale shared by every Mac, iPhone, and iPad running Blip.

Now on iPhone and iPad:

One app across Mac, iPhone, and iPad: live device cards, Blip Bench, graded speed tests, ping, disk speed tests and Home Screen widgets. Traceroute with a GeoIP hop map, Shortcuts and stats snapshots (Pro, in-app purchase).

Blip Pro (optional in-app purchase):
One optional, one-time purchase unlocks unlimited and scheduled speed tests, the Cable Speed Test, traceroute and hop map, Keep Awake, drive health, external disks, monochrome and custom colors, history and export, every Shortcuts action, and ending processes. Always free: the menu bar and panels for CPU, memory, GPU, network, internal disk, battery, thermals, system info and top processes, layouts, category colors, widgets, Blip Bench, and 2 speed tests a day. Nothing core is behind Pro.

Blip Pro is completely optional. Blip is one of more than 24 apps maintained by one person in his spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the free app stays free either way.

Terms of Use (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://wemiller.com/privacy/

## description_ios
Blip puts honest device stats, a real benchmark, and serious network tools on your iPhone and iPad — the same featherlight philosophy as Blip for Mac — free to use, in one app, with an optional Pro unlock.

Overview — live cards for CPU, memory, storage, battery, thermal state, and network. Tap any card for full details: memory breakdown, load averages, core counts, boot-derived uptime, local IPs with tap-to-copy, tap-to-reveal public IP, VPN and radio awareness. Honest suggestions appear only when a real signal fires.

Blip Bench — CPU, memory, GPU, and Neural Engine throughput in Blip's fixed reference units, comparable across every device running Blip. The full profile adds a sustained phase that measures thermal throttling, with results animating in leg by leg.

Speed — test against the public OpenSpeedTest service or your own self-hosted server; 2 tests a day are free, unlimited and scheduled tests are Pro (in-app purchase). Download and upload draw as separate curves, latency is measured idle and under load (bufferbloat), and every result is graded per activity: browsing, HD and 4K streaming, video calls, cloud gaming, big uploads. The Cable Speed Test for Ethernet runs is Pro (in-app purchase).

Network — ping with per-hop latency and timeout detection. Live traceroute and the offline GeoIP map of the route are Pro (in-app purchase); the location database is downloaded once and lookups never leave your device.

Storage — sequential disk speed tests on internal storage, caching disabled and flush included. Any other volume you can reach in Files, and drive health, are Pro (in-app purchase).

Widgets — bench score, storage, and last speed test on your Home Screen, each stamped with its age. Shortcuts — run benchmarks and speed tests or capture a full stats snapshot from Automations (Pro, in-app purchase). History and snapshot export (Pro, in-app purchase).

Blip Pro (optional in-app purchase):
One optional, one-time purchase unlocks unlimited and scheduled speed tests, the Cable Speed Test, traceroute and the hop map, external volumes and drive health, saved history and export, and every Shortcuts action. Always free: every live card and detail screen, ping, Blip Bench, widgets, internal disk tests, and 2 speed tests a day. Nothing core is behind Pro.
Blip Pro is completely optional. Blip is one of more than 24 apps maintained by one person in his spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the free app stays free either way.

No accounts, no ads, no tracking. Everything Blip shows is what iOS honestly exposes to a well-behaved app.

Terms of Use (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://wemiller.com/privacy/

## review_notes_ios
<!-- App Review Information → Notes for the iOS version, applied by rocket meta Blip.
     The Mac version has its own (review_notes_macos). This comment is stripped before the push. -->
Blip Stats for iOS is a self-contained device-stats, benchmark, and network-tools app. No account, no login, no tracking — a demo account is not applicable.

What the reviewer will see, and the network/system behavior behind it:

1. OVERVIEW: live device cards (CPU, memory, storage, battery, thermal, network) using only public APIs (host_processor_info, host_statistics64, getifaddrs, NWPathMonitor, etc.). The "WAN IP" row in Network details contacts api.ipify.org ONLY when the user taps "Tap to reveal" — never automatically.

2. BENCH: Blip Bench runs CPU/memory/GPU/Neural Engine workloads on-device (full profile ~90 seconds, including a sustained thermal phase). High CPU/GPU usage during a run is the feature, not a defect. No network use.

3. SPEED: network speed test (2 a day free; unlimited and scheduled runs are Pro, in-app purchase) against either (a) OpenSpeedTest's public service, driven through their own embeddable widget — their sanctioned integration path — or (b) a user-configured self-hosted OpenSpeedTest server. Sustained high throughput during a test is intentional. Latency is measured with a handful of ICMP echoes (standard SOCK_DGRAM/IPPROTO_ICMP datagram sockets, no special entitlements) to a user-configurable target (default 1.1.1.1).

4. NETWORK tab: classic ping, and traceroute (Pro, in-app purchase) using the same ICMP datagram sockets, to a user-configurable target (default 1.1.1.1). The optional offline GeoIP database (DB-IP Lite, ~100 MB, attributed in-app) downloads once from db-ip.com on explicit user request in Settings; all lookups happen on-device and no addresses are ever sent anywhere.

5. STORAGE: the disk speed test writes a large temporary file (caching disabled), reads it back, and deletes it. External-volume tests (Pro, in-app purchase) use the standard Files document picker with security-scoped access.

6. Home Screen widgets (bench score, storage, last speed test) populate after the app has been opened once. Shortcuts expose Run Benchmark / Run Speed Test / Get Device Snapshot (Pro, in-app purchase).

Note: the Mac App Store listing for this universal app mentions an optional "Blip Helper" companion for Mac-only hardware metrics. That is macOS-only and does not exist on iOS — the iOS app is fully self-contained.

NO VPN FUNCTIONALITY: Blip is a device-statistics utility. The word "VPN" appears only as a read-only network-status indicator — the app enumerates the device's own network interfaces on-device (getifaddrs) and shows a "VPN" badge when a utun/ipsec/tun interface carries an address, i.e. it reports whether a VPN from some other app is currently active. Blip contains no NetworkExtension code, no packet tunnel or proxy, and holds no VPN entitlements (its only entitlement is an app group). It does not collect, store, or transmit any user information, via VPN or otherwise; every statistic shown is computed locally and never leaves the device.

IN-APP PURCHASE: Blip Pro is one optional non-consumable in-app purchase, `com.blainemiller.Blip.pro`, shared by the Mac and iPhone/iPad apps as a universal purchase. Nothing core is behind it: the free tier includes the basics (every live card and detail screen, ping, Blip Bench, widgets, internal-disk tests and 2 speed tests a day). Pro unlocks unlimited and scheduled speed tests, the Cable Speed Test, traceroute and the hop map, external volumes, drive health, history and export, and every Shortcuts action. Restore Purchase is on the Pro screen: Settings › Blip Pro on iPhone and iPad.

## review_notes_macos
<!-- App Review Information → Notes for the Mac version, applied by rocket meta Blip. -->
Blip is a menu bar system monitor. Some advanced metrics (fan speeds, GPU utilization, disk I/O, top processes) require hardware-level access not available in the sandbox. These sections will be hidden without the optional Blip Helper companion app, which is available separately at github.com/blaineam/blip. The core features (CPU, memory, disk space, network, battery level) work fully standalone.

IN-APP PURCHASE: Blip Pro is one optional non-consumable in-app purchase, `com.blainemiller.Blip.pro`, shared by the Mac and iPhone/iPad apps as a universal purchase. Nothing core is behind it: the free tier includes the basic monitor (menu bar and panels for CPU, memory, GPU, network, internal disk, battery, thermals, system info and top processes, layouts, category colors, Blip Bench and 2 speed tests a day). Pro unlocks unlimited and scheduled speed tests, the Cable Speed Test, traceroute and the hop map, Keep Awake, drive health, external disks, monochrome and custom colors, history and export, every Shortcuts action, and ending processes. Restore Purchase is on the Pro screen: Settings › Pro on Mac.

## keywords
system monitor,cpu usage,memory pressure,menu bar,activity monitor,gpu,battery health,fan speed,mac

## promotional_text
Now on iPhone and iPad. Live vitals, Blip Bench, graded speed tests: one app across Mac and iOS. Extras like traceroute are optional Blip Pro (in-app purchase).

## whats_new
2.1.1 — Blip Pro, optional.

* Blip Pro is a completely optional one-time in-app purchase that unlocks the paid features, each labeled Pro. The basic monitor, Blip Bench and 2 speed tests a day stay free.
* New Cable Speed Test (Pro, in-app purchase) qualifies an Ethernet run at 1, 2.5, 5 or 10 Gbit/s against any iperf3 server: throughput both ways, retransmits, UDP loss and jitter, latency and the negotiated link speed, with a verdict that tells a bad cable from a busy server.

## whats_new_macos
2.1.1 — Blip Pro, optional.

* Blip Pro is a completely optional one-time in-app purchase that unlocks the paid features, each labeled Pro. The basic monitor, Blip Bench and 2 speed tests a day stay free.
* New Cable Speed Test (Pro, in-app purchase) in Settings qualifies an Ethernet run at 1, 2.5, 5 or 10 Gbit/s against any iperf3 server: throughput both ways, retransmits, UDP loss and jitter, latency and the negotiated link speed, with a verdict that tells a bad cable from a busy server.

## whats_new_ios
2.1.1 — Blip Pro, optional.

* Blip Pro is a completely optional one-time in-app purchase that unlocks the paid features, each labeled Pro. The basic monitor, Blip Bench and 2 speed tests a day stay free.
* New Cable Speed Test (Pro, in-app purchase) on the Speed tab qualifies an Ethernet run at 1, 2.5, 5 or 10 Gbit/s against any iperf3 server: throughput both ways, retransmits, UDP loss and jitter, latency and the negotiated link speed, with a verdict that tells a bad cable from a busy server.

## marketing_url
https://wemiller.com/apps/blip/

## support_url
https://wemiller.com

## privacy_policy_url
https://wemiller.com/privacy

## availability
<!-- Store policy — applied by: rocket territories "Blip" --apply   (_shared/rocket/docs/compliance.md)
     free app with one optional non-consumable IAP (Blip Pro) — worldwide; encryption is exempt (plist NO), so no ANSSI filing applies (owner call 2026-09-01) -->
exclude:
new_territories: yes

## price
<!-- Base-territory (USA) customer price — applied by: rocket price "Blip" --apply -->
free
