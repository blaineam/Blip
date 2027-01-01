# Changelog

## Unreleased: new card pictures, license key upkeep, privacy manifests

- **Plans screen:** new pictures on the cards. iPhone and iPad keep the drawn picture at the top. A build without the private hand-off shows the drawn art.
- **Plans button:** now a gem that wiggles now and then until something is paid for, and a small gray outline afterwards.
- **Mac direct download and Homebrew:** a license key is kept up to date in the background every six hours, and for up to 30 days past its date. No key means no call to the license service.
- **Miller Suite:** the vendored package is refreshed; plan checks follow the App Store more closely.
- **Apple privacy manifests** for the apps, widgets and helper.

## Unreleased: the plans are one tap from the main screens

- **iPhone and iPad:** a gem button (named **Plans** for VoiceOver) in the top bar of the Overview screen opens the plans screen.
- **Mac App Store:** the same button sits beside the Mac, macOS and uptime lines of the menu bar panel.
- The shared Miller Suite package is refreshed: the plans screen stops waiting when the App Store does not answer, and each app uses the best active plan that covers it.
- Once Blip Pro is unlocked (own purchase, earlier buyer, Miller Suite or Ultimate) it becomes a small quiet icon in the same place, for managing plans. It never shows the loud style before the purchase state is known. The direct download and Homebrew builds sell nothing and have no button.

## App Store 2.1.7 (Mac, iPhone, iPad): new plans screen, earlier buyers, Miller Suite

**Free for everyone:** the live monitors, Blip Bench, ping, widgets, category colors, the internal disk, and two internet and two disk speed tests a day.
**Blip Pro** (one optional in-app purchase) unlocks the rest. **Miller Suite** and **Ultimate** include Blip Pro. Paid features are completely optional.

- **New plans screen** (iPhone, iPad, and a sheet from Settings > Pro on the Mac App Store build): Blip Pro first, then Miller Suite (monthly, yearly) and Ultimate (monthly, yearly, one-time Lifetime), with Restore, Redeem code, Terms, Privacy, Manage Subscription and the optional-support note. Prices come only from the App Store. It replaces the Pro sheet and the separate Miller Suite plans card. The card pictures come with the private hand-off, with drawn art where there is none.
- **Says only what is true on your device:** iPhone and iPad no longer list Keep Awake, scheduled tests, menu bar colors or drive health. The Mac App Store build says which features need the free Blip Helper (traceroute, drive health, the closed lid, ending processes).
- **Nobody is sold what they have:** an owner, an earlier buyer or a member sees Blip Pro as theirs; a Suite member is offered only Ultimate, an Ultimate subscriber only the Lifetime, and a running subscription is mentioned beside a one-time purchase.
- **Anyone who paid for Blip on the Mac App Store before it became free** (first purchase before 2026-08-22) has Blip Pro, with nothing to buy. TestFlight, App Review and Xcode builds never qualify. docs/PRO.md, README and the site FAQ (nine languages) say so.
- **Plans bought elsewhere show up without relaunching:** Blip checks again when it comes forward (iPhone and iPad) or its menu bar panel is opened (Mac), at most once a minute.
- **Miller Suite:** the vendored package is updated; plans bought in other apps are found through the standard shared keychain groups and iCloud, without reading entitlements through private calls.
- **Building:** `Scripts/sync-paywall-art.sh` (run by xcodegen) copies the private bundle pictures and app list into the git-ignored `Paywall/Private/`. Store archives need them.
- **Fixed (Mac): sections closing themselves on smaller screens.** Opening Speed Test or Traceroute could make the panel tall enough to scroll, which rebuilt it and collapsed the section again. The panel now keeps one scroll view, so what you open stays open.
- **Fixed: a slow purchase check could overwrite a newer one** and lock Blip Pro again until the next check.
- **Fixed: a member could be offered a plan they already had** while the membership was still being read. Plans now appear only once it has answered.
- **Fixed: Blip Pro waiting for approval, unverified or unavailable** now says so instead of doing nothing.
- A Suite subscriber whose plan renews through another app is told that Ultimate bought in Blip does not replace it. Old messages no longer reappear when the plans screen is opened again.
- The App Store descriptions and website no longer say there are no subscriptions.
- The direct download and Homebrew builds are unchanged: they sell nothing.

## Windows 2.1.7, Linux 2.1.7 beta 1, Android 2.1.7 rc 1: release texts say what is free and what is Blip Pro

- **Windows and Linux release notes, Microsoft Store text (nine languages):** they called every feature free. They now list what is free and what the optional Blip Pro purchase unlocks.
- **Google Play edition:** after the day's last speed test the line says only "You can run this test again tomorrow." It no longer names a number.
- **Android release notes:** traceroute has hop locations on Android, not a map.

## Android: the Google Play edition no longer mentions Blip Pro

- **Google Play:** features the Play edition doesn't have are gone from its screens instead of shown locked: the Line tab, Traceroute and hop locations, SD card and USB targets in the disk test, Share snapshot, the launcher shortcuts, the Blip Pro section in Settings, and the Pro badges and sheet. The network tab is ping only. Nothing is unlocked and every limit stays; after the day's second speed test one plain line says "That's today's 2 speed tests. You can run more tomorrow.", in all nine languages.
- **Direct APK:** no change. Blip Pro, its sheet and the license key work as before.
- **Google Play listing:** the store text in nine languages no longer describes traceroute, the Cable Speed Test, launcher shortcuts or the snapshot file, which that edition doesn't have.
- **Under the hood:** the Pro surfaces moved to `src/direct`; the Play edition ships its own string catalog and native string table without the paid wording (`android/tools/paid_strings.py`). CI now runs the Play edition's unit tests and scans the built bundle (`android/tools/check-play-purity.sh`). Design: `docs/PRO.md`, "The Google Play edition".

## QA: tests no longer spend the daily free speed tests

- Two Mac tests depended on the machine they ran on: the panel render tests ran real speed tests against the live daily allowance, and the purchase-screen renderer failed without a price file. Both now run the same on any machine. No change to the app.

## Blip Pro is free for Miller Suite and Ultimate — 2026-12-15

- **App Store (Mac, iPhone, iPad):** an active Miller Suite or Ultimate subscription unlocks Blip Pro, alongside the one-time purchase. Either one keeps Pro on its own; neither can take it away from the other.
- **Mac direct download and Homebrew:** a Suite or Ultimate subscriber can paste a Blip Pro license key in the Pro screen to unlock Pro; it is checked on the device, refreshed in the background and never removes anything else. There is still no purchase in these builds.
- **Windows, Linux, Android (direct):** the licensing service issues the usual Blip Pro license to Suite and Ultimate subscribers, so no app change.

## Windows: the Microsoft Store build no longer offers a Store add-on — 2026-12-15

- **Windows:** Blip Pro in every Windows build, the Microsoft Store package included, is a license key from the licensing service (Stripe checkout, "I've paid", Activate), so `blip-cli` and the other Pro features work the same everywhere. The Store `blip_pro` add-on purchase, restore and price lookup were removed.

## Terms of Use and Privacy links (App Store) — 2026-12-14

