# Blip Pro: the optional paid unlock

Blip is free and MIT-licensed. The free app is the basic monitor. **Blip Pro** is one optional, one-time purchase that unlocks everything else. It exists to fund new features and the fixes each new device and OS release needs. It is never required to look at your system.

There is **no grandfathering**: people who had Blip before Pro got it for nothing and are owed nothing. If someone is using a feature that is now Pro, Blip tells them once, plainly, and offers two buttons: unlock Pro, or turn those features off.

## Honest by design

Blip is open source. Anyone can build it with the checks removed, and we do not try to stop that: no obfuscation, no server round-trips, no anti-tamper. The checks are the supported way to pay for the official build. What the purchase buys is the official, signed, updated build and the maintainer's time.

## The split (owner decision, 2026-12-10)

**Free: the basics.**

- Menu bar / tray / popover and the detail panels for CPU, memory, GPU, network (throughput, interfaces, addresses, WAN and router ping), internal disk usage and I/O, battery, thermals and fans, system info, and the top-processes list
- Layouts, detail-panel styles, light/dark, **category colours** only
- The internet speed test, **up to 2 runs per day** (internet and disk each); more runs need Pro
- Blip Bench
- Widgets (iPhone/iPad), launch at login, suggestions

**Blip Pro: everything else.**

| Feature id | What it unlocks |
|---|---|
| `speedTests` | More than 2 speed-test runs a day (the internet and disk speed tests are each metered) |
| `scheduledTests` | Auto-run speed and disk tests on an interval |
| `cableSpeedTest` | The Cable Speed Test (iperf3 line test) and its share card |
| `traceroute` | Live traceroute/MTR, the geolocated hop map and its location database |
| `keepAwake` | Keep Awake in full (timer, display, lid closed, mouse jiggle) |
| `driveHealth` | Drive health (SMART / NVMe health log) |
| `externalDisks` | External volumes: listing, I/O and tests (free is the internal disk only) |
| `customColors` | Monochrome and custom menu-bar colours (free is category colours) |
| `historyExport` | Saved full history and export (CSV/JSON/snapshot file) |
| `automation` | Every Shortcuts / App Intents action and every `blip-cli` command |
| `processControl` | Ending a process from the list |

Defaults the owner may flip (a one-line change each in the feature table): Blip Bench is free; the top-processes list is free but ending a process is Pro; "helper-only metrics" are not gated (undecided, see below).

Every feature is checked through one function (`Entitlement.allows(feature)`), and the free daily allowance through one (`SpeedAllowance`).

## Builds

| Build | Pro? |
|---|---|
| Mac App Store, iPhone/iPad | StoreKit 2 purchase `com.blainemiller.Blip.pro` (universal purchase: one buy covers Mac and iOS) |
| **Mac direct download and the Homebrew cask** | **Free features only.** No license key, no purchase. Locked controls say Pro lives in the App Store version and link to it |
| Android, Google Play | **Free features only.** No purchase, no key field, no payment link inside the Play build (Play's payments policy would require Play Billing; Blip uses none, in any app) |
| Android, direct build (GitHub / F-Droid-style repo) | License key (sold on the web by the shared licensing service, outside this app) |
| Windows, Microsoft Store | Store add-on `blip_pro` |
| Windows and Linux direct downloads | License key |

## Price and ids (proposed)

One-time price (set in the store and on the licensing service's checkout page, never in this repository). App Store `com.blainemiller.Blip.pro` (non-consumable), Microsoft Store durable `blip_pro`. No subscription. The Miller Suite (subscription-only) plugs in as another provider.

## Entitlement interface

```
Feature      = the table above
Source       = none | store | license | suite          (why you have it)
Provider     = answers "does this device hold Blip Pro, and from which source?"
Entitlement  = the union of providers; allows(feature) is true when any provider grants Pro
```

Adding the Miller Suite is one more `Provider`, no gate changes. There is no grandfather provider.

### License keys (open-source desktop and sideload, never the Mac direct build)

`BLP1.<base64url JSON claims>.<base64url Ed25519 signature>`, verified offline against embedded public keys; format and issuer key as Enter Space Light's `ESL1`. Claims `v,id,p("blip"),f(pro|all),iat,exp?,h?`. Wrong product, tampered, expired and `ESL1` tokens are refused.

## Using a feature that is now Pro

On launch (after the entitlement check) and whenever it is switched on: if the person does not hold Pro but has a Pro feature configured or running (scheduled tests, a monochrome/custom colour, external disks, Keep Awake settings and the like), Blip shows **one** sheet: "These features are part of Blip Pro", listing them, with two buttons: **Unlock Blip Pro** and **Turn Off Pro Features**. The second button switches every listed feature off in one click and the sheet does not return. Locked controls everywhere else show a small Pro badge and open the Pro screen.

## The paywall

Every paywall surface shows the optional-support note, translated into all nine app languages:

> Blip Pro is completely optional. Blip is one of more than 24 apps maintained by one person in his spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the free app stays free either way.

Store descriptions label each paid feature as an in-app purchase beside the mention (guideline 2.3.2) and never mention other platforms in App Store notes.

## Open decisions

- **Helper:** the sandboxed App Store build needs the companion helper for fans, temperatures, per-process figures and battery health. The owner wondered whether the helper should work only with Pro. Not gated yet; one gate on the helper connection if wanted.
- **Windows/Linux/sideload keys:** kept (they have no store), unlike the Mac direct build. Say if Windows/Linux direct should be free-only too.

## Tests

Pure decisions (feature table, daily allowance, migration detection, licence verification, provider union) are unit-tested on every platform. Soren suites `pro-unit`, `pro-ui-macos`, `pro-ui-ios` run only in the Hank guest.
