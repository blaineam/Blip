<p align="center">
  <a href="https://wemiller.com/apps/blip/"><img src="docs/readme/icon.png" width="128" height="128" alt="Blip's app icon"></a>
</p>

<h1 align="center">Blip</h1>

<p align="center"><b>Your devices' vitals, at a glance.</b></p>

<p align="center">
  <a href="https://apps.apple.com/app/id6762329495"><img src="docs/readme/app-store.png" height="44" alt="Get Blip on the App Store"></a>&nbsp;
  <a href="https://apps.microsoft.com/detail/9NQL1M5QNMPD"><img src="docs/readme/microsoft-store.png" height="44" alt="Get Blip for Windows from the Microsoft Store"></a>&nbsp;
  <a href="https://wemiller.com/apps/blip/"><img src="docs/readme/website.png" height="44" alt="See more on the website"></a>
</p>

<p align="center">
  <img src="docs/readme/hero.webp" width="100%" alt="Blip in the Mac menu bar with its processor panel open, next to the overview and a speed test on an iPhone">
</p>

The fan just took off like a small helicopter. Who did that? Blip sits in your Mac's menu bar, and one click later you know.

It keeps an eye on the processor, memory, disk, network, graphics, temperature and battery, then gets out of the way. Many system monitors use hundreds of megabytes of memory. Blip uses about 42. It also runs on iPhone, iPad and Windows, and there's a Linux beta.

## What Blip keeps an eye on

- **The whole picture.** One small menu shows how everything is doing. Point at a row for charts, details and the apps that are using the most.
- **Your connection.** A speed test tells you what the line is good for, from video calls to cloud gaming. Ping shows how quickly the internet answers.
- **How fast is fast.** Blip Bench gives every device a score on the same scale, so your phone and your laptop can finally settle it.
- **Trouble, early.** Blip points out what's wrong, like a nearly full disk, a runaway app or a tired battery.
- **Only you.** No ads, no tracking and no account.

## Free, and Pro

| Free | Blip Pro |
|---|---|
| Every monitor panel, widgets and Blip Bench | A map of the route your data takes |
| 2 internet and 2 disk speed tests a day | Speed tests without a limit, or on a schedule |
| Layouts, and a color for each category | Keep Awake, drive health, external disks, Shortcuts and history |

Pro is optional, and you buy it once. On a Mac it comes with the App Store version. The direct download is the free one. If you paid for Blip on the Mac App Store before it became free, Blip Pro is already yours.

## Get it

- **Mac, iPhone and iPad:** [Blip Stats on the App Store](https://apps.apple.com/app/id6762329495). You need a Mac with Apple silicon and macOS 14, or iOS or iPadOS 17, or later. On the Mac, the small free [Blip Helper](https://github.com/blaineam/Blip/releases/latest/download/BlipHelper.dmg) adds the readings that App Store apps can't reach, like fans and temperatures.
- **Mac, straight from here:** [download Blip.dmg](https://github.com/blaineam/Blip/releases/latest/download/Blip.dmg), or run `brew install --cask blaineam/tap/blip`.
- **Windows 10 and 11:** [Microsoft Store](https://apps.microsoft.com/detail/9NQL1M5QNMPD), or the [zip file](https://github.com/blaineam/Blip/releases/tag/windows-v2.1.7).
- **Linux:** [the beta](https://github.com/blaineam/Blip/releases/tag/linux-v2.1.7-beta.1). [Tell us how it goes](https://github.com/blaineam/Blip/issues/new?template=linux-beta.yml) on your machine.

## Build it yourself

For the Mac app you need Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/blaineam/Blip.git
cd Blip
xcodegen generate
open Blip.xcodeproj
```

Pick the Blip scheme and press Run. Windows, Linux, Android and the tests are in [Building and testing Blip](docs/BUILDING.md). For the long version of everything above, see [Everything Blip can do](docs/GUIDE.md) and [How Blip works](docs/HOW-IT-WORKS.md).

## Lend a hand

Bugs, ideas and pull requests are all welcome. [Open an issue](https://github.com/blaineam/Blip/issues), or read [how to contribute](CONTRIBUTING.md) first. We keep things friendly here, and the [code of conduct](CODE_OF_CONDUCT.md) says how. For a security problem, please use **Report a vulnerability** on the Security tab.

These people have already made Blip better. Thank you.

[![The people who have contributed to Blip](https://contrib.rocks/image?repo=blaineam/Blip)](https://github.com/blaineam/Blip/graphs/contributors)

## License

Blip is free software under the [GNU AGPL, version 3 or later](LICENSE). Read it, change it and share it, as long as you pass the same freedoms on.

The name, icon and artwork stay with Blip, and [TRADEMARKS.md](TRADEMARKS.md) explains what that means for a fork. Versions shared before December 31, 2026 were MIT licensed and stay that way, and [that license](LICENSES/MIT.txt) is kept here.

<p align="center"><sub>Made by <a href="https://wemiller.com">Blaine Miller</a>, along with <a href="https://wemiller.com/apps/">a whole family of apps</a>.</sub></p>
