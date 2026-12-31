# How Blip works

A peek behind the menu bar.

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

## Project Structure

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
└── LICENSE                              # AGPL-3.0-or-later
```

## Requirements

- **macOS 14.0** (Sonoma) or later
- **Apple Silicon** (M1, M2, M3, M4, or newer)
- Xcode 16+ and XcodeGen (for building from source)

## Contributing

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
