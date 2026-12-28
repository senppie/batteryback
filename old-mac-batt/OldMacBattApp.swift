import SwiftUI

@main
struct OldMacBattApp: App {
    #if os(macOS)
    @State private var batteryMonitor = BatteryMonitor()
    @State private var launchAtLogin = LaunchAtLoginManager()
    @AppStorage("showPercentage") private var showPercentage = true
    @AppStorage("useStatusColors") private var useStatusColors = true
    #endif

    var body: some Scene {
        #if os(macOS)
        MenuBarExtra {
            BatteryMenuView(
                batteryMonitor: batteryMonitor,
                launchAtLogin: launchAtLogin,
                showPercentage: $showPercentage,
                useStatusColors: $useStatusColors
            )
        } label: {
            BatteryMenuBarLabel(
                state: batteryMonitor.state,
                showPercentage: showPercentage,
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
