import SwiftUI

@main
struct OldMacBattApp: App {
    #if os(macOS)
    @State private var batteryMonitor = BatteryMonitor()
    @State private var powerControls = PowerControlsManager()
    @State private var launchAtLogin = LaunchAtLoginManager()
    @AppStorage("showPercentage") private var showPercentage = true
    @AppStorage("percentagePlacement") private var percentagePlacementRaw = PercentagePlacement.leading.rawValue
    @AppStorage("useStatusColors") private var useStatusColors = true
    #endif

    var body: some Scene {
        #if os(macOS)
        MenuBarExtra {
            BatteryMenuView(
                batteryMonitor: batteryMonitor,
                powerControls: powerControls,
                launchAtLogin: launchAtLogin,
                showPercentage: $showPercentage,
                percentagePlacementRaw: $percentagePlacementRaw,
                useStatusColors: $useStatusColors
            )
        } label: {
            BatteryMenuBarLabel(
                state: batteryMonitor.state,
                showPercentage: showPercentage,
                placement: PercentagePlacement(rawValue: percentagePlacementRaw) ?? .leading,
                useStatusColors: useStatusColors
            )
        }
        .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            ContentView()
        }
        #endif
    }
}