- **App Store:** the Blip Pro paywall now shows Terms of Use (Apple's standard EULA) and Privacy Policy links, and the Terms of Use link sits next to the privacy link in the App Store description, in all 9 languages. Apple requires both wherever a purchase is offered.

## Android: backups turned off — 2026-12-13

- **Security (Android):** `android:allowBackup` is now `false`, so Auto Backup and `adb backup` no longer copy the app's settings, saved server addresses and speed-test history off the device. Trade-off: that data does not carry over to a new phone through Google backup; it starts fresh.

## iOS App Transport Security tightened — 2026-12-13

- **Security (iOS):** the app no longer sets `NSAllowsArbitraryLoads`. Plain HTTP is allowed only on the local network (IP addresses, `.local` and single-label names) through `NSAllowsLocalNetworking`; everything else must be HTTPS. For the self-hosted speed test server, a bare address now gets `http://` when it is local and `https://` otherwise, and an explicit `http://` to a public hostname is refused with a clear message. Test: `testServerAddressDefaultsAndRefusals`.
- **Repo:** removed the stale `Casks/blip.rb` (1.8.0, `sha256 :no_check`). The published cask lives in `blaineam/homebrew-tap` and pins the real SHA-256 for every release (checked against v2.0.14).

## Blip Pro: an optional one-time unlock for everything beyond the basic monitor (Mac, iPhone/iPad, Windows, Linux, Android) — 2026-12-10

Blip stays MIT-licensed. The free app is the basic monitor; **Blip Pro** is one optional, one-time purchase that unlocks everything else. It funds new features and the fixes each new device and OS release needs, and it is never required to look at your system. The split and the entitlement design are in `docs/PRO.md`.

- **Free:** the menu bar / tray / popover and the panels for CPU, memory, GPU, network (throughput, interfaces, addresses, WAN and router ping), internal disk usage and I/O, battery, thermals and fans, system info and the top-processes list; layouts, detail-panel styles, category colours; widgets; Blip Bench; and the internet speed test and disk speed test up to **2 runs a day each**.
- **Blip Pro unlocks:** unlimited speed tests (`speedTests`) and scheduled tests (`scheduledTests`); the Cable Speed Test (`cableSpeedTest`); live traceroute/MTR and the geolocated hop map (`traceroute`); Keep Awake (`keepAwake`); drive health (`driveHealth`); external disks (`externalDisks`); monochrome and custom colours (`customColors`); saved history and export (`historyExport`); every Shortcuts action and every `blip-cli` command (`automation`); and ending a process (`processControl`).
- **The daily allowance:** one rule (`SpeedAllowance`) on every platform lets the internet speed test and the disk speed test run 2 times each per local day without Pro; the limit is shown before a run, never as a surprise after it.
- **No grandfathering:** people who had Blip before Pro get no free unlock, and the earlier grandfathering provider is removed on every platform. Anyone using something that is now Pro (scheduled tests, a monochrome or custom colour, external disks, Keep Awake settings and the like) gets **one** prompt after launch with two buttons: *Unlock Blip Pro* or *Turn Off Pro Features*, which switches every listed feature off in one click. The prompt does not return.
- **The Mac direct download and the Homebrew cask are free-only:** they carry no Pro and no license key. Locked controls there say Pro is in the App Store version and link to it. The Mac App Store, iPhone and iPad use one non-consumable in-app purchase, `com.blainemiller.Blip.pro`, as a universal purchase (StoreKit 2, cached last-verified answer for offline start). Google Play carries no purchase at all (the Play build is the free features only; Blip uses no Play Billing in any app) and the Microsoft Store a durable add-on `blip_pro`. The Windows and Linux direct downloads and the sideloaded Android APK unlock with a `BLP1` licence from the shared licensing service: bought once in the app (checkout opens in the browser, the app claims it), verified offline against pinned keys (test until the live cutover), refreshed in the background with a signed revocation list and a 7-day offline grace; the Google Play build compiles none of it.
- **Miller Suite:** plugs in as one more entitlement source (`Source.suite`) next to store and license; adding it is one new provider, with no gate changes.
- **Honest by design:** Blip is open source, so anyone can build it with the checks removed, and nothing tries to stop that: no obfuscation, no server round-trips, no anti-tamper. The purchase buys the official, signed, updated build and the maintainer's time.
- **The optional-support note:** every paywall surface shows that Blip Pro is completely optional, that Blip is one of more than 24 apps maintained by one person, and that the free app stays free either way, translated into all nine app languages.
- **Store copy and site:** App Store descriptions label every Pro feature as an in-app purchase beside the mention (guideline 2.3.2), add a Blip Pro paragraph that lists what it adds and what stays free (including the 2 daily speed tests) in all nine languages, and the review notes describe the purchase and Restore Purchase (Settings › Pro on Mac, Settings › Blip Pro on iPhone and iPad). The README gets a Blip Pro section with the builds table, and the site's "Is Blip really free?" and "What does Blip Pro add?" answers, the Homebrew answer (the cask is the free version) and the trust line are rewritten in nine languages. No price appears in any copy.
- **Tests:** the pure decisions (feature table, daily allowance, migration detection, license verification, provider union) are unit-tested on every platform: `BlipTests/BlipProTests.swift`, `desktop/crates/core/src/entitlement`, `android/app/src/test/.../ProAccessTest.kt`, plus the mobile suites. Soren suites `pro-unit`, `pro-ui-macos` and `pro-ui-ios` drive the gates in the Hank guest only.

## Android is a closed beta on Google Play — 2026-12-10

Docs and site only. Nothing was deployed, tagged or released.

- **Site (`docs/`):** a callout on the marketing page ("Android is a closed beta") with the three steps: join the Apps By Blaine Testers Google group, opt in on the Play testing link with the same Google Account, install from Play. It says to stay opted in for 14 days and that the APK on GitHub still works. The "open to anyone" wording is gone from the cross-platform lede, the Android FAQ answer and the join answer on both the home page and the FAQ page, and the join link reads "Join the Android closed beta". All in the nine languages (`Scripts/check-site-i18n.mjs` passes). Group and opt-in URLs are the ones the FAQ already carried.
- **Release docs:** the README's Android section and the `Play` workflow notes say bundles go to the closed-testing track with testers limited to that group. New `android/PLAY_CLOSED_TESTING.md` has the click-by-click Play Console steps (owner, once).
- **`android/tools/play.mjs`:** `bundle` now writes its draft to the closed-testing track (`alpha`) instead of internal testing, with the test updated. It still cannot release to production.

## Cable Speed Test: every string in all nine languages, gated in CI — 2026-12-10

The feature now reads in English plus the 8 shipped languages on the Mac, iPhone, Windows, Linux and Android, down to the runner notes, the OS and protocol errors, the share card and the permission prompt.

- **Gate (new):** `Tools/check_linetest_i18n.py`, run by the new `Line Test translations` workflow (python only, on every change to the feature's sources or catalogs). It reads the feature's own source (Swift `String(localized:)`/`Text`/`Button`/`Label`/`tile`, Rust `t`/`tf` and the core's sentences, Kotlin `t`/`L.t`) and fails when a string is missing from a catalog, empty in any of the 8 languages, has different placeholders from the English, or is still identical to the English. Brand and technical tokens (Mbit/s, iperf3, TCP, UDP, USB, Wi-Fi, ms) don't count as words; the few real cognates (Download, Jitter, Full duplex ...) are listed with a reason in `Tools/linetest_i18n_allow.json`. `--self-test` proves the gate fails on a missing, English or mismatched row. The workflow also runs both `gen_strings.py` and fails on a diff ("Strings are current").
- **Errors translated (core):** every iperf3 and OS error is a translatable template now (`Couldn't reach %1$@:%2$@...`, `Couldn't resolve %1$@.`, the control, UDP-port and data-stream failures, unexpected state and bad-length replies, server errors), and the common OS failures (connection refused/reset/aborted/timed out, no route, network unreachable, permission denied, address in use) are UI phrases rather than the OS's English. Hostnames, ports and an unknown OS message still pass through as given. `Error::localized()` renders them; `Display` stays English for logs and the CLI. The raw serde and resolver text that used to trail some messages is gone (it was English noise). New core test `error_sentences_are_translated`.
- **Titles localized:** `Report::localized()` now localizes the verdict headline too (Android's bridge sends it), and the English headline for host-limited is "Line clean, host-limited" on every platform (the desktop core said it with a dash).
- **Mac and iPhone:** the USB-port sentence, the share card's "Measured with Blip" and its "Jitter" label, the loss caption and the iperf3 protocol messages ("state 3 instead of TEST_RUNNING", "bad results length ...") are now localized; "Loss" was missing from the iPhone catalog. The local-network permission prompt, which was English in every language, is now translated (`InfoPlist.xcstrings` for both apps) and names the feature by its in-app name.
- **Android:** "duplex intégral" in French; the Rust-side errors and notes arrive in the app language (the polled `lineState` error is localized, so a refused connection reads in German on a German phone).
- **Store and site copy:** the 2.0.14 notes in all nine `appstore-metadata` files call the feature by its in-app name in each language (it said "Line Test" everywhere); the Google Play and Microsoft Store descriptions gain a Cable speed test bullet in all nine languages (they didn't mention it).
- **Strings:** 30 new core templates, 8 new Apple keys, `strings.rs` and `assets/strings.json` regenerated.

## Cable Speed Test on Windows and Linux: findings in all nine languages — 2026-12-09

The Windows/Linux Cable Speed Test showed its "Why" findings in English in every language (the Mac, iPhone and Android already translated them).

- **Translatable findings (core):** each finding now carries its English template and arguments (`Finding.tpl` / `args`, optional in saved JSON, so older history still loads) next to the English `message`, and `Finding::localized()` renders it in the active UI language. The Network panel uses it; the CLI report stays English. Direction words, "a lower speed" and the CPU hints are translated fragments, so a German line reads end to end in German.
- **Nine languages:** 33 new templates (link, duplex, retransmits, latency, stability, UDP, throughput and the host-limit reasons) translated into the 8 languages in `desktop_strings.json`, `strings.rs` regenerated. Positional placeholders keep word order right in Japanese, Korean and Chinese.
- **Gate:** the new core test `every_finding_template_is_translated` runs every verdict branch and fails when a template lacks a translation in any language or its placeholders differ from English.
- **Fixed (found by the QA pass):** the Android core did not compile (`libc` has no `tcp_info` on Android), so Android CI had been red since the Android screen landed; retransmits now come through a local `tcp_info` prefix and the shrunk-APK smoke run on API 29 and 35 passes. The finding dots are painted instead of the U+25CF glyph (egui panics on a glyph a font set lacks: the Fedora CI render test failed). `android/assets/strings.json` regenerated (its CI step failed on every push). openSUSE Tumbleweed CI installs with `--force-resolution` (rolling-repo conflict).
- **QA:** the Android smoke now visits the Line tab, and with `LINE_SERVER=host:port` runs a test end to end; the Mac and iOS shot tests gain a live run (`LT_LIVE_SERVER`) that captures the running and result views, and a clean 10G line is asserted to read "Qualified for 10G" in the UI.
- **Android emulator, end to end in CI:** the smoke job starts an iperf3 server on the runner and the Line screen runs a full test against it from the API 29 and API 35 emulators (verdict header, gauges and reasons checked); the smoke now fails only on Blip's own crashes or ANRs, not the emulator's Bluetooth stack aborting. Two clean runs on both APIs.
- **The QA gate needs no attached hardware.** The line-test checks no longer depend on a wired adapter, a NAS or a router. The real runner and verdict are driven against a real stock `iperf3 -s` that the test starts itself: on loopback (a clean virtual link whose media is unknown, which must read as unknown, not Wi-Fi and not a failure) and, on Linux, across a veth pair between two network namespaces shaped with `tc netem` (`desktop/tools/hermetic-linetest.sh`, run by the new **Hermetic QA** workflow): clean at 1G and 10G reads Qualified (veth moves well over 100 Gbit/s), a link negotiated below the target fails on the link, 2% loss fails on TCP retransmits and UDP loss in both directions, a 200 Mbit/s rate limit with no loss reads host-limited (a clean line), heavy delay jitter warns on jitter and latency and fails on UDP loss. The Mac/iOS runner has the same loopback checks (`LineQualityLiveEngineTests`, run in the Tart guest with a bundled iperf3: Qualified for 10G at 28/32 Gbit/s, Qualified for 1G, link unknown). Android stays on the emulator CI job (API 29 and 35, a real iperf3 server on the runner); desktop stays on the runners and distro containers. Checking a physical line (`LT_LIVE_SERVER`, optional `LT_EXPECT`) is a manual extra that skips when no server is named; it is not part of the gate.
- **Fixed (found by the hermetic gate):** on a link that reorders or drops packets the UDP handshake could fail ("Unexpected reply to the UDP handshake") and the UDP tests silently didn't run. The handshake now treats any datagram from the server as proof it was taken (a download's first data can overtake the reply), and asks again only if nothing answers within two seconds.
- **Runner notes translated:** "The UDP … test couldn't run" and the server-refused sentence are now translatable in all nine languages (the OS or protocol detail that follows passes through as the system gives it), and Android shows every finding in the app language instead of English.

## Cable Speed Test on Android — the Line Test as a speed test — 2026-12-09

Android gets the Line Test as a new **Line** tab beside Speed, with the same design as the Mac, iPhone, Windows and Linux (the first Android version of the feature; nothing existed in `android/` before).

- **One big Start:** once an iperf3 server is set a single large button runs the test. The server is remembered, the last five are chips, and target (1G/2.5G/5G/10G), length and streams sit behind an Advanced disclosure. Run again and New test after a result.
- **Live:** download and upload gauges scaled to the target, a per-second graph of both, and the phase (link, latency, TCP download/upload, UDP). The core now has a polled `lineStart` / `lineState` / `lineTestCancel` JNI bridge (`LineTester`), so the screen follows the run second by second; `LineState` keeps the finished phases' samples so download stays on the graph during upload.
- **Result:** verdict header (pass green, host-limited blue, Marginal purple, fail red; never yellow or gold), big gauges against the target, latency/jitter/loss tiles, link badge and the reasons. The core's verdict is English, so the app rebuilds each reason from the measured numbers in the UI language (unknown codes fall back to the core's sentence).
- **Share:** a 1080 x 1350 PNG card through the Android share sheet (verdict and target, big down/up, link speed and duplex, latency/jitter/loss, small graph, date, Blip mark, optional label) and the plain-text report. `ShareCard` has no field for an address, hostname, interface name or MAC, and the report omits them too; tests assert it.
- **Wired interface:** the Ethernet `Network` is chosen by the server's subnet (else any Ethernet network, else Android's active one) and the process is bound to it for the run (`bindProcessToNetwork`), so a USB Ethernet adapter carries the test even when Wi-Fi is the default route. Wi-Fi is detected and warned about before and in the verdict.
- **Link facts, honestly:** Android gives apps no negotiated speed or duplex on most devices. Blip reads `/sys/class/net/<if>/speed` and `duplex` where allowed; when unreadable the verdict and the badge say "Link speed unreadable" and lean on throughput, retransmits and loss. `NetworkCapabilities` bandwidth hints are not used: they are placeholders.
- **USB limit (core, all platforms):** `LinkInfo` gains `usb_limit_mbps`. A run whose throughput sits at or under a USB 2.0 ceiling (about 480 Mbit/s) with no retransmits reads **host-limited, not the cable** (finding `link.usb`, throughput fail in the host category); retransmits keep the cable in the frame. Android finds it from the adapter's USB bus version (`UsbDevice.version`, no permission). Rust tests in `verdict.rs` and the bridge.
- **Bridge fix:** concurrent first calls to `init` no longer race (a second caller could see the core before it existed).
- **Nine languages:** 49 new strings in all 8 translations plus the shared catalog; `assets/strings.json` regenerated. New JVM tests: server parsing, recents, network choice, subnet math, sysfs/USB parsing, report parsing, reasons in German and English, the share card, and the Line screen in every state.

## Cable Speed Test — the Line Test redesigned as the local speed test — 2026-12-09

The Line Test is now the local sibling of the internet speed test (Mac and iPhone/iPad; the Rust and Android lanes follow separately).

- **Placement:** Mac: a "Cable Speed Test" section in the Network panel beside the internet Speed Test (server, Start, live figure, last verdict) with "Open full view" for the full window; the Settings tab is gone, Settings keeps configuration only. iPhone/iPad: the Speed tab entry is now a card showing the last verdict and figures.
- **Speed-test feel:** one big Go button once a server is set; the server is remembered, with a menu of recent servers; target, length, streams and an optional share label sit behind an Options disclosure. While it runs: animated download and upload gauges (scaled to the target), a live throughput graph, the phase (link, latency, download, upload, UDP) and a progress bar. The result shows big figures with a bar against the target (tick = what a healthy run needs), a verdict header, the per-second graph, latency/jitter/loss/retransmit tiles, a link-speed/duplex badge and readable reasons. Marginal is purple (no yellow or amber).
- **Share card:** a PNG card (verdict and target, big down/up, link speed and duplex, latency and loss, small graph, date, Blip mark) with an optional label such as "Office run". It never carries a server address, hostname, IP, MAC or interface name. Mac: Share menu with Copy image, Save PNG… and the system share sheet. iPhone/iPad: share sheet with the image and the plain-text report. `LineShareCard` is a pure model with unit tests for contents and omissions.
- **Wired interface on iPhone/iPad:** with a USB-C Ethernet adapter, every socket is bound to the wired interface (`IP_BOUND_IF` / `IPV6_BOUND_IF`) instead of following Wi-Fi's route, and latency uses TCP connects on that interface. Devices whose own USB port is slower than the target (Lightning iPhones, iPhone 15/15 Plus/16/16 Plus/16e: USB 2.0, 480 Mbit/s) are reported as **Limited by this device's USB port**, a host limit, never a bad cable; real line faults (retransmits, flapping) still fail. iOS has no API for the port's speed, so this is a per-model table and unknown newer models are not guessed.
- **Nine languages** for every new string; site feature card and README updated.

## Cable Speed Test on Windows and Linux — the Line Test as a speed test — 2026-12-09

The Network panel's Line Test is now the **Cable Speed Test**, the local sibling of the internet speed test, matching the Mac and iPhone (Android follows separately).

- **One big Go:** once a server is set, a single large button runs the test (Run again after a result). The server is remembered and the last five are one tap away; target, length and streams sit behind an Options disclosure.
- **Live:** animated download and upload dials scaled to the target, the phase (link, latency, TCP download/upload, UDP), a progress bar and a per-second graph of the run so far.
- **Result:** verdict header (Marginal is purple, never yellow or amber), big down/up figures each with a bar against the target, link speed and duplex badge, latency/jitter/loss tiles and the readable reasons.
- **Share card:** a PNG card (verdict and target, big down/up, link speed and duplex, latency and loss, small graph, date, Blip mark) with an optional label. `ShareCard` has no field for a server address, hostname, IP, MAC or interface name, and tests assert none can appear. Save PNG and Copy image render it on the CPU from the same egui drawing as the preview (no window or GPU needed, so it works from the tray popover); Copy report keeps the plain-text report.
- Translated titles for the verdict; 18 new strings in all 8 languages; new headless render test for the ready, running and finished states.

## Build tooling — App Store upload no longer fails ITMS-90284 — 2026-12-09

- **Fix:** `Scripts/asc-upload.sh` now re-signs the archive's nested resource bundles (`Contents/Resources/*.bundle`, e.g. `MillerKit_MillerKit.bundle`) with the Apple Distribution identity before exporting. The archive is built with Apple Development signing, which also dev-signed those bundles, and App Store Connect rejected the Mac upload with "ITMS-90284 Invalid Code Signing". 2.0.14 had needed a manual `codesign` of that bundle; the script now does it, and fails early if no Apple Distribution identity for the team is in the keychain.

## Line Test — verdict no longer calls a clean line Marginal — 2026-12-09

- **Fix:** a perfect 10G run (9.39/9.42 Gbit/s, 0 retransmits, UDP up 0.049% loss, jitter 0.009 ms, 10G full duplex) read "Marginal" because of that 0.049% UDP loss. Audited every warning path in Swift and the Rust core: UDP loss up to 0.1% is now a note, never a downgrade; UDP jitter only warns above 5 ms and never fails the line on its own; a single stray lost ping (up to 1%) and a latency p99 under 20 ms are noise; a single slow second is host noise (it takes two to warn). Retransmit, link, flapping and corroborated-loss failures are unchanged. Boundary tests for the owner's exact run in both implementations.
- Windows: the Line Test mock server now opens its UDP port before announcing stream creation, fixing four core tests that failed only on Windows.

## Unreleased — Line Quality: qualify an Ethernet run up to 10 Gbit/s

A new **Line Test** (Mac: Settings → Line Test; iPhone/iPad: Speed tab → "Test a cable run"; Windows and Linux: `blip-cli line-test` and a Network-panel section; Android: JNI bridge only) that answers "is this cable run good for 1 / 2.5 / 5 / 10 Gbit/s?". Point it at any stock `iperf3 -s` (port 5201); Blip speaks the iperf3 protocol itself, so nothing is bundled.

- **Measures:** TCP throughput down and up over several parallel streams (default 4, up to 16) so 10 Gbit/s can be saturated; TCP retransmits (the Mac/iPhone read their own stack's count for uploads, the server's for downloads; "not reported" is never shown as zero); UDP loss and jitter both ways at 40% of the target rate (capped at 500 Mbit/s); 100-probe latency distribution (min, average, p50, p95, p99, max, jitter, loss); per-second throughput stability over the run; the negotiated link speed and duplex of the interface that reaches the server. Quick (about 40 s) or sustained (2, 5 or 10 minutes).
- **Verdict against a target (1G / 2.5G / 5G / 10G):** *Qualified*, *Marginal*, *Line clean, host-limited* or *Not qualified*, with the reasons. The verdict keeps cable problems apart from host limits: a downshifted link, half duplex, retransmits, UDP loss that comes with them, jitter or throughput collapses fail the **line**; a clean line that falls short of the target (for example a NAS whose iperf3 server is CPU-bound at 97%) is reported as host-limited, with the server's CPU and this device's CPU as evidence, not as a bad cable. A TCP run needs 90% of the achievable goodput (10G: 8.46 Gbit/s).
- **UDP loss is attributed carefully:** loss with clean TCP, ping and link is noted as a receive-buffer/CPU limit on one host (a cable fault would drop TCP frames too). It does not lower the verdict: a clean run with only that note is still Qualified. The UDP sender paces smoothly (no catch-up bursts) because a stock Linux iperf3 server's default receive buffer drops bursts.
- **Pick a lightly loaded server.** The measuring device at the far end limits the result: a NAS whose iperf3 server runs at 97–99% CPU capped upload near 6 Gbit/s on a clean 10G cable. Blip reports the server's CPU and calls such a run host-limited, but for a clean qualification use a router or spare computer (a Firewalla Gold Pro, 4 cores, qualified the same cable 10G full duplex with clean TCP and ping). Blip's hint under the server field says so.
- **Share:** the iPhone shares a plain-text report; the Mac copies it.
- **Under the hood:** `Shared/Net/LineQuality/` (iperf3 client over BSD sockets, link probe via `SIOCGIFMEDIA`, runner, verdict) is shared by the Mac and iOS apps; the Rust core mirrors it (`desktop/crates/core/src/linetest/`), with the same thresholds and finding codes.
- **Tests:** every verdict rule and boundary, link-media decoding, latency and UDP statistics, and the client against an in-process mock iperf3 server on loopback (TCP and UDP both ways, busy/denied, cancel, UDP blocked). Run against a real 10GbE NAS: 8.4–8.7 Gbit/s download, 5.8–7.3 Gbit/s upload with the server's iperf3 at 97–99% CPU, no retransmits, link 10 Gbit/s full duplex → "Line clean, host-limited".
- **Note (macOS Local Network privacy):** a command-line binary that isn't Apple's can fail to reach LAN hosts with "No route to host" until it is allowed under Privacy & Security → Local Network. The Blip app asks like any app.
- **Known gap:** Android has the Rust bridge but no screen yet. Everything else is translated into the Big 8.

## Blip for Windows 2.1.2 and Linux 2.1.0-beta.4 — 2026-12-09

- **New: Line Test.** Qualify an Ethernet cable run for 1, 2.5, 5 or 10 Gbit/s against any stock `iperf3 -s` server, from the Network panel or `blip-cli line-test`. Same measurements, thresholds and verdicts as the Mac and iPhone apps, in the same nine languages.

## Blip for Windows 2.1.1 — 2026-12-02

Updated libraries; no behavior change.

- **Dependencies:** `wry` 0.58, `tray-icon` 0.27, and `windows`/`windows-core` 0.101.
- **Fixed:** bold text in Japanese, Chinese and Korean had no fallback font, so those characters had nothing to draw them.

## Blip for Linux 2.1.0-beta.3 — 2026-12-02

Still a beta. Updated libraries; no behavior change.

- **Dependencies:** `wry` 0.58, `tray-icon` 0.27 and `x11rb` 0.14.
- **Fixed:** the installer ended with "XDG_CURRENT_DESKTOP: parameter not set" and a failing exit code when run over SSH or from a text console.
- **Fixed:** the system line repeated itself ("Debian GNU/Linux Linux (Debian GNU/Linux 13)").
- **Fixed:** on desktops whose fonts have no `▶` character (such as Fedora's default), the Run Benchmark and Run Test buttons showed an empty box.
- **Fixed:** bold text in Japanese, Chinese and Korean had no fallback font.

## Unreleased — store builds for Windows and Android

- **Dependencies (Windows, Linux, Android):** `wry` 0.58, `tray-icon` 0.27, `x11rb` 0.14, `windows`/`windows-core` 0.101 and `jni` 0.22 (the Android bridge now uses `EnvUnowned`/`Env`). No behavior change.
- **Android toolchain:** Gradle 9.9.3, Android Gradle Plugin 9.5.3 (built-in Kotlin), Kotlin 2.4.21, Compose BOM 2026.11.01 (compiles against API 37.1; the app still targets 36), Navigation 2.10.2, Robolectric 4.18.1 and org.json 20260814. The build, unit tests, lint and release build pass, and the app runs on an emulator.
- **Microsoft Store package:** `windows.yml` packs an MSIX for x64 and ARM64 and bundles them. In a Store package, Blip leaves installing, updating and removing to Windows, and Launch at login uses the package's startup task. CI registers the package and checks both.
- **Public speed test (Google Play build):** it opens openspeedtest.com in your browser, because that page carries ads and Google's tags and shouldn't load out of sight inside the app. Tests against your own server still run in the app. The GitHub APK is unchanged.
- **Microsoft Store build:** the public speed test opens OpenSpeedTest’s page in your browser instead of running it out of sight in a hidden web view, as on Linux and Google Play. Self-hosted servers still graph in the app. It also leaves out the donation links, as the Play build does.
- **Windows and Linux: bold text in Japanese, Chinese and Korean.** The bold style had no Asian-language fallback font, so those characters had nothing to draw them.
- **Google Play beta:** it’s open; the site, FAQ (nine languages) and README explain how to join it.
- **Google Play graphics:** `android/tools/screenshots.sh` captures the store screens from an emulator, `frame-screenshots.py` frames them in Monkr and `feature-graphic.mjs` draws the feature graphic. Debug builds can show a neutral device name for this; release builds can’t. Screenshots and feature graphics for all nine listing languages are in `android/play/shots/` (JPEG) and `android/play/graphics/`. The **Play** workflow’s new `images` action checks them against Play’s rules and uploads them.
- **Google Play uploads:** the by-hand `Play` workflow (`android/tools/play.mjs`) checks access, validates or applies the nine-language store text, and uploads a bundle to internal testing as a draft. It cannot release to production.
- **Google Play bundle:** `android.yml` builds a signed app bundle (`.aab`) with Blip's release key, aligned for 16 KB memory pages. The Play build leaves out the donation links.
- **Fixed (Android):** tapping a speed-test server's name in Settings did nothing; only the radio button worked.
- **Fixed (Android):** the benchmark could report throttling one percent low (19% for 20%). It now rounds like the Mac and iPhone.
- **Fixed (Windows and Linux):** `blip-cli set launchAtLogin` reports a failure instead of ignoring it, and `blip-cli install-info` shows how Blip was installed.
- **Tests:** Android's screens and app now run on the JVM against the real native core (line coverage 15% → 82%, with an 80% floor in CI). Windows and Linux CI measure Rust line coverage.

## Unreleased — Blip for Windows and Linux

- **Fixed:** the Linux installer ended with "XDG_CURRENT_DESKTOP: parameter not set" and a failing exit code when run over SSH or from a text console. (Blip was installed by then.)
- **Fixed:** the Linux system line repeated itself ("Debian GNU/Linux Linux (Debian GNU/Linux 13)").
- **Fixed:** on Linux desktops whose fonts have no `▶` character (such as Fedora's default font), the Run Benchmark and Run Test buttons showed an empty box. The triangle is now drawn by Blip.

## Unreleased — Blip for Android

### Added — Android
- **Blip for Android** (Android 10 or newer; arm64, armv7 and x86_64), modelled on the iPhone app and needing no runtime permissions: overview and detail screens for CPU, memory, storage, network, battery, thermals and device; Blip Bench; public and self-hosted speed tests; disk speed test; ping and traceroute with offline hop locations; home-screen widgets; launcher shortcuts; shareable Markdown snapshot; nine languages. Benchmarks and network tools use the same Rust code as Windows and Linux. No download is published yet.
- **Disk test:** results are measured with the page cache bypassed on Android too, and name the storage you picked. (Windows and Linux results now show the picked drive instead of the scratch folder.)
- **Signed APKs:** `android/tools/setup-signing.sh` sets up the release key and its GitHub secrets. `android.yml` builds a signed APK after the emulator tests pass, checks it against the recorded certificate, and drafts a prerelease for `android-v*` tags.
- **CI:** `android.yml` runs the unit tests and Android lint (warnings are errors), builds the shrunk release APK for all three ABIs, and runs a smoke test of it on Android 10 and 15 emulators.

## Blip for Linux 2.1.0-beta.2 — 2026-11-26

The first Linux download, released as a **beta**: it passes CI on x64 and arm64 Linux but hasn't been tried on real Linux desktops or devices yet (32-bit ARM is compiled only). Please [open an issue](https://github.com/blaineam/blip/issues/new?template=linux-beta.yml) for anything that doesn't work.

### Added — Linux
- **Easy bug reports:** Settings shows that the Linux build is a beta. Its **Report an issue** link opens a GitHub form with the Blip version, distribution, architecture and desktop filled in for you to check before submitting.
- **Blip for Linux, x64, arm64 and armv7, no root.** One build per architecture runs on any distribution with glibc 2.28 or newer: Ubuntu, Debian and Raspberry Pi OS, Fedora, Rocky/Alma/RHEL 8+, Arch and SteamOS desktop mode. Its only hard dependency is glibc; X11, Wayland, OpenGL, Vulkan and NVML are loaded if present. It lives in the system tray (StatusNotifierItem: KDE, Ubuntu's GNOME, Xfce, Cinnamon, MATE, LXQt, Raspberry Pi OS). Right-click opens a Blip / Settings / Quit menu. Where there's no tray it opens as a window.
- **Sensors Windows hides:** CPU package and die temperatures, GPU and drive temperatures, and fan RPM from hwmon and thermal zones. Throttling comes from Intel throttle counters, the Raspberry Pi firmware's throttle flags, or clock speed against base clock.
- **Drive health without root** through UDisks2: NVMe life remaining, spare, data read and written, power-on hours, unsafe shutdowns and media errors, plus ATA SMART status. Model, bus, SSD/HDD and temperature come from sysfs.
- **CPU, memory and disk detail from /proc:** user/kernel split, real load averages, page cache, zram, memory pressure from PSI, and per-disk I/O with active time and since-boot totals.
- **GPU load per driver:** AMD busy % and VRAM, Intel busy from RC6 residency, Raspberry Pi V3D per queue, NVIDIA through NVML, with names from the system's PCI ID database. Blip Bench's GPU leg runs the Windows GEMM as a WGSL compute shader on Vulkan or GLES 3.1, and skips software rasterisers.
- **Network:** interface kinds, link speed, the default route and DNS. Wi-Fi name, signal and bitrate and metered networks come from NetworkManager. Ping and traceroute/MTR use unprivileged ICMP ping sockets, falling back to the system tools where a distro disables them.
- **Keep Awake:** a logind sleep inhibitor (plus the lid switch on laptops) that logind drops if Blip dies, the desktop's idle inhibit via the XDG portal or ScreenSaver, and the mouse jiggle via XTest on X11.
- **Desktop integration:** process icons from installed apps, fonts via fontconfig, a single instance over an abstract socket, file dialogs through the XDG portal, XDG autostart for launch at login, and a per-user `install.sh` (`~/.local`, no root).
- **CI on real Linux:** `linux.yml` builds and tests on x64 and arm64 runners, with live checks of every Linux source and a GUI launch under Xvfb. It runs each glibc-2.28 build inside Rocky Linux 8, Ubuntu, Debian, Fedora and Arch containers, and a `linux-v*` tag publishes tarballs as a beta (a GitHub prerelease).

### Fixed — Windows/Linux builds
- **The popover footer and `blip-cli --version` name the full release version** (such as 2.1.0-beta.2), not just 2.1.0. This replaces 2.1.0-beta.1, which was out only briefly.
- **Linux TLS no longer depends on the distro's OpenSSL.** Windows still uses the OS's TLS (SChannel); Linux builds bundle rustls, so one binary works on Rocky 8 (OpenSSL 1.1) and Ubuntu 24.04 (OpenSSL 3) alike.
- **Thirteen duplicate source files** (`win/* 2.rs`, iCloud conflict copies) had been committed alongside the real ones. They're removed, and the desktop `.gitignore` now refuses such copies.

## Blip for Windows 2.1.0 — 2026-11-26

The first full release, for x64 and ARM64: GitHub release `windows-v2.1.0`. It is not code-signed. The entries below cover everything in it, including fixes made during its previews.

### Fixed — Windows
- **Blip no longer pegs a CPU core while a detail panel is open.** The fly-out re-sent its window position on every frame, and each command forces another frame, so it redrew without pause (Blip's own suggestion reported 100% CPU). Position and size now change only when they actually differ.
- **Speed-test grade badges wrap properly.** A badge that didn't fit the row was squeezed into a column one letter wide, leaving a large gap under the results.
- **Self-built PCs no longer show "System Product Name".** The motherboard's name is shown instead of the firmware placeholder (on Linux too).
- **HTTPS no longer crashes Blip.** In preview.2, downloading the traceroute map crashed the app, and so would any other https request: the public IP, the map update check, and https speed-test servers. Windows' own TLS was compiled in but never selected. Every HTTP client now selects it, and CI makes real https requests and downloads the map database on x64 and ARM64.
- **Detail panels use the screen's height.** The fly-out panels (and the popover) were stuck near their starting height and scrolled, because they measured themselves inside their own window. They now grow to fit their content, up to the height of the screen's work area.
- **Blip.exe now starts.** In `windows-v2.1.0-preview.1` it crashed while creating its window, before the tray icon appeared, with no message: loading the metric sources had put the main thread in COM's multithreaded mode, and the window library needs the single-threaded one (`OleInitialize failed: RPC_E_CHANGED_MODE`). The UI thread now claims its mode first. CI had only tested the data sources and the command line; it now launches the app and fails on a crash.
- **Starting in the tray no longer leaves an invisible window** on top of other apps.
- **Startup problems are visible:** `blip.log` in the data folder records each startup step, the graphics driver, tray icon errors, tray clicks and crashes, and a fatal error shows a message box.

### Added — Windows installer
- **`Blip.exe` installs itself, per user, without admin,** the same way Glint does. Opened from a download, it offers to copy itself and `blip-cli.exe` to `%LOCALAPPDATA%\Programs\Blip`, add a Start menu shortcut and a Settings › Apps entry with an uninstaller, start at login, and put `blip-cli` on your user PATH. Running a newer download offers to update the installed copy; running the same or an older one opens it. Choosing No keeps Blip portable, and Settings › General offers *Install Blip…* later. `--install` and `--uninstall --quiet` do it without questions. Updates and uninstalls ask the running Blip to quit first, so Keep Awake's lid change is undone. CI checks the full install → verify → uninstall round trip as a standard user on x64 and ARM64.

### Added — Windows
- **Blip for Windows 10 and 11, x64 and ARM64, no administrator rights.** It lives in the notification area with the Mac's popover and live detail panels: CPU, Memory, Disk, Network, GPU, Thermal, Bench, Battery and Keep Awake. Everything comes from APIs open to standard users: performance counters, IP Helper ICMP, storage and battery IOCTLs, DXGI, NVML and Direct3D 11.
- **Drive health without admin.** Physical drives are opened with no access rights, which is enough for the NVMe SMART/Health log (life remaining, spare, data written and read, power-on hours, unsafe shutdowns) and drive temperature sensors.
- **Traceroute without admin.** Echoes with rising TTLs through `IcmpSendEcho2`, folded into the same MTR statistics as the Mac, with the offline DB-IP map drawn over a Natural Earth coastline.
- **Blip Bench on Windows.** It uses the same workloads, inputs and frozen Blip 2.0 reference units, and the GPU leg runs a 1024³ matrix multiply as a Direct3D 11 compute shader. The hashing, compression and FFT come from Rust libraries rather than Apple frameworks, so scores are close to the Mac's but not bit-for-bit identical.
- **Public OpenSpeedTest test in a hidden WebView2,** driven and read the same way the Mac drives it in WKWebView. Self-hosted servers are measured natively and can run on a schedule, which pauses on metered connections.
- **Keep Awake** uses a Windows power request. Lid-closed mode sets the active plan's lid action to "Do nothing" for the session, saving the original first so a crash is undone at the next launch.
- **`blip-cli`,** the counterpart of the Mac's Shortcuts actions, with the same metric ids and settings keys.
- **CI on real Windows.** `windows.yml` lints, tests and builds on x64 and ARM64 runners. It includes live checks of every Windows source as a standard user, plus offscreen renders of every panel. Pushing a `windows-v*` tag publishes both builds as a GitHub prerelease.

### Security — Windows/Linux builds
- **No GTK in the dependency graph (Dependabot alert #1, glib `VariantStrIter` unsoundness).** The tray icon now uses the pure D-Bus StatusNotifierItem backend on Linux instead of libappindicator/GTK 3, and the Windows WebView no longer enables wry's WebKitGTK feature. The gtk-rs 3 bindings are frozen at glib 0.18, so dropping them was the only fix. Windows never compiled glib, so Windows builds were never affected.

## 2.0.13 — 2026-12-07 (Mac)

### Fixed — Mac
- **The menu-bar labels now follow their bars.** When usage ran high the bar turned orange or red but its MEM, CPU, HD or GPU label stayed green, blue or orange, so the two disagreed. The label (and, in the stacked layout, the number) now takes the bar's colour. **Colorize at high utilization** in Settings › Menu Bar turns the high-usage colour off for the bar and its label together; they then keep your category, monochrome or custom colour. Reported by a new user.

## 2.0.10 — 2026-10-23 (Mac)

Supersedes 2.0.9, which was still in review and never reached users: same contents, plus the fix below.

### Fixed — Mac
- **The menu-bar popover was paler than the detail panels on macOS 26 and later.** There the popover's frame draws Liquid Glass over its material, and the glass is what shows: lighter and far more see-through than the panels' surface. Hiding the glass leaves no background at all, and tinting it only shifts its colour, never its brightness. The panels' own material is now placed inside the glass as its content, which the glass clips to its outline, caret included, so popover and panels read as one surface again in both appearances.

## 2.0.9 — 2026-10-23 (Mac)

The Mac release. It carries every Mac fix listed under 2.0.8, which shipped on iOS only, plus the panel fixes below.

### Fixed — Mac
- **A lighter band across the top of the menu-bar popover.** The popover's own frame already paints the translucent material behind everything, arrow included, and the content stacked a second copy on top, so the content came out darker than the arrow and the sliver of frame above the first row. The content no longer paints its own material; the frame's single layer is held active instead, so arrow, frame and content are one surface, matching the detail panels.
- **The Bench panel's purple wash stopped short of the top edge.** It was painted inside the panel, below the strip that holds the pin, leaving a seam across the top. Panels now hand their wash to the host, which paints it behind the whole panel, pin strip included.

## 2.0.8 — 2026-10-14 (iOS submitted; Mac follows)

Optimized for iPhone Duo.

The iOS build ships first; the Mac fixes below go out with the next Mac release.

### Added — Optimized for iPhone Duo
- **Optimized for iPhone Duo.** Blip fits both the folded and the opened display, and the App Store listing now carries iPhone Duo screenshots in all nine listing languages (opened overview, folded Bench, opened Speed, folded Ping, opened Traceroute).

Fixes found while raising Blip's automated test coverage from 34% to 85%. Nothing here changes how Blip looks or what it measures, apart from the corrections below.

### Fixed — iPhone and iPad speed tests
- **A failed speed test left its latency probes running.** After a failure on a self-hosted or public test, the loaded-latency ping loop kept running in the background, and every later *Start* left another one behind. A failure now stops it.
- **A server that answered with an error counted as a result.** A 404 or 500 from the test server was recorded as a download and upload speed (one run on loopback showed 16,329 Mbps up). An error answer now fails the run with the server's error, and a run that moves no data reports "The test finished without a result."
- **Refused or failed uploads inflated the upload speed.** Only completed uploads count toward throughput now.
- **The disk speed test failed on fast storage.** If the 512 MB write finished in under 0.2 seconds (or the read in under 0.05 seconds), it threw "The file couldn't be saved." instead of showing a result.
- **The Speed tab showed an old server setting.** After typing a self-hosted server in Settings and going back, the source menu still said "My server (not set)" until something else redrew the screen. It updates immediately now.

### Fixed — Mac
- **Picked colours drifted by one step.** Choosing a custom colour such as `3A7BD5` came back as `397BD5` because the hex value was truncated instead of rounded.
- **The Speed Test row in the Disk and Network panels only opened from its icon, title and chevron.** Clicking the empty middle of the row did nothing; the whole row opens it now, like the Traceroute row below it.
- **Kill in the direct (non-App Store) build could signal the wrong processes.** It accepted process ID 0 or 1. `ps` lists the kernel as PID 0, and signalling 0 reaches Blip's own process group while -1 reaches every process you own. It now refuses those IDs, like the helper already did.

### Fixed — ping and traceroute (Mac and iOS)
- **A stray network reply could be reported as the target's answer.** The ping probe returned the first ICMP message that arrived on its socket, so a gateway reply (seen on a Mac with a VPN network extension) was read as the target answering. It now accepts only a reply to its own probe and skips the rest.
- **A traceroute target starting with "-" was read as an option.** A target like `-ien0` is no longer accepted (no hostname or IP address starts with "-"). This closes a way to pass options to `traceroute` through Settings, Shortcuts or the helper.

### Fixed — GeoIP database
- **A truncated or corrupt download could crash Blip.** The database reader indexed the file without bounds checks, and the gzip step could read past a malformed header or spin on a truncated stream. Reads are bounds-checked now, sizes are capped, and a bad file is rejected with an error instead of crashing.

### Behind the scenes
- Coverage floors are ratcheted (unit 80, App Store unit 80, mobile 86) so it can't silently drop.
- No new strings, so no localization changes.

## 2.0.7 — 2026-10-04 (direct download + Homebrew)

GitHub/Homebrew only, for the Blip Helper icon; the Mac App Store stays on 2.0.6.

### Fixed — Blip Helper had no icon
- Blip Helper shipped without an app icon (Finder, Homebrew installs, the Accessibility list and Login Items all showed the generic app). Its target asked the asset compiler for an icon named "Blip" while its catalog only had "AppIcon", so nothing was compiled. It now has its own Icon Composer icon, `BlipHelper.icon`: the yellow bolt and gauge as a glass layer over Blip's navy gradient, so it matches Blip's Liquid Glass icon.

## 2.0.6 — 2026-10-04 (Mac)

Mac-only. Replaces Mac 2.0.5 before it reached review, so Mac App Store users get Keep Awake, pinning and inline details (everything listed under 2.0.5) together with this fix. iOS stays on 2.0.5.

### Fixed — Keep Awake with an older Blip Helper (Mac App Store)
- With a Blip Helper from before 2.0.5 connected, the App Store build still showed *Stay awake with the lid closed* and *Jiggle the mouse when idle*, but the old helper doesn't know those requests, so they did nothing and *Allow…* never brought up the Accessibility prompt. Blip now checks the helper's version: below 2.0.5 it hides both switches and asks you to update Blip Helper, with a download link.

## 2.0.5 — 2026-10-04

Mac: added Keep Awake, which prevents sleep for a chosen duration or indefinitely, with options to keep the display on, stay awake with the lid closed, and jiggle the mouse.

Mac: the menu-bar popover can be pinned open as a detachable window, and detail panels can now open inline.

Mac: any detail panel can be pinned into its own floating window that keeps updating live.

Mac: translated the memory-pressure value and the "Usage over time" chart title.

iOS and widgets: translated strings that previously shipped in English. German now uses Speicher for Storage, Arbeitsspeicher for Memory, and Speedtest for the Speed tab.

## Unreleased

### Added — Keep Awake (Mac)
- **An Awake row in the menu** keeps the Mac from sleeping, for 30 minutes, 1, 2 or 4 hours, or until you turn it off. Its switch starts the last duration you picked; hover it for the Keep Awake panel with the duration chips, *Let Mac Sleep*, and the options below. A cup in the menu bar shows while it's on, and a timed session ends itself.
- **Keep the display on** (default) or let the screen dim and sleep while the Mac keeps running. This is a plain IOKit power assertion, so it works in every build, App Store included.
- **Stay awake with the lid closed.** Closing a MacBook's lid sleeps it no matter what an app asks, unless `pmset disablesleep` is set, and that needs root. Blip asks for an administrator password once per launch and starts a small root loop that follows a switch file and only ever runs `pmset -a disablesleep 1/0`. Normal sleep comes back when Keep Awake ends, when Blip quits or crashes (the loop watches Blip's process), and on battery at 10% or below. If a reboot ever leaves it on, Blip offers to restore it at next launch.
- **Jiggle the mouse when idle.** After a minute without input the pointer moves one pixel and straight back, so chat and meeting apps don't mark you away. It never moves while you're using the Mac. Needs Accessibility access; the panel links to the prompt.
- **App Store build:** lid-closed mode and the jiggler run in Blip Helper (outside the store) over the existing TOTP channel, and only appear once the helper is connected. The App Store binary never escalates privileges or posts events. The helper drops both if Blip stops checking in for a minute.
- **Shortcuts:** *Keep Mac Awake* (with a duration) and *Let Mac Sleep*, plus *Keep Display On While Awake* and *Jiggle Mouse While Awake* in Get/Set Setting. Lid-closed mode is deliberately not scriptable, because turning it on from a Shortcut would spring a password prompt.
- Translated into all 8 languages.

### Added — Pin the menu open, and inline details (Mac)
- **Pin** (the pin in the popover's footer) keeps Blip's menu up when you click elsewhere, reopens it at launch, and lets you drag it off the menu bar into its own floating window. Clicking the menu bar item still hides it; unpinning returns to the usual close-on-click-away.
- **Details inside the menu.** Settings → Menu Bar → Layout → *Details* chooses where a section's details appear: *Beside the menu, on hover* (the default, unchanged) or *Inside the menu, on click*, which expands the panel under its row like an accordion, one at a time, with the chevron turning down. Tall panels (Network, Disk) scroll inside the menu instead of pushing it off the screen. Pairs well with Pin.
- **Pin any detail panel.** Every panel (hover or inline) has a pin in its top corner that tears it off into its own floating window: drag it anywhere, keep several open at once, and they keep live-updating after the menu closes. They reopen where you left them at next launch; click the pin again to close one. Hovering a pinned section's row doesn't stack a second copy beside the menu.
- The popover now resizes with its content, so inline details and the suggestion banner grow and shrink it smoothly.
- Both are in Shortcuts' Get/Set Setting (*Detail Panels*: beside/inline, *Pin Menu Open*), translated into all 8 languages.

### Fixed — German iOS: Storage and Memory say what they are
- The German iPhone/iPad app called **Storage** "Festplatte" (hard disk), which an iPhone doesn't have. It is now **Speicher**, as in Apple's own "iPhone-Speicher"; **Memory** moved from "Speicher" to **Arbeitsspeicher** so the two Overview cards no longer compete for one word. The same split runs through the disk-speed heading ("Speichertempo"), the low-memory hint and its chart label, and the Bench and Get Device Snapshot descriptions. Activity Monitor's own "Physischer / Reservierter Speicher" stay. Widgets too. The Mac app keeps "Festplatte" — Macs have disks. Checked on iPhone SE and 17 Pro Max: "Arbeitsspeicher" stays on one line.
- The German **Speed** tab and screen were called "Tempo" (as in a piece of music), under a "Speedtest starten" button. Tab, screen title, widget and the Settings hint that names the tab now say **Speedtest**; it fits the tab bar on iPhone SE.

### Fixed — Mac: the last English labels (2.0.4, Mac)
- The Network detail panel's **Download / Upload** column labels and its **Interface / Router / IPv4 (LAN) / VPN Interface** rows took a plain `String`, so they rendered English in every language; they are now `LocalizedStringKey` with translations (IPv4/IPv6 marked no-translate).
- The Blip Helper **install / update prompts** and the "Status" label in the App Store build were never in the catalog; now translated into all 8 languages.
- The CPU (User/System/P-Cores/…/load), Memory (App Memory/Wired/Compressed/…), Battery (Source/Health/Condition/…) and Disk-health (Used/Spare/…) panels used the same plain-`String` label helpers, , the disk speed test's "Boot volume" / "Auto-run on interval", the memory-pressure value and the "Usage over time" chart title were never translated; all converted and translated (43 strings, incl. the S.M.A.R.T. hover help). MAC / VPN IP are no-translate.
- Popover row labels (Network, Thermal) sit in a 60-pt column and wrapped in long translations ("Temperatu-r" in German, "ネットワ…" in Japanese); they now stay on one line and shrink slightly instead.
- Mac App Store screenshots are now localized for all 9 listing locales (menu bar in the listing's language, analog clock).

### Fixed — iPhone, iPad and widgets speak your language in more places (2.0.3)
- **iOS strings that never reached the catalog.** A compiler stringsdata harvest of the BlipMobile target found plain-`String` UI that shipped English in every language: speed-test latency ("12 ms idle · 29 ms under load"), the Ping / Traceroute segment, the battery-state and VPN / Low Power values on the detail screens, disk-test MB/s labels, the ping "timeout" row and the public speed-test error messages. All now go through `String(localized:)` and are translated into the 8 languages.
- **Widgets had no string catalog at all**, so every widget rendered English. `BlipMobileWidgets/Resources/Localizable.xcstrings` now carries all 31 widget strings (29 translated, reusing the app's existing translations; `%lld`-only keys marked no-translate).
- The iOS App Intents (Run Benchmark, Run Speed Test, Get Device Snapshot) titles, descriptions and category names are now translated; Swift Charts series ids (`t`, `v`, `run`, `score`, …) are marked no-translate.

### Store screenshots — localized, clean, every platform
- The iPhone captures on disk showed another app's stuck "would like to send you notifications" alert in every frame (a shared simulator). `Tools/capture_screenshots.sh` now uses **dedicated "Blip Shots" simulators**, erases them at the start of each run, and refuses to capture unless Blip is the only third-party app installed. The iPad leg switches the simulator's own language per locale so the status-bar date is localized too, and a stale "traceroute" seed no longer turns the Ping scene into a second traceroute shot.
- The Mac rig (`Tools/screenshots.sh`) captures every scene per listing locale (`CAP_LOCALES=big8`) with the menu bar in that language and an analog clock. An interrupt now restores the desktop AND exits, and every frame is compared against a reference shot of the clean capture desktop — a frame showing anything else is deleted and the run aborts.

### Docs — features and FAQ pages
- **blip.wemiller.com gains `features/` and `faq/`** beside the short landing page, per the portfolio's multi-page model: the full Mac feature catalogue (refreshed — no more "New in v1.5.0" labels, and the speed test described as it works today), the iPhone and iPad features, the eight Shortcuts actions and the numbers; and every FAQ question, grouped, ending with EU availability. The landing nav links Overview · Features · FAQ, each story gets a Learn more link, and the landing FAQ ends with the EU question and a link to the rest. New dictionaries `docs/i18n/{features,faq}.<lang>.json` in all nine languages, reusing the pre-redesign translations.

### Docs — landing page redesign
- **blip.wemiller.com is now a short magazine page** instead of a feature wall: one promise, one App Store button (direct download and source as quiet links), the live menu-bar demo as the hero, three stories (Blip Bench, graded speed tests, traceroute map), one trust beat, a six-question FAQ and a closing button. The What's New grid, Shortcuts/metric-catalog demos, stats bar, 13-card feature grid and separate support section are gone; the support link lives in the trust beat.
- **Story images are localized iPad renders** (`docs/assets/screens/<lang>/`, from the `ipad-13` captures via the portfolio's `sync-app-screens.py`), swapped to the reader's language by the updated `docs/i18n/i18n.js` using `docs/assets/screens/manifest.json`. The old English-only `assets/ios-*.png` renders are removed.
- The demo popover footer no longer claims a stale "v1.6.1".

### Fixed
- Apple's **Files** and **Shortcuts** apps are now called by their local names in
  every translation (文件 / Dateien / Fichiers…, 快捷指令 / Kurzbefehle /
  Raccourcis…). The translation tool had treated both as untranslatable brand
  names, but Apple ships them translated, so strings like "从 Files 打开" didn't
  match what people see on their home screen.
- **macOS app icon background is navy again.** The Icon Composer fill had drifted to a
  near-black `#0D111F`, so the Mac icon rendered on a black plate while iOS kept the navy
  gradient. The fill is now the same `#101936 → #162244` gradient sampled from the iOS
  icon, so both platforms match.

### Added — GPU in the menu bar (Blip's first outside contribution 🎉)
- **Optional GPU utilization row in the menu bar** — contributed by [@impiri](https://github.com/impiri) in [#4](https://github.com/blaineam/Blip/pull/4). Settings → Visible Items → GPU (off by default), rendered in both stacked and horizontal layouts in the popover's purple, with a `showGPU` setting descriptor so Shortcuts can drive it. In the App Store build the row appears once the helper connects (GPU utilization is helper-only there); the direct download always shows it. Their parallel Swift 6.2 `DiskSpeedTester` fix had independently landed on main, so that commit merged superseded — the feature merged as authored.
- Visible-item toggles now list in menu-bar order (CPU, Memory, Disk, GPU, then the network dot).

### Fixed — the Mac app now fully speaks all 8 languages
- **79 user-visible strings had drifted out of the string catalog and rendered in English everywhere** — the entire Recommendations engine, thermal state names and descriptions, helper status ("Connected", "Update available", …), the bench panel and its Shortcuts intent, share-card labels, settings validators, and the Shortcuts setting titles ("Show GPU in Menu Bar", …) which were plain strings never routed through localization. All are now translated into German, Spanish, French, Italian, Japanese, Korean, Brazilian Portuguese, and Simplified Chinese, keyed off a stringsdata extraction diff so nothing else is missing.
- Thermal level names render via a `localizedName` (previously raw enum values reached the UI), and Swift Charts series identifiers (`dir`, `adir`, `t`) are excluded from translation so localization can never merge chart series.
- Still English on purpose: the Copy Stats / share report text (`MacShare`), and brand names (Blip Bench, Blip Speed).

### Notes
- **Menu-bar icon sharpness on mixed-DPI dual monitors** ([#3](https://github.com/blaineam/Blip/issues/3), thanks @jentor): root-caused to macOS rendering a status item once — at the active display's scale — and mirroring a scaled copy to the other display. Not something an app can override; documented in the README FAQ with the same-backing-scale workaround.
- Cleaned iCloud-sync duplicate detritus out of the tree (stray `* 2.xcodeproj` bundles, empty `* 2.entitlements`, duplicate screenshots, and a broken `origin/main 2` git ref that failed every fetch).

### Fixed — iOS shows English again for English users
- **The iOS app rendered entirely in German on English devices.** The 2.0 localization wave shipped 8 translated lprojs (de first alphabetically) but no `en.lproj` — String Catalogs with source-language-only English emit no en table — and the iOS Info.plist lacked `CFBundleDevelopmentRegion`, so iOS had no idea the unlocalized strings were English and fell back to the first localization on disk: German. Fixed by declaring `CFBundleDevelopmentRegion = en` in the iOS app and widget Info.plists (the Mac app already had it, which is why only iOS was affected). Verified on an en-US simulator; German/Spanish/… translations are untouched.
- **Local device builds un-broke.** The widget target's Debug config gained the missing signing identity/team, both iOS targets got a strip-xattrs build phase, and the repo's iCloud-synced location means device DerivedData must live outside the tree (codesign "detritus" otherwise).

### Added — iOS listing pipeline & store safety (wave 3)
- **Universal purchase wiring.** Blip for iOS ships as `com.blainemiller.Blip` — the SAME app record as the Mac App Store build (the iOS platform was added to the existing Blip Stats app). Widget extension is `com.blainemiller.Blip.widgets`; the apple-store CI iOS lane and dev-profile mint script follow.
- **App Store screenshot pipeline for iOS + iPadOS.** `Tools/capture_screenshots.sh` (+ `.local-screenshots.conf`) captures the required 6.9" iPhone (1320×2868) and 13" iPad (2064×2752) canvases from the iPhone 17 Pro Max / iPad Pro 13" (M5) simulators, alternating dark and light scenes so the set itself demonstrates dark-mode support; `docs/appstore-screenshots/Blip-{iphone,ipad}.monkr` hold the Deep Current-branded frame designs (iPhone 17 Pro Max deep-blue / iPad Pro 13" space-black) for the shared Monkr render + ASC upload pipeline.
- **Screenshot demo mode** (`blip.demoSeed`): curated PII-free data through the app's real types — trending bench history, dual-curve speed results with latency pair and grades, and network-tools scenes built on RFC 5737 documentation addresses (192.0.2.x et al., addresses that by definition belong to no one) with a canned SF→London hop map.
- **Simulators now identify as the simulated device** (`SIMULATOR_MODEL_IDENTIFIER`) — the Device card says "iPhone 17 Pro Max," not "Simulator (arm64)."
- **MillerKit 1.2.1**: the "Support Future Development" funding link now auto-hides in App Store and TestFlight builds (receipt-based `Distribution` detection) — Guideline 3.1.1 risk eliminated without losing the row in direct-download builds.

### Added — Blip for iOS field-feedback wave 2
- **Neural benchmark leg.** Blip Bench gains a fifth category: Vision feature-print inference throughput, routed to the Neural Engine on hardware that has one (Vision decides — there is no public force-ANE switch, so the leg honestly measures what the OS's ML stack delivers). New frozen reference unit `npu.featureprint`; composites now fold it in; Mac and iOS both run it.
- **Bench result, redesigned.** Gradient hero score with delta-vs-best, per-category bars scaled against this device's own best full run, the sustained-phase thermal timeline drawn from the run's own samples, device + date footer.
- **Traceroute hop map.** With the GeoIP database installed, hops render on a MapKit map — numbered markers joined by the route line, destination in green; private-range hops are honestly skipped (the list stays the complete record).
- **Speed test: download and upload as separate charted series** in complementary colors (teal down, orange up) — live, in the result card, and in the share image, which now embeds the chart.
- **Latency, idle and under load.** Every speed test measures ping before the transfer and *during* the download (bufferbloat — the number that separates a line that benchmarks well from one that video-calls well). Both appear in results, history, share cards, and the speed widget.
- **Connection grades.** Each result grades what the line can reliably do — Browsing, HD/4K streaming, Video calls (latency-capped), Cloud gaming (latency-capped), Big uploads — A/B/C/F chips computed from measured throughput + loaded latency, in the result card and share card.
- **Widgets, polished.** Branded gradient washes per widget (purple bench / orange storage / teal speed), gradient score, complementary down/up colors, the latency pair, and the neural stat on the medium bench widget.
- **`Scripts/mint-dev-profiles.mjs`** — mints iOS development provisioning profiles (app + widget) via the ASC API and installs them locally, because CLI `xcodebuild` on this Mac can't see accounts. App-group assignment still needs one Xcode Cloud build to register; after that, dev builds carry widgets too.
- **Bench cold launch shows your last result** instead of an empty pitch (history was already loaded; now `lastResult` seeds from it).

### Added — docs site 2.0
- **blip.wemiller.com tells the 2.0 story**: hero says free + Mac/iPhone/iPad, a new "Now on iPhone & iPad" section composes transparent Monkr device renders (iPhone overview, iPhone traceroute-with-map, iPad overview) into the layout, What's New retitled for v2.0.0, the free-FAQ covers every platform, and a new iPhone/iPad FAQ entry — all 19 new strings translated across the site's 9 languages.

### Fixed — macOS share + bench panel (field-tested)
- **The GPU row strobed in and out of the popover** — one missed helper poll (a fresh TCP fetch every 2 s can lose its 3 s window while a benchmark saturates the machine) flipped `isConnected` and yanked every helper-gated row. Disconnection is now debounced (three consecutive misses ≈ 6 s); one success reconnects instantly, and the last snapshot's values hold through the gap.
- **Bench panel polish**: the history chart no longer overflows under the score table (height is a parameter), the sustained flame pulses in place via `symbolEffect` (the repeat-forever scale animation was leaking into layout and sending it flying), and the composite hero scales down instead of wrapping its digits.
- **The share sheet died with the hover panel** — the click that picks a share option is a global mouse-down, which tripped the popover's close-all monitor (and the transient popover's own auto-close). Shares now run through NSSharingServicePicker with a hold protocol: the panels pin open while the picker (and any compose window) is in flight.
- **Shares now carry the actual image** — ShareLink handed services a temp-file URL; the picker shares real NSImage + caption items (the snapshot shares its Markdown file).
- **Mac bench running state matches iOS** — legs animate in with scores + checkmarks, active leg pulses, sustained shows live %-held with temperature/fan readouts.
- **History matches iOS** — score bar chart + a table of recent runs (score, quick/full, date) instead of a bare "N runs" counter.
- **The panel wash reaches the edges** — the purple gradient is now a deliberate full-bleed background applied outside the panel padding.

### Added — macOS parity (share + styling)
- **Share everywhere on the Mac, like iOS**: the Bench panel and the network Speed Test section share results as a rendered dark card image + accompanying text, and the popover footer gains a one-click all-stats Markdown snapshot (lazily produced — only written when actually shared). Same visual cards as iOS.
- **Mac speed test, second edition**: idle vs under-load latency (ICMP median, bufferbloat) measured on every run, live download/upload drawn as separate teal/orange curves (shared DualCurveChart), per-activity connection grades on the result, and the running state shows the big rounded live number — matching the iOS styling.
- **Mac Bench panel restyle**: gradient composite hero, per-category proportional bars scaled against this Mac's own best, share button.
- ICMPProbe, DualCurveChart, and ConnectionGrades promoted to `Shared/` — one implementation for both platforms; the Mac string catalog gains the corresponding translations.

### Fixed — wave 3
- **Mac Bench panel clipped its content** — it declared 300pt in a 260pt hover host; now 260 like every other panel.
- **"Support Future Development" leaked into the macOS TestFlight build** — MillerKit 1.2.2 makes the gate structural: iOS-family builds never show external funding links, macOS decides by its own code signature (Apple-signed hides; Developer ID/dev-signed is direct), receipt presence only as a fast path.
- **iOS App Store upload validation**: `LSRequiresIPhoneOS` added to the hand-written Info.plist (required for iOS store bundles) and `ITSAppUsesNonExemptEncryption=false` declared on app + widget, matching the Mac.

### Fixed — wave 2
- **Bench history chart rendered nothing.** Two stacked causes: date-x bars with `unit: .second` were sub-pixel wide, and the index-x rewrite used `.ratio` bar width, which needs a band scale — bars now index-x with fixed width.
- **Speed share text/cards carry idle + loaded latency and grades.**

### Added — Blip for iOS field-feedback wave
- **Per-card drill-in details.** Every Overview card (CPU, Memory, Storage, Network, Battery, Thermal, Device) opens a full detail screen; the flat "Details" list is gone. Reference-worthy values (IPs, model identifier, OS) carry tap-to-copy buttons with haptic + checkmark feedback.
- **Human device names.** "iPhone18,2" now reads "iPhone 17 Pro Max" — a codename→marketing-name table with an honest fallback (unknown ids show the codename; simulators say so).
- **Uptime derived from boot.** The Device card and detail screen show wall-clock uptime from `kern.boottime` (includes sleep) alongside awake time.
- **WAN IP, tap-to-reveal.** The Network detail screen fetches your public address from api.ipify.org **only when you tap reveal** — checking your public IP necessarily tells that service your IP, so Blip never does it unprompted. VPN presence is detected from utun/ipsec interfaces; cellular devices show the radio generation (5G/LTE).
- **Ping + Traceroute on iOS** — a new Network tab. ICMP datagram sockets (the sandbox-legal mechanism): live RTT sparkline, loss/avg/min–max stats, per-hop traceroute with timeout rows and a checkered flag at the destination. Targets configurable in Settings; hops get city/country annotations once the offline GeoIP database (DB-IP Lite, same one as the Mac) is downloaded in Settings.
- **Speed test, second edition.** The 25 Mbps ceiling is fixed — byte counting moved from a per-byte `AsyncBytes` loop into a `URLSession` delegate that sees whole buffers, the same way the Mac counts. The Speed tab gains a source menu (public OpenSpeedTest service via an invisible-WebKit port of the Mac's widget runner, or your own server), a capped 10-run history, and per-result share buttons. The server address lives in Settings now, with a "Configure" link from the tab.
- **Disk speed tests on iOS.** Storage detail hosts sequential write/read tests with caching disabled and the flush included — internal storage, or any folder you pick in Files (USB-C drives, SMB shares).
- **Animated bench running state.** The Bench tab narrates the run: each leg's score animates in with a checkmark the moment it lands, the active leg pulses with breathing dots, and the sustained phase shows live "% held" plus thermal state. No more blank screen with a progress bar.
- **Share cards.** Benchmark and speed results share as a rendered image + accompanying text (ImageRenderer, dark branded card) anywhere iOS shares go.
- **Snapshot export.** One toolbar button writes everything Blip knows — device, CPU, memory, storage, network, recent speed tests — to a timestamped Markdown file for the share sheet.
- **Shortcuts support on iOS**: Run Benchmark (quick/full), Run Speed Test, and Get Device Snapshot (returns the Markdown) — all registered as App Shortcuts.
- **Honest suggestions.** The Overview surfaces actionable advice only when a real signal fires: storage nearly full, thermal throttling, Low Power Mode while charged, Low Data Mode active, low app-available memory.
- **MillerKit settings.** The iOS Settings screen now uses the suite's shared Support/About/rating sections, plus Blip-specific knobs (speed server, ping/traceroute targets, GeoIP database).
- **App icon for iOS** — the Mac's sonar-and-bars artwork, flattened opaque at 1024 for the iOS squircle.
- **CI: `apple-store` grew a second lane** — Blip for iOS (com.blainemiller.BlipMobile) submits/TestFlights alongside the Mac app from the same tag.

### Fixed
- **Memory card sparkline bled past the card's bottom edge** — compact charts now clip to their frames (Swift Charts paints marks outside the plot with hidden axes).
- **Traceroute never saw its echo reply** — XNU delivers the full IP datagram on ICMP datagram sockets (unlike Linux), so the ICMP type must be read past the IP header. Field-caught: hops kept probing past the destination.
- **CoreTelephony XPC spam** — one cached `CTTelephonyNetworkInfo` instead of a fresh XPC connection every 2-second sample tick.
- **Bench history test polluted the real store** — the app-group round-trip test now snapshots and restores `benchHistory.v1`, so fake composite-1 entries no longer linger in the visible history after a test run.

### Added
- **Settings → "Support Future Development"** (MillerKit 1.2.0): a heart row in the *Enjoying Blip?* block that opens wemiller.com/support — GitHub Sponsors, Ko-fi, a one-time tip. Blip is free on every channel, so the ask lives where the rating ask already does.

### Docs / Site
- **The Mac App Store build is now free** — Blip Stats on the Mac App Store no longer carries a price; the direct download, Homebrew cask and App Store build are all free and identical. The landing page and README say so, and the old "Why does the App Store version cost…" FAQ is now "Is Blip really free?"
- **Support future development** — the landing page and README gained a support block with GitHub Sponsors and Ko-fi links (plus a link to every way to support at wemiller.com/support)

## v1.8.0 (build 57)

### Removed
- **"Open Support in Its Own Window" is gone from Settings**, and so is the support window itself. The button re-opened content already inline on the same screen. The window behind it was worse: Blip is `LSUIElement`, and in an accessory app a SwiftUI `Window` scene is *not* created on demand — it materialises at launch and stays in the window list for the app's lifetime, so every user got a second Settings-lookalike (900×450) they never asked for and couldn't permanently dismiss. Scene deleted. Support lives in Settings, which is Blip's one real window; the popover's support row opens it through `AppDelegate.openSettings()` — the same path as the gear button, so the window carries the live `helperClient` and `monitor`.

### Fixed
- **Version numbers are read from the app bundle.** Settings and the popover footer both did their own `Bundle.main.infoDictionary` lookup with a `?? "1.0.0"` fallback — a fallback indistinguishable from a real version if it ever fired. Both use `MillerKit.AppVersion` now, which resolves the enclosing `.app` rather than whatever bundle the calling code happens to live in. The helper-outdated comparison reads from the same source.

### Changed
- MillerKit 1.1.0.
- Blip Helper is versioned 1.8.0 (build 16), in lockstep with the app, so the "an update to Blip Helper is available" banner doesn't fire against the helper this release ships with.

## v1.7.1

- **Liquid-glass app icon** — the icon's bars-and-blip glyph is now a transparent Icon Composer layer over the manifest's navy fill, so macOS renders the same glass depth (shadow + translucency) as the rest of the suite. Previously the layer was a fully opaque square that occluded the fill and read as a flat tile.
- `Scripts/generate-icon.swift` now emits the transparent glyph layer alongside the legacy asset-catalog renders.

## v1.7.0

- **Fully localized in 8 languages** — German, Spanish, French, Italian, Japanese, Korean, Portuguese (Brazil), and Simplified Chinese.
- **Dedicated Support window** (via the shared MillerKit support kit); the rating prompt moved out of Settings to a considerate moment.
- **MillerKit resolves from GitHub** so CI builds no longer depend on machine layout.

## v1.6.1

- **App Store screenshot refresh** — replaces the 1.6.0 listing's screenshot #2, which shipped with a stray notification banner visible behind the CPU popover (approved listings are immutable, so the corrected, uniform 5-scene set rides this release). No functional changes from 1.6.0 build 53.

## v1.6.0

### Features
- **Shortcuts (App Intents)** — Blip's monitoring and tools are now scriptable from the Shortcuts app (and Spotlight) via eight actions: **Get System Metric** (a dynamic, searchable catalog of 37 metrics across CPU, memory, disk + S.M.A.R.T., GPU, network, battery, temperatures/fans, and system — returns a chainable number, with optional average/min/max over Blip's in-memory ~2-minute history for the seven charted metrics), **Run Drive Speed Test** (pick any mounted volume — wired to the same per-volume benchmark as the Disk panel, results land in its history), **Run Network Speed Test** (OpenSpeedTest public or your self-hosted server, mirroring the panel's provider choice), **Run Traceroute** (samples the continuous MTR session for 3–120 s and returns a hop/loss/latency summary; optionally leaves the session running), **Stop Traceroute**, **Open Traceroute Map** (optionally pre-targeting a host), and **Get/Set Blip Setting** over a curated catalog (menu-bar toggles, layout, ping/traceroute targets, speed-test server — hosts and URLs validated; `launchAtLogin` deliberately excluded since flipping the default wouldn't re-register the login item; a structural secrets gate keeps anything sensitive out of Shortcuts). Zero-setup App Shortcut phrases included ("Run a drive speed test in Blip", …)
- **Per-volume speed test** — each volume in the Disk panel has a gauge button that targets that drive and runs the benchmark in one click (sandbox-safe: the App Store build one-click-confirms access to external volumes)

### Fixes (build 53)
- **"Open Traceroute Map" auto-starts the trace** — opening the map with a host now starts the MTR session before the window appears, so it comes up live instead of sitting on "Enter a host and press Start." The window also keeps polling while visible, so a Shortcut-started trace shows up even if the map was already open (and the host field adopts the externally-traced target)
- **"Run Network Speed Test" waits for the measured result** — the action returned immediately with a stale "cancelled" error on any server while the test kept running in the background (`runOnce` raced the freshly spawned run task and read the previous run's phase). `start()` now marks the tester running synchronously and `runOnce` awaits the run task's actual lifetime, so the Shortcut returns the real measured down/up throughput. ("Run Drive Speed Test" was audited too — it already awaited its benchmark correctly)

### Build & Tests
- **Unit test suite from scratch** — new `BlipTests` target (79 hermetic tests, ~13 s, hosted by the direct app which skips all UI/monitor startup under XCTest): the full App Intents layer via mocked monitor/tester seams (metric catalog & mapping, entity queries, speed-test and traceroute parameter validation, settings get/set), plus the recommendations engine, history ring buffer, host validation, TOTP, helper IPC framing, and netstat parsing. Wired into the `Blip` scheme's test action and CI
- **Coverage ratchet** — `Scripts/coverage-check.sh` gates app-logic line coverage (measured 87.85% at introduction, MIN 84%; explicit, documented exclusions for SwiftUI bodies, the app shell, and the hardware/network monitor internals) and runs before every local-CI archive via `PREBUILD_CMD`
- **Zero warnings** — fixed the four pre-existing build warnings (two unused `fcntl` results in the disk benchmark, two `var`-never-mutated MMDB decoders); both app variants now compile warning-free. BlipHelper too: the deprecated `String(cString:)` process-path decode in `HelperDaemon` is now `String(decoding:as:)`, so the helper also builds warning-free
- Debug builds disable the hardened runtime so the test bundle can be injected into the test host; Release/notarized builds keep it enabled
- **CI binary-size gate raised 5 MB → 8 MB** — the App Intents metadata and the v1.5.0/v1.6.0 feature wave grew the direct binary to ~5.7 MB, tripping the old featherlight guard; the gate stays to catch runaway growth

## v1.5.0

### Features
- **Optimization recommendations** — a dismissable "Suggestion" banner at the top of the popover surfaces actionable advice to improve performance, health, and longevity: runaway-CPU apps, high memory pressure / heavy swap, thermal throttling, a nearly-full startup disk, S.M.A.R.T. warnings, low SSD life, and weak battery health. Highest-severity first; dismissed items stay hidden for 24h (or until the condition worsens)
- **Traceroute map (fully on-device geolocation)** — the Traceroute/MTR section has a "Map" disclosure that geolocates each hop and plots the path on a MapKit map, revealing hops one-by-one so you can watch the route travel across the world. Geolocation is done **entirely on-device** from an **optional, user-downloaded database** — DB-IP IP-to-City Lite, free for commercial use under CC BY 4.0 — so **no IP addresses are ever sent to a third-party geolocation service**. Manage it in **Settings → Network → Location Database**: download, remove, update on demand, or enable **automatic monthly updates**. It's ~130 MB and ships with a tiny built-in MMDB reader, keeping Blip's zero-dependency footprint. If the database isn't installed the map shows a prompt and plots nothing
- **Kill processes from the menu bar** — hover any row in the CPU/Memory top-process lists to reveal a kill control (two-click confirm; ⌥ for force/SIGKILL). In the sandboxed App Store build the request is routed through the helper over the TOTP-authenticated IPC channel; the direct build signals locally. The helper runs as you, so user-owned processes can be terminated and system/root processes fail gracefully with a clear message
- **Live Traceroute / MTR in the Network panel** — a new expandable section runs a continuous `traceroute` and accumulates MTR-style per-hop stats (sent/received, loss %, last/avg/best/worst latency), refreshing ~1×/sec with color-coded loss. Runs in the unsandboxed helper (with a local fallback in the direct build); the target host is validated and passed as an argument vector, never shell-interpolated. Set the **target host in Settings → Network** (hover panels can't take keyboard focus)
- **Network speed test (multi-gigabit)** — an expandable "Speed Test" section in the Network panel measures download/upload throughput using several concurrent `URLSession` transfers, counted at the chunk level via a session delegate so multi-gig links are measurable. Runs against an **OpenSpeedTest** server — open-source and explicitly sanctioned for direct use. **Self-host one for free** (no third parties, unlimited): `docker run --rm -p 3000:3000 openspeedtest/latest`, then set its address in **Settings → Network** (e.g. `http://192.168.1.50:3000`). Shows live Mbps/Gbps during the run, a result history sparkline, and an optional "auto-run every N minutes" interval mode
- **Disk speed test** — an expandable "Speed Test" section in the Disk panel benchmarks sequential write/read MB/s (plus random-read IOPS) using uncached POSIX I/O (`F_NOCACHE`) so results reflect the device, not the page cache. **Benchmark any volume** — "Change…" prompts for a folder on an external drive (persisted via a security-scoped bookmark) or stick with the boot volume. Includes a size picker, a result history sparkline, and an optional interval mode

### Fixes
- **External-drive disk usage is correct** — drives on exFAT / non-APFS filesystems no longer read as 100% full. The `volumeAvailableCapacityForImportantUsage` key returns 0 for those volumes; free space now falls back to the plain available capacity, then to `statfs`, so external drives report their real usage
- **Detail panels fit any display** — each hover panel is now capped to the visible height of the screen it appears on and scrolls when its content is taller, instead of growing past the top/bottom of the screen on smaller or scaled displays
- **Panel state survives collapse** — speed-test results/history and a running Traceroute/MTR session are preserved when a detail panel is dismissed and reopened (the test engines now live in the app, not the transient panel views); only PII like IP addresses is hidden while closed
- **Speed test uses OpenSpeedTest only** — Blip no longer reverse-engineers public web speed tests (the earlier Cloudflare/OVH/Hetzner options are removed). Pick the server right in the Speed Test panel: **OpenSpeedTest (public)** or **Self-hosted**. OpenSpeedTest is open-source and sanctioned for direct use, so there's no unsanctioned third-party endpoint; OpenSpeedTest is credited in-panel with a one-click "how to self-host" link
  - **Public** drives OpenSpeedTest's official hosted test **headlessly** (a hidden, off-screen WebView running their widget), auto-starts it, and reads the completed download/upload result **straight into Blip's native chart/history** — so the public test looks and graphs exactly like a self-hosted run, no separate window. (Best-effort: it reads the page's result fields, so it could need updating if OpenSpeedTest changes their markup.) Manual runs only — interval auto-run isn't allowed against the public service
  - **Self-hosted** runs the native multi-gig engine against your own server (Docker one-liner), with full interval auto-run; bytes are counted at the chunk level for accurate multi-gig results
- **Speed-test history charts** (network and disk) now appear from the very first result, with point marks so each individual run is visible — not just after two or more runs
- **External-drive S.M.A.R.T.** — drive health now also reads external SATA/USB SSDs via the ATA/SAT SMART user client (overall pass/fail is reliable; life%/temperature/power-on hours are shown when the USB bridge reports them). Works in-process in the direct build and via the helper in the App Store build. External drives whose USB/Thunderbolt bridge can't pass through wear details (notably NVMe-in-USB enclosures — macOS provides no NVMe-over-USB SMART passthrough at all) now show just the Verified/Failing verdict, with no empty placeholder card
- **Network speed-test chart** shows both upload and download series (like the disk read/write chart)
- **Interval-run guards** — automated interval speed tests are skipped on metered/expensive/constrained networks, and disk benchmarks are skipped for drives reporting under 30% health. Manual runs are never blocked
- **Traceroute & speed-test targets** moved to Settings → Network (and the disk test's location picker cleaned up)
- **Helper update prompt** — the helper now reports its version in each snapshot, and Settings → Blip Helper shows an amber "Update available" status with an update link when the connected helper is older than the app (or predates version reporting). Prevents silent version skew where an old helper can't service newer commands
- **Drive S.M.A.R.T. health now shows in the direct build** — NVMe health (SSD life remaining, temperature, TBW, power-on hours, …) is read in-process for the unsandboxed build instead of only via the helper, so the direct download shows it without a helper installed
- **Network totals match Activity Monitor** — cumulative up/down now report the kernel's true since-boot 64-bit counters (via `netstat -ib`, cached) instead of session-only accumulation, fixing figures that read orders of magnitude low. The sandboxed build gets them from the helper

### Notes
- All features ship in **both** the free direct-download build and the App Store build — Blip stays fully open-source and free; the App Store copy is a way to support development.

## v1.4.8

### Features
- **S.M.A.R.T. drive health monitoring** — the Disk detail panel now shows physical-drive health read from the NVMe SMART/Health log: **SSD life remaining %** (with a colored bar), percentage used, available spare, drive temperature, lifetime data written/read, power-on hours, power cycles, and unsafe shutdowns, plus a warning badge if the drive reports a S.M.A.R.T. critical condition. Read unprivileged via the `IONVMeSMARTUserClient` plug-in (`HelperDaemon.readDriveHealth`), so it works for the internal Apple SSD and external NVMe enclosures without root. Refreshed once a minute. Plumbed through `HelperSnapshot.drives` → `DiskStats.drives` → `DiskDetailPanel`

### Fixes
- **Network totals now accurate** — cumulative upload/download totals were reading the kernel's 32-bit `if_data` byte counters (`ifi_ibytes`/`ifi_obytes`), which wrap every 4 GiB, so totals collapsed to a tiny fraction of real usage once an interface had moved more than 4 GiB since boot. `NetworkMonitor` now accumulates wrap-aware per-interface deltas into 64-bit running totals, giving correct totals for all traffic seen while Blip is running. Loopback is no longer counted toward network totals. (The routing-socket `if_data64` struct was evaluated but its layout shifts between macOS releases and doesn't carry the 64-bit byte counts reliably, so delta-accumulation is used as the version-independent approach.)

## v1.4.7

### Icon
- **App icon background fills the full square** — removed pre-baked rounded corners and transparency from all icon generation scripts (`generate-icon.swift`, `generate-assets.swift`, `generate-web-assets.swift`); the design now extends edge-to-edge and macOS applies its own squircle mask, eliminating visible transparent corners in Finder, Dock, and Spotlight

## v1.4.6

### Build
- **BlipHelper icon now sourced from the asset catalog** — added `BlipHelper/Resources/Assets.xcassets/AppIcon.appiconset` with all required mac sizes, wired into the `BlipHelper` target via `ASSETCATALOG_COMPILER_APPICON_NAME` + `CFBundleIconName`, and removed the post-build `.icns` injection (`Inject BlipHelper App Icon` / `Re-sign BlipHelper After Icon Injection`) from the release workflow; the helper bundle's icon now comes exclusively from `actool` output, matching the main app

## v1.4.5

### Build
- **App icon now sourced from the asset catalog** — removed the post-build `.icns` injection from `Scripts/build-dmg.sh` and the `Inject App Icon` / `Re-sign After Icon Injection` steps from the release workflow; the icon now comes exclusively from `Assets.xcassets/AppIcon.appiconset` as compiled by `actool`, eliminating a duplicate icon source that could drift from the bundled catalog

## v1.4.4

### Icon
- **Refreshed app icon to match Apple's macOS guidelines** — the squircle now fills the canvas edge-to-edge and the artwork (CPU/MEM/HD bars + radar blip dot) is scaled up to occupy the icon properly instead of floating in a sea of padding; affects the in-app icon, the DMG installer, the helper app icon, and all web/portfolio icons

## v1.4.3

### Fixes
- **Settings preview network dot respects color mode** — the green connectivity dot in the settings preview now follows the selected color mode (monochrome/custom/category) instead of always rendering green, matching the actual menu bar behavior introduced in v1.4.2
- **Battery health capped at 100%** — new batteries can report slightly above design capacity due to manufacturing variance; health percentage is now clamped to 100% instead of showing impossible values like 103%

## v1.4.2

### UI
- **Main popover background matches detail panel** — the menu bar dropdown now uses the same `.popover` visual-effect material as the hover detail panels, so it no longer looks washed-out next to them
- **Detail panel corners now match the main popover** — bumped detail panel corner radius to 20pt and applied it at the AppKit layer (via `NSVisualEffectView.maskImage` + hosting view `cornerRadius`) so the blur actually rounds with the content; previously SwiftUI's `clipShape` was being ignored by the visual-effect blur and corners stayed square
- **Network status dot is monochrome-aware and vanishes when offline** — the menu bar connectivity dot now follows the same `resolvedColor` logic as the bars (so it goes monochrome in `MENU_BAR` accent mode), and instead of turning red when disconnected it disappears entirely so absence-of-dot signals offline state

## v1.4.1

### Settings
- **Helper section is MAS-only** — the "Blip Helper" settings section (status indicator and download link) now compiles only into the Mac App Store build via `#if APPSTORE`, so the direct-distribution build no longer shows it (the direct build already bundles helper features natively)

### Docs / Site
- **Top "Download" button links to the Mac App Store** — primary hero CTA now points to Blip Stats on the MAS instead of GitHub Releases
- **Direct DMG links** — the bottom DMG buttons now download the latest `Blip.dmg` and `BlipHelper.dmg` directly from GitHub Releases, no release-page navigation required
- **"Free" wording removed from the CTA** — pricing nuance is covered in the FAQ rather than the download button

## v1.4.0

### Mac App Store
- **App Store release** — Blip is now available on the Mac App Store as "Blip Stats" ($2.99)
- **Sandboxed gracefully** — features that require hardware-level access (disk I/O, GPU utilization, fan speeds, temperatures, top processes) are hidden cleanly when the optional Blip Helper isn't installed, instead of showing zeroed-out data
- **Model name resolution** — built-in lookup table translates hardware identifiers (e.g. Mac16,8) to marketing names (MacBook Pro 14" M4 Pro) without needing system_profiler
- **Memory footprint** — App Store build now reports Blip's own memory usage using public Mach API (task_info) instead of showing 0 MB
- **Export compliance** — ITSAppUsesNonExemptEncryption set to skip the encryption dialog on every upload

### BlipHelper
- **Converted to proper .app** — BlipHelper is now a macOS app you drag to Applications and launch, instead of a CLI tool requiring manual LaunchAgent setup
- **Auto login item** — registers itself as a login item via SMAppService on first launch
- **Runs invisibly** — no menu bar icon; runs as a background daemon
- **Distinct icon** — BlipHelper has its own app icon (gold lightning bolt) to differentiate from the main Blip app

### Privacy
- **MAC address** — now hidden behind a "Tap to reveal" button, matching the WAN IP pattern
- **VPN IP** — also hidden behind "Tap to reveal" for privacy

### Settings
- **Website link** — settings now links to blip.wemiller.com
- **Helper download link** — App Store build includes a direct link to download Blip Helper from GitHub Releases

### CI/CD
- **DMG pre-releases** — PR pre-release builds now package as DMGs instead of zips, consistent with the release pipeline
- **Reliable DMG packaging** — fixed detach failures on volumes with spaces in the name by using device-path-based unmounting
- **Signed & notarized PR builds** — PR pre-release DMGs are now code-signed with Developer ID and notarized, so testers can install without Gatekeeper bypass

## v1.3.0

### Memory Optimization
- **Icon cache overhaul** — process icons now cached as PNG `Data` directly, eliminating redundant tiff-to-bitmap-to-PNG re-encoding on every cache hit (was running 10+ conversions per poll cycle)
- **Smaller icons** — process icons rendered at 16x16 instead of 32x32, reducing per-icon memory by 4x
- **Tighter cache limits** — icon cache reduced from 20 items / 5 MB to 10 items / 2 MB
- **Subprocess elimination** — `netstat` gateway lookup now cached and refreshed every ~30 seconds instead of spawning a new process every 2 seconds
- **GPU metadata caching** — GPU name and core count fetched once at init instead of re-querying sysctl and IOKit every poll cycle
- **Stable SwiftUI identity** — `VolumeInfo` uses `mountPoint` as its stable `Identifiable` id instead of allocating a new `UUID` every poll, reducing allocation churn and improving SwiftUI diffing
- **Process buffer reduction** — process name path buffer reduced from 4x `MAXPATHLEN` to 1x, saving ~3 KB per process per poll

### Result
- **Physical footprint** — reduced from ~250 MB to ~42 MB steady-state (measured via macOS `footprint` tool)
- **Per-poll allocations** — significantly reduced through caching, buffer reuse, and subprocess elimination

---

## v1.2.0

### Accuracy Improvements
- **Process memory** — now uses `phys_footprint` (via `proc_pid_rusage`) matching Activity Monitor exactly, instead of RSS from `ps`
- **Process CPU** — delta-based CPU calculation using `proc_pidinfo(PROC_PIDTASKINFO)` with proper Mach timebase conversion for accurate instantaneous usage instead of lifetime averages from `ps`
- **System processes** — system/root-owned processes (WindowServer, etc.) now appear in top process lists via `ps` fallback
- **Memory pressure** — uses kernel pressure level (`kern.memorystatus_vm_pressure_level`) with Normal/Warning/Critical indicators
- **Memory breakdown** — matches Activity Monitor exactly: App Memory = internal - purgeable, Used = App + Wired + Compressed
- **Battery health** — uses `NominalChargeCapacity` matching the Settings app; added battery condition (Normal/Service)

### New Data
- **Swap usage** — swap used/total shown in memory detail panel with progress bar
- **CPU idle %** — idle percentage displayed alongside user and system in CPU detail panel
- **Disk totals** — total data read and written since boot shown in disk detail panel
- **Network totals** — total bytes downloaded and uploaded since boot shown in network detail panel
- **Multi-interface** — all active network interfaces (Wi-Fi, Ethernet, etc.) listed with IPs and MACs when multiple are connected

### Charts
- **Y-axis labels** — bandwidth and disk I/O charts now show auto-scaled speed units (B/s, KB/s, MB/s, GB/s) on the Y-axis

### Settings
- **Colorize utilization toggle** — option to disable orange/red bar color changes at high CPU/memory/disk utilization
- **Default layout** — changed default menu bar layout from stacked to horizontal

### Live Refresh
- **Detail panel updates** — sub panels now live-refresh data as it changes instead of only updating on hover

### Polish
- **OG poster** — improved background with diagonal gradient and cyan radial glow

---

## v1.1.0

### Network Enhancements
- **Ping latency** — WAN ping and router ping displayed in network detail panel with color-coded thresholds
- **Configurable ping target** — set your preferred WAN ping address in Settings (default: 1.1.1.1)
- **Router IP** — default gateway IP shown in network detail, click to copy
- **MAC address** — NIC MAC address shown for active interfaces
- **WAN IP reveal** — tap-to-reveal button fetches your public IP on demand

### Thermal & Fans
- **CPU/GPU temperatures** — read via SMC and displayed in the thermal detail panel
- **Improved SMC compatibility** — support for AppleSMCKeysEndpoint on M4 and newer Apple Silicon

### UI Polish
- **Row alignment** — Network and Thermal overview rows now align with all other measurement rows
- **Chart rendering** — switched to monotone interpolation and explicit series differentiation for multi-line charts (disk I/O, network bandwidth)
- **Per-core grid** — CPU core bars use adaptive grid layout for machines with many cores
- **Process names** — full app names via NSRunningApplication and proc_name() instead of truncated ps output
- **Battery health** — fixed incorrect 2% reading by using AppleRawMaxCapacity
- **Detail panel corners** — removed shadow artifacts at rounded corners
- **Mac model name** — shows marketing name (e.g. "MacBook Pro (Apple M4 Pro)") via system_profiler

### Assets
- **App icon** — custom icon with colored bars and glowing blip dot
- **Web assets** — favicon, Apple touch icon, OG poster for GitHub Pages site

### Settings
- **Wider settings window** — prevents text wrapping in menu bar layout options
- **Ping target field** — configurable WAN ping destination address

---

## v1.0.0

Initial release of Blip — a featherlight macOS menu bar system monitor.

### Monitoring
- **CPU** — total usage, per-core bars, user/system breakdown, load averages (1m/5m/15m), P-core and E-core counts, top 5 processes by CPU with app icons
- **Memory** — usage percentage, total memory, active/wired/compressed/app breakdown, memory pressure indicator, top 5 processes by memory with app icons
- **Disk** — all mounted volumes with used/free space, real-time read/write speeds via IOKit, I/O history chart
- **GPU** — Apple Silicon GPU utilization via IOAccelerator, renderer name, GPU core count, historical usage chart
- **Network** — live connectivity dot in menu bar, upload/download speeds in overview and detail, IPv4/IPv6 addresses, LAN IP, VPN detection (Tailscale, WireGuard, utun), bandwidth history chart with separate up/down lines, click-to-copy addresses
- **Battery** — charge level, health %, cycle count, temperature, time remaining, charging status, power source
- **Fans** — RPM per fan with min/max range bars via SMC (shows "fanless Mac" on MacBook Air)
- **System info** — Mac model, macOS version, uptime, thermal state, Blip's own memory footprint

### UI
- **Menu bar layouts** — stacked (compact vertical bars) and horizontal (wide side-by-side) modes
- **Hover detail panels** — hover any overview row to reveal a detailed sub-panel with charts, breakdowns, and process lists
- **Pill-shaped bars** — rounded progress bars throughout the UI
- **Separate label controls** — independent toggles for measurement labels (CPU/MEM/HD) and value labels (percentages)
- **Customizable colors** — category colors (blue/green/orange), monochrome (matches menu bar), or custom color via picker
- **Historical charts** — CPU, memory, GPU sparklines; disk I/O and network bandwidth charts with proper series differentiation
- **Launch at login** — one toggle in settings via ServiceManagement

### Technical
- **Featherlight** — ~2 MB app bundle, zero external dependencies, 2-second polling with ring buffers
- **Efficient** — process icons only fetched for top 5 visible, NSHostingView reused for detail panels
- **Swift 6** — strict concurrency throughout, async/await, Sendable types
- **Apple Silicon only** — ARM64 targeting macOS 14.0+

### Distribution
- **CI/CD** — GitHub Actions pipeline with build, QA checks (binary size, architecture, security scan), notarization, and automated releases
- **DMG packaging** — signed and notarized disk images
- **Homebrew** — available via `brew install --cask blaineam/tap/blip`
- **GitHub Pages** — glassmorphic landing page with animated demo, feature grid, and FAQ
