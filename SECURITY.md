# Security

Blip reads your system's sensors and runs a small helper, so we take it seriously when something could be misused.

## How to report a problem

Please report it privately, so it can be fixed before anyone can misuse it:

1. Open this repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Tell us what you found, how to reproduce it, and which version or commit you tested.

Please do not open a public issue or share details elsewhere until a fix is out. Please leave real
personal data, passwords and keys out of the report; made-up examples are plenty.

## What to expect

- A reply within a few days.
- A fix as quickly as we can make a safe one.
- Credit in the release notes, unless you would rather stay unnamed.

## What is in scope

- **The helper:** `BlipHelper` and anything that lets another process make it do more than it should, such as ending processes or running commands.
- **Sensor, process and network access:** the code that reads SMC and IOKit sensors, lists processes, and runs ping, traceroute and speed tests. Look for bad input handling and for ways to touch things outside what Blip needs.
- **Install and update paths:** the DMG, the Homebrew cask, the Windows installer and updater, the Linux and Android packages, and anything that could make you run code that is not ours.
- **Shortcuts and App Intents:** the settings and metrics actions, and anything that lets them change more than the documented settings.
- **Privacy:** anything that sends system information anywhere without being asked, including the WAN IP reveal and speed tests.

## What is not in scope

- Someone who already has full control of your Mac or your user account.
- Wrong or missing readings on particular hardware; those are welcome as ordinary issues.

## Supported versions

Only the latest release gets security fixes. Please update before reporting, if you can.

Thank you for helping keep your computer safe.
