<div align="center">
  <img src="docs/app-icon.png" alt="BatteryBack app icon" width="128" height="128" />
  <h1>BatteryBack</h1>
  <p>A macOS menu bar app that brings back the classic battery icon, plus battery details and power controls.</p>
  <p>
    <a href="https://github.com/senppie/BatteryBack/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/senppie/BatteryBack/ci.yml?branch=main&style=flat-square&logo=github&label=build" alt="Build status" /></a>
    <a href="https://github.com/senppie/BatteryBack/releases/latest"><img src="https://img.shields.io/github/v/release/senppie/BatteryBack?style=flat-square&label=release" alt="Latest release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/github/license/senppie/BatteryBack?style=flat-square&label=license&color=007ec6" alt="License" /></a>
    <a href="#requirements"><img src="https://img.shields.io/badge/macOS-27%2B-000000?style=flat-square" alt="macOS 27+" /></a>
  </p>
</div>

---

<p align="center">
  <img src="docs/screenshot.png" alt="BatteryBack menu bar popover showing battery details, charging controls, and display settings" width="340" />
</p>

## Features

- **Classic menu bar icon** — Restores the classic rectangular battery icon with optional percentage text placed to the left or right, charging bolt and plug indicators, and status colors (yellow in Low Power Mode, red when unplugged at 20% or below).
- **Battery details** — Click the icon to see battery level, power source, time remaining or until full, health percentage, cycle count, adapter wattage, and current, maximum, and design capacities (mAh).
- **Power and charging controls** — Toggle Low Power Mode, adjust Charge Limit, and toggle Optimized Battery Charging on supported Macs and macOS versions.
- **Everyday controls** — Launch at Login and a shortcut to Battery Settings.

## Planned Features

<details open>

- [ ] Apps using significant energy
- [ ] High Power Mode for MacBook Pro
- [ ] macOS 27 battery icon style with optional side percentage
- [ ] More battery and charger info (voltage, battery cells, adapter output, charging power, and adapter type such as wired) in a separate collapsible/pinnable section
- [ ] Better menu organization and section groups (Overview, Battery & Charger Details, Power & Charging, Menu Bar Display, and App & Startup)
- [ ] Menu customization (reorder, pin, and hide/remove sections for quick access, with a Customize menu to restore hidden sections instead of going into Advanced Settings)
- [ ] Menu polish and animations
- [ ] More status color options (including green when charging)

</details>

Have an idea or found a bug? Feel free to open an issue on [GitHub Issues](https://github.com/senppie/BatteryBack/issues).

## Requirements

- macOS 27.0 or later
- Xcode 27 or later *(only if building from source)*

## Download and Install

1. Open the [Releases](https://github.com/senppie/BatteryBack/releases) page and download `BatteryBack-<version>.dmg` (and optionally `BatteryBack-<version>.dmg.sha256` to verify the download).
2. Open `BatteryBack-<version>.dmg` and drag **BatteryBack** into **Applications**.
3. Eject the BatteryBack disk image.

> [!TIP]
> **Optional: verify your download**
>
> To make sure the file wasn't altered, put both downloaded files in the same folder, open Terminal there, and run:
>
> ```sh
> shasum -a 256 -c BatteryBack-<version>.dmg.sha256
> ```
>
> You should see `OK`.

### First Launch (Unsigned App Warning)

> [!WARNING]
> Because BatteryBack is distributed for free without a paid Apple Developer certificate, it is **not signed or notarized by Apple**. macOS will block it the first time you try to open it. Do not turn off Gatekeeper system-wide—allow only this app using the steps below.

1. Open **BatteryBack** from **Applications**. When macOS says it cannot verify the app, click **Done** (or **OK**).
2. Open **System Settings** → **Privacy & Security**.
3. Scroll down to the **Security** section. You should see a message saying **BatteryBack** was blocked from use because it is not from an identified developer.
4. Click **Open Anyway**.
5. Confirm by clicking **Open** (and enter your Mac password if prompted).

You only need to do this once per downloaded version.

## Build from Source

1. Clone this repository and open `BatteryBack.xcodeproj` in Xcode 27 or later.
2. Select the **BatteryBack** scheme and click **Run** (`Cmd+R`).

You can also build and run the tests from Terminal:

```sh
xcodebuild -project BatteryBack.xcodeproj -scheme BatteryBack -destination 'platform=macOS' build
xcodebuild -project BatteryBack.xcodeproj -scheme BatteryBack -destination 'platform=macOS' test
```

## License

BatteryBack is released under the [MIT License](LICENSE).
