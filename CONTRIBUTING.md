# Contributing to Blip

Blip is a tiny system monitor for the Mac menu bar, with companion apps for iPhone and iPad, Windows, Linux and Android. Thank you for thinking about helping. Small fixes, bug reports and good questions are all welcome.

## Before you start

- Please read our [Code of Conduct](CODE_OF_CONDUCT.md). Be kind; assume good intent.
- For anything bigger than a small fix, please **open an issue first** so we can talk about the approach
  before you spend a week on it.
- Found a security problem? Do not open a public issue. Follow [SECURITY.md](SECURITY.md) instead.

## Build and test

**Mac, iPhone and iPad.** You need Xcode 16 or newer and [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The `.xcodeproj` is generated from `project.yml` and is not committed.

```sh
xcodegen generate
xcodebuild test -scheme Blip -destination 'platform=macOS,arch=arm64'
xcodebuild test -scheme BlipMobile -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

**Windows and Linux** (Rust, in `desktop/`): `cargo build --release -p blip-desktop` and `cargo test --workspace`.
**Android** (in `android/`): `./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug`.

[Building and testing Blip](docs/BUILDING.md) has the full list, including the UI tests and the coverage check. Please test on real hardware where you can: simulators cannot read SMC or IOKit sensors.

## Style

Keep Blip tiny and free of outside dependencies. Match the code around yours: SwiftUI, async/await and value types on Apple platforms, ordinary Rust formatting (`cargo fmt`) on desktop. New visible text needs translations in every language we ship.

## Proposing a change

1. Fork the repository and make a branch.
2. Keep the change focused: one idea per pull request, with the tests that go with it.
3. Run the checks above, then open a pull request that says what changed and why.

## License of your contribution

Blip is licensed under the [GNU AGPL, version 3 or later](LICENSE). Outside contributions also need the [contributor agreement](CLA.md), so the app can stay on the app stores. Tick its box in your pull request.

The name, icon and artwork are not licensed: see [TRADEMARKS.md](TRADEMARKS.md).

## Reporting a bug

Open an issue and tell us what you did, what you expected, what happened instead, and your version and
device or system. A screenshot or log helps. Please leave personal data out of it.

Thanks again. We are glad you are here.
