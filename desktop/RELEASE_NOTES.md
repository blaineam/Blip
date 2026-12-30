**Blip for Windows 10 and 11**, x64 and ARM64. A featherlight system monitor in the notification area, with the same popover and live detail panels as Blip on the Mac. No administrator rights, no drivers, no background service. Free to use and open source, with an optional one-time purchase.

**On Linux?** [Blip for Linux is now in beta](https://github.com/blaineam/blip/releases/tag/linux-v2.1.7-beta.1) (x64, arm64 and armv7). Please [open an issue](https://github.com/blaineam/blip/issues/new?template=linux-beta.yml) for anything you run into.

### Download
| Your PC | File |
|---|---|
| Intel or AMD | `Blip-…-windows-x64.zip` |
| Snapdragon and other Windows on Arm | `Blip-…-windows-arm64.zip` |

Unzip and run `Blip.exe`. It offers to **install itself for your user**: Start menu, Settings › Apps (uninstall it there like any app), launch at login, and `blip-cli` on your PATH. Choose **No** to keep running it portably; Settings can install it later. Running a newer download updates the installed copy. For scripts: `Blip.exe --install` and `Blip.exe --uninstall --quiet`. Drag the tray icon out of the **^** overflow to keep it visible.

**SmartScreen:** Blip for Windows isn't code-signed, so Windows may say "Windows protected your PC". Choose **More info › Run anyway**. You can check your download against `SHA256SUMS.txt`.

### Free and Blip Pro
The system monitor, its detail panels, Blip Bench, router and internet ping, and 2 speed tests of each kind a day are free. **Blip Pro** is one optional purchase, paid once. It unlocks traceroute with hop locations, the Cable Speed Test, more and scheduled speed tests, Keep Awake, drive health, external disks, monochrome and custom colors, saved history and export, ending a process, and `blip-cli`. Press Buy in Settings and pay on a Stripe page in your browser. The app then unlocks by itself.

### Cable Speed Test (Blip Pro)
Is a cable run good for 1, 2.5, 5 or 10 Gbit/s? Point Blip at any `iperf3 -s` server (port 5201) from the Network panel or with `blip-cli line-test`. It measures TCP throughput both ways, retransmits, UDP loss and jitter, latency and the negotiated link speed, then gives a verdict that keeps cable faults apart from a server that is simply too busy.

### Languages
The same nine as on the Mac.

Windows keeps CPU die temperature and fan speeds behind kernel drivers, so Blip shows what it can read without admin rights. It needs OpenGL 2.0 or newer, which some virtual machines and Remote Desktop sessions don't provide.

Problems? [Open an issue](https://github.com/blaineam/blip/issues) and attach `%APPDATA%\Blip\blip.log`.
