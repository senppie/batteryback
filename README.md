# BatteryBack

A macOS menu bar app that brings back the classic battery icon and more.

## Requirements

- macOS 27.0 or later
- Xcode 27 or later (only if building from source)

## Download and Install

1. Open the [Releases](https://github.com/senppie/batteryback/releases) page and download `BatteryBack-<version>.dmg` (and optionally `BatteryBack-<version>.dmg.sha256` to verify the download).
2. *(Optional)* To verify the file wasn't altered, put both downloaded files in the same folder, open Terminal there, and run:
   ```sh
   shasum -a 256 -c BatteryBack-<version>.dmg.sha256
   ```
   You should see `OK`.
3. Open `BatteryBack-<version>.dmg` and drag **BatteryBack** into **Applications**.
4. Eject the BatteryBack disk image.

### First Launch (Unsigned App Warning)

Because BatteryBack is distributed for free without a paid Apple Developer certificate, it is **not signed or notarized by Apple**. macOS will block it the first time you try to open it.

To allow BatteryBack on your Mac:

1. Open **BatteryBack** from **Applications**. When macOS says it cannot verify the app, click **Done** (or **OK**).
2. Open **System Settings** → **Privacy & Security**.
3. Scroll down to the **Security** section. You should see a message saying **BatteryBack** was blocked from use because it is not from an identified developer.
4. Click **Open Anyway**.
5. Confirm by clicking **Open** (and enter your Mac password if prompted).

You only need to do this once per downloaded version. Do not turn off Gatekeeper system-wide.

## Build from Source

1. Clone this repository and open `BatteryBack.xcodeproj` in Xcode 27 or later.
2. Select the **BatteryBack** scheme and click **Run** (`Cmd+R`).

You can also build and run the tests from Terminal:

```sh
xcodebuild -project BatteryBack.xcodeproj -scheme BatteryBack -destination 'platform=macOS' build
xcodebuild -project BatteryBack.xcodeproj -scheme BatteryBack -destination 'platform=macOS' test
```
