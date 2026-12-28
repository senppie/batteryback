#if os(macOS)
import AppKit
import SwiftUI

struct BatteryMenuView: View {
    let batteryMonitor: BatteryMonitor
    let launchAtLogin: LaunchAtLoginManager

    @Binding var showPercentage: Bool
    @Binding var useStatusColors: Bool

    var body: some View {
        let state = batteryMonitor.state

        if state.hasBattery {
            Text("Battery — \(state.percentage)%")
            Text(state.statusDescription)
            Text("Power Source: \(state.powerSourceLabel)")
            if state.isLowPowerMode {
                Text("Low Power Mode: On")
            }
        } else {
            Text("No Battery Detected")
            Text("Power Source: Power Adapter")
        }

        Divider()

        Toggle("Show Percentage", isOn: $showPercentage)
        Toggle("Status Colors", isOn: $useStatusColors)
        Toggle(
            "Launch at Login",
            isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            )
        )

        if let message = launchAtLogin.statusMessage {
            Text(message)
        }

        Divider()

        Button("Menu Bar Settings…") {
            batteryMonitor.openMenuBarSettings()
        }

        Button("Battery Settings…") {
            batteryMonitor.openBatterySettings()
        }

        Divider()

        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
#endif
