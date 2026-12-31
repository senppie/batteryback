# BatteryBack

A macOS menu bar app that displays a classic battery icon, battery details, Low Power Mode, charging controls, and Launch at Login.

## Requirements & Project Settings
- Xcode 27 or later. The project uses the JSON `project.xcproj` format, which older project-editing tools that only understand `project.pbxproj` cannot edit.
- Platform: macOS 27.0+ (`MACOSX_DEPLOYMENT_TARGET = 27.0`, macOS-only).
- App ID: `io.github.senppie.BatteryBack`.
- Menu-bar-only app (`INFOPLIST_KEY_LSUIElement = YES`), App Sandbox off (`ENABLE_APP_SANDBOX = NO`), Hardened Runtime on (`ENABLE_HARDENED_RUNTIME = YES`).

## Build
```sh
xcodebuild -project BatteryBack.xcodeproj -scheme BatteryBack -destination 'platform=macOS' build
```
When running inside Xcode, prefer the `BuildProject` MCP tool.

## Tests
```sh
xcodebuild -project BatteryBack.xcodeproj -scheme BatteryBack -destination 'platform=macOS' test
```
When running inside Xcode, press Command-U or prefer the `RunAllTests` MCP tool.
GitHub Actions runs these build and test checks on every pull request and push to `main` (`.github/workflows/ci.yml`).

## File Layout
- `BatteryBack/BatteryBackApp.swift` — App entry point; wires up `AppDelegate` with an empty `Settings` scene.
- `BatteryBack/StatusBarController.swift` — Owns the menu bar icon, left-click popover, right-click menu, About window, `BatterySettings` (`UserDefaults`), and `AppDelegate`.
- `BatteryBack/BatteryMonitor.swift` — Reads battery status, adapter watts, and health via IOKit and `system_profiler`.
- `BatteryBack/ClassicBatteryIconRenderer.swift` — Draws the classic menu bar battery icon, percentage text, and charging/plug symbols.
- `BatteryBack/BatteryMenuView.swift` — SwiftUI popover UI for battery details and controls.
- `BatteryBack/PowerControlsManager.swift` — Changes Low Power Mode (`pmset`), Charge Limit, and Optimized Battery Charging (private `PowerUI` framework).
- `BatteryBack/LaunchAtLoginManager.swift` — Manages Launch at Login via `SMAppService.mainApp`.
- `BatteryBack/AboutView.swift` — SwiftUI About window with icon, version, description, and GitHub link.
- `BatteryBackTests/BatteryBackTests.swift` — Swift Testing unit tests for `BatteryState` and `BatterySettings`.

## Rules
- Keep each change to one issue, and don't refactor unrelated code.
- Read the comments in `BatteryBack/PowerControlsManager.swift` before editing it. It uses private Apple functions (`PowerUI.framework`) that can change between macOS versions. In particular, don't call `enableMCL:` after `setMCLLimit:error:`, because that resets the limit to 80%.
- Don't change the charge limit, Low Power Mode, or login items on the owner's Mac without asking.
- Never hide a failed action. Show a message.
- Build and test before finishing, and honestly say what couldn't be checked.
- Don't run `git commit`, `git push`, or create branches/PRs without asking.
- Explain results in plain language, because the owner doesn't code.
