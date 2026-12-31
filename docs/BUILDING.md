# Building and testing Blip

Here is everything you need to make your own Blip, run its tests, and (for the maintainer) ship it.

## Mac, iPhone and iPad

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

## Windows

```powershell
# Build from source (Rust stable)
cd desktop
cargo build --release -p blip-desktop      # target\release\Blip.exe + blip-cli.exe
cargo test --workspace
```

## Linux

```bash
# Build from source on Linux (Rust stable)
cd desktop
cargo build --release -p blip-desktop      # target/release/Blip + blip-cli
cargo test --workspace
```

## Android

```bash
# Needs JDK 17, the Android SDK with NDK 27.1, Rust with the Android targets, and cargo-ndk
cd android
./gradlew :app:assembleDebug                 # every ABI; add -PblipAbis=arm64-v8a for one
./gradlew :app:testDebugUnitTest :app:lintDebug
tools/smoke.sh path/to/app.apk shots         # on a running emulator or device
```

### Google Play uploads (maintainer)

The **Play** workflow runs only when started by hand and uses the `PLAY_SERVICE_ACCOUNT_JSON` secret (a service account with access to Blip only). Without `commit`, it changes nothing.

- `gh workflow run play.yml -f action=check`
- `gh workflow run play.yml -f action=listings` (add `-f commit=true` to apply `android/play/listings/`)
- `gh workflow run play.yml -f action=images` (add `-f commit=true` to replace each language’s icon, feature graphic and phone screenshots with those in `android/play/`)
- `gh workflow run play.yml -f action=bundle -f run_id=<Android run>` (closed testing, as a draft; only the Apps By Blaine Testers Google group can install it, set up once by hand: [`android/PLAY_CLOSED_TESTING.md`](../android/PLAY_CLOSED_TESTING.md))

### Signed builds (maintainer)

1. Once, on your own Mac: `android/tools/setup-signing.sh`. It creates the release key in `~/.android-keys/blip` with a random password it never shows, stores the four `ANDROID_*` secrets on GitHub, and records the certificate's fingerprint in `android/signing-cert.sha256`. Commit that file, and back up the key folder: updates must be signed with the same key.
2. A signed APK: `gh workflow run android.yml`, then take `Blip-android-signed-apk` from the run (the Google Play bundle is `Blip-android-play-bundle`). It's built only after the emulator tests pass, and CI refuses an APK signed with any other key.
3. A release: push a tag such as `android-v2.1.0-beta.1` (dispatch the workflow at that tag if the commit has `[ci skip]`). CI drafts a GitHub prerelease with the APK and checksums; nothing is public until you publish the draft. `android/tools/version.sh` turns the tag into the version name and an ever-rising version code.
