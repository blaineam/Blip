# Blip Pro: the optional paid unlock

Blip is free and open source, under the GNU AGPL. The free app is the basic monitor. **Blip Pro** is one optional, one-time purchase that unlocks everything else. It exists to fund new features and the fixes each new device and OS release needs. It is never required to look at your system.

**Earlier buyers have Pro for life.** Anyone who paid for Blip on the Mac App Store while it was a paid app (first purchase before 2026-08-22) holds Blip Pro at no extra cost. People who got it free do not. If someone is using a feature that is now Pro, Blip tells them once, plainly, and offers two buttons: unlock Pro, or turn those features off.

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
| **Mac direct download and the Homebrew cask** | **Free features, no purchase.** Pro is sold only in the App Store version (locked controls link to it). A Miller Suite or Ultimate subscriber can paste a license key from the licensing service to unlock Pro here (`ProKit/ProLicence.swift`: offline Ed25519 check against pinned keys, background refresh, revocation list) |
| Android, Google Play | **Free features only, and no mention that a paid version exists**, in the app or on its Play listing. See [The Google Play edition](#the-google-play-edition) |
| Android, direct build (GitHub / F-Droid-style repo) | License key (sold on the web by the shared licensing service, outside this app) |
| Windows, Microsoft Store | License key (the Store sells no add-on) |
| Windows and Linux direct downloads | License key |

### The Google Play edition

`-PblipStore=play` builds it. Owner decision, December 2026: the Play version stays free and says nothing of a paid version, in the app or on Play. Paid features come only with the direct build, and no paid feature is given away on any platform to make up for it. (Play's payments policy would require Play Billing for a purchase; Blip uses none, in any app.)

- **What it doesn't have is not on screen**, rather than shown locked: no Line tab, no Traceroute mode or hop locations, no SD card or USB target for the disk test, no Share snapshot button, no launcher shortcuts, no Blip Pro section, badge or sheet, and no donation links. The one exception is a *Remove* row in Settings for someone whose earlier version downloaded the hop-location database.
- **The limits are the same.** The internet and the disk speed test each run 2 times a day. After the second, one plain line takes the Run button's place: "You can run this test again tomorrow." It names no number, no limit and no paid version.
- **How:** `Pro.showsLocked` is false, so `offersPro(feature)` hides what `allowsPro(feature)` doesn't allow. The Pro sheet and every locked or donation surface are in `src/direct`, with stand-ins that draw nothing in `src/play`, so none of their wording is compiled in. The string catalog (`src/play/assets/strings.json`) and the native core's table (`--features free-only`) leave out every row that speaks of a paid version, chosen by `android/tools/paid_strings.py`.
- **Checked in CI:** the Play edition's own unit tests (`src/testPlay`), and `android/tools/check-play-purity.sh`, which fails the build if the bundle contains the paid version's name, a licence key, the licensing service or a donation link. The store text in `android/play/listings` is checked by `android/tools/play.test.mjs`.

## Price and ids (proposed)

One-time price (set in the store and on the licensing service's checkout page, never in this repository). App Store `com.blainemiller.Blip.pro` (non-consumable); everywhere else a licence key from the licensing service (there is no Microsoft Store add-on). No subscription for Blip Pro itself. Miller Suite and Ultimate subscribers (a subscription sold separately) get Blip Pro free, as another way to hold the same Pro.

## Entitlement interface

```
Feature      = the table above
Source       = none | store | earlierBuyer | license | suite          (why you have it)
Provider     = answers "does this device hold Blip Pro, and from which source?"
Entitlement  = the union of providers; allows(feature) is true when any provider grants Pro
```

The Miller Suite is one more `Provider`, no gate changes.

### Earlier buyers

`EarlierBuyerProvider` (`ProKit/BlipPro.swift`, App Store builds) reads `AppTransaction.originalPurchaseDate` and grants Pro when it is before `EarlierBuyer.freeSince`. It goes by date, not `originalAppVersion`, because 1.8.0 was on sale both before and after the app became free. Only a verified **production** transaction counts: TestFlight, App Review and Xcode builds never qualify, so they show the normal Pro screen. A verified answer is remembered for launches where the App Store does not answer.

### Miller Suite and Ultimate (free Pro)

An active Suite or Ultimate subscription unlocks Blip Pro, and the own purchase unlocks it too; the two are only ever unioned, so one lapsing, being refunded or never existing never touches the other.

- **App Store Mac and iPhone/iPad:** `SuiteProvider` (`ProKit/ProSuite.swift`) asks the shared `MillerSuite` package (vendored library-only copy in `Vendor/MillerSuite`, refresh with `Scripts/sync-millersuite.sh`) whether the verified, Apple-signed entitlement covers `com.blainemiller.Blip`. A Suite bought inside Blip always counts; one bought in another of the owner's apps needs the shared keychain access group and CloudKit container in this build's entitlements, and is skipped quietly while they are absent.
- **Plans screen (App Store Mac and iPhone/iPad):** `Paywall/BlipPlansView.swift` is the shared `SuiteShowcaseView` over `BlipPaywallStore` (Blip Pro from `ProStore`, the Suite and Ultimate products from `SuitePlansStore`). Its words live in `Paywall/PaywallContent.swift` and must match the gates per platform. `Scripts/sync-paywall-art.sh` (run by xcodegen) copies the private bundle pictures and app registry into the git-ignored `Paywall/Private/`; `--require` (used for store archives) fails without them. Xcode Cloud needs `PAYWALL_HANDOFF_GIT` and `MILLER_SUITE_REGISTRY_B64`.
- **Windows, Linux, direct Android:** nothing in the client. The licensing service mints the app's own `BLP1` licence (feature `pro`) for an account with an active Suite or Ultimate subscription (catalog `includes`), so the same licence key flow applies and a lapsed Suite revokes only the licence it minted.
- **Mac direct download and Homebrew:** `LicenceProvider` (`ProKit/ProLicence.swift`) checks a pasted `BLP1` key from the same service, offline, and keeps it fresh in the background. There is no purchase and no checkout in these builds; the key is only for Suite and Ultimate subscribers. An own purchase is never possible here, so the union is key OR nothing.
- **Google Play:** free features only: no purchase path, no key field, no Suite unlock, no Play Billing, and no mention of any of them.

### Licences (Windows and Linux direct, sideloaded Android, and the Mac direct build for Suite and Ultimate; never Google Play or the App Store builds)

Bought once on the shared licensing service's checkout page (Stripe; the price is shown there, never in the app or this repository): the app starts the checkout (`POST /v1/checkout`, product `blip`, plan `pro`), opens it in the browser, and after payment claims the session (`POST /v1/claim`). The service issues `BLP1.<base64url JSON claims>.<base64url Ed25519 signature>`. Claims `v,id,p,f[],a,iat,exp,h`: `p` is the client app (`blip-desktop` for Windows and Linux, `blip-android` for the APK, each accepting only its own), `f` contains `pro` or `all`, `a` is the account (never a device). Verified offline against the public keys **pinned in `endpoints.json`** (a copy of the Licensing repo's `clients/endpoints.json`: `active` is `live` (the service went live 2026-12-13); `LICENSING_ENV=test|live` overrides in debug and test builds only, never in a release build; each environment has its own signing key). The first design's single issuer key (`SigdiZ4t…`) was never released and is gone; keys it signed are refused.

Licences are short (the service mints 14 days). The app refreshes one within 7 days of expiry (`POST /v1/licence/refresh`, the licence as bearer) and fetches the **signed revocation list** (`BLPR1.…`, newest `iat` wins, an older or forged list is ignored). A missed refresh never locks anyone out: an expired licence keeps unlocking for a **7-day offline grace**. No failure of the service removes a stored licence. Wrong app, tampered, expired-past-grace, revoked and `ESL1` tokens are refused.

## Using a feature that is now Pro

On launch (after the entitlement check) and whenever it is switched on: if the person does not hold Pro but has a Pro feature configured or running (scheduled tests, a monochrome/custom colour, external disks, Keep Awake settings and the like), Blip shows **one** sheet: "These features are part of Blip Pro", listing them, with two buttons: **Unlock Blip Pro** and **Turn Off Pro Features**. The second button switches every listed feature off in one click and the sheet does not return. Locked controls everywhere else show a small Pro badge and open the Pro screen (except in the Google Play edition, which shows no locked controls).

## The paywall

Every paywall surface shows the optional-support note, translated into all nine app languages:

> Blip Pro is completely optional. Blip is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find Blip useful, it is appreciated, and the app keeps working either way.

Store descriptions label each paid feature as an in-app purchase beside the mention (guideline 2.3.2) and never mention other platforms in App Store notes.

## Open decisions

- **Helper:** the sandboxed App Store build needs the companion helper for fans, temperatures, per-process figures and battery health. The owner wondered whether the helper should work only with Pro. Not gated yet; one gate on the helper connection if wanted.
- **Windows/Linux/sideload keys:** kept (they have no store), unlike the Mac direct build. Say if Windows/Linux direct should be free-only too.

## Tests

Pure decisions (feature table, daily allowance, migration detection, licence verification, provider union) are unit-tested on every platform. Soren suites `pro-unit`, `pro-ui-macos`, `pro-ui-ios` run only in the Hank guest.
