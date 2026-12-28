#if os(macOS)
import AppKit
import Foundation
import IOKit.ps
import Observation

struct BatteryState: Equatable {
    var percentage: Int = 100
    var isCharging: Bool = false
    var isPluggedIn: Bool = false
    var isCharged: Bool = false
    var isLowPowerMode: Bool = false
    var timeToEmptyMinutes: Int?
    var timeToFullMinutes: Int?
    var hasBattery: Bool = true

    var powerSourceLabel: String {
        isPluggedIn ? "Power Adapter" : "Battery"
    }

    var isLowBattery: Bool {
        hasBattery && !isCharging && !isPluggedIn && percentage <= 20
    }

    var statusDescription: String {
        guard hasBattery else {
            return "No internal battery detected"
        }

        if isCharging {
            if let minutes = timeToFullMinutes, minutes > 0 {
                return "\(Self.formatDuration(minutes)) until full"
            }
            return "Charging"
        }

        if isPluggedIn {
            if isCharged || percentage >= 100 {
                return "Fully Charged"
            }
            return "Not Charging"
        }

        if let minutes = timeToEmptyMinutes, minutes > 0 {
            return "\(Self.formatDuration(minutes)) remaining"
        }
        return "Battery Power"
    }

    var timeStatusDescription: String? {
        guard hasBattery else { return nil }

        if isCharging {
            if let minutes = timeToFullMinutes, minutes > 0 {
                return "\(Self.formatDuration(minutes)) until full"
            }
            return "Charging"
        }

        if isPluggedIn {
            return isCharged || percentage >= 100 ? "Fully Charged" : "Not Charging"
        }

        if let minutes = timeToEmptyMinutes, minutes > 0 {
            return "\(Self.formatDuration(minutes)) remaining"
        }
        return nil
    }

    var accessibilitySummary: String {
        guard hasBattery else {
            return "No battery"
        }

        var parts = ["Battery \(percentage) percent"]
        if isCharging {
            parts.append("charging")
        } else if isPluggedIn {
            parts.append(isCharged || percentage >= 100 ? "fully charged" : "on power adapter")
        }
        if isLowPowerMode {
            parts.append("low power mode")
        }
        return parts.joined(separator: ", ")
    }

    private static func formatDuration(_ totalMinutes: Int) -> String {
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return String(format: "%d:%02d", hours, minutes)
        }
        return "\(minutes) min"
    }
}

@Observable
@MainActor
final class BatteryMonitor {
    private(set) var state = BatteryState()

    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var observationTasks: [Task<Void, Never>] = []

    init() {
        refresh()
        startMonitoring()
    }

    isolated deinit {
        if let source = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        for task in observationTasks {
            task.cancel()
        }
    }

    func refresh() {
        var next = readPowerSourceState()
        next.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        if state != next {
            state = next
        }
    }

    func openBatterySettings() {
        openSystemSettings(urlString: "x-apple.systempreferences:com.apple.Battery-Settings.extension")
    }

    func openMenuBarSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.MenuBar-Settings.extension",
            "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension",
            "x-apple.systempreferences:"
        ]
        for urlString in urls {
            if let url = URL(string: urlString), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private func startMonitoring() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(Self.powerSourceCallback, context)?.takeRetainedValue() {
            powerSourceRunLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }

        let powerStateTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                self?.refresh()
            }
        }

        let wakeTask = Task { [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                self?.refresh()
            }
        }

        observationTasks = [powerStateTask, wakeTask]
    }

    private static let powerSourceCallback: IOPowerSourceCallbackType = { context in
        guard let context else { return }
        let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
        Task { @MainActor in
            monitor.refresh()
        }
    }

    private func readPowerSourceState() -> BatteryState {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryState(hasBattery: false)
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  let type = description[kIOPSTypeKey] as? String,
                  type == kIOPSInternalBatteryType else {
                continue
            }

            let currentCapacity = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maxCapacity = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let percentage: Int
            if maxCapacity > 0 {
                let rawPercent = (Double(currentCapacity) / Double(maxCapacity)) * 100.0
                percentage = min(max(Int(rawPercent.rounded()), 0), 100)
            } else {
                percentage = 0
            }

            let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let isCharged = description[kIOPSIsChargedKey] as? Bool ?? false
            let powerSourceState = description[kIOPSPowerSourceStateKey] as? String
            let isPluggedIn = powerSourceState == kIOPSACPowerValue

            let rawTimeToEmpty = description[kIOPSTimeToEmptyKey] as? Int
            let rawTimeToFull = description[kIOPSTimeToFullChargeKey] as? Int

            return BatteryState(
                percentage: percentage,
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                isCharged: isCharged,
                isLowPowerMode: false,
                timeToEmptyMinutes: (rawTimeToEmpty ?? -1) > 0 ? rawTimeToEmpty : nil,
                timeToFullMinutes: (rawTimeToFull ?? -1) > 0 ? rawTimeToFull : nil,
                hasBattery: true
            )
        }

        return BatteryState(hasBattery: false)
    }

    private func openSystemSettings(urlString: String) {
        if let url = URL(string: urlString), NSWorkspace.shared.open(url) {
            return
        }
        if let fallback = URL(string: "x-apple.systempreferences:") {
            NSWorkspace.shared.open(fallback)
        }
    }
}
#endif
