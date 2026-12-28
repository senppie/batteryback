#if os(macOS)
import AppKit
import Foundation
import IOKit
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
    var cycleCount: Int?
    var healthPercent: Int?
    var adapterWatts: Int?
    var currentCapacityMAh: Int?
    var maxCapacityMAh: Int?
    var designCapacityMAh: Int?
    var hasBattery: Bool = true

    var powerSourceLabel: String {
        isPluggedIn ? "Power Adapter" : "Battery"
    }

    var isLowBattery: Bool {
        hasBattery && !isCharging && !isPluggedIn && percentage <= 20
    }

    var isChargingOnHold: Bool {
        hasBattery && isPluggedIn && !isCharging && !isCharged && percentage < 100
    }

    var capacityDescription: String? {
        guard hasBattery, let current = currentCapacityMAh, let max = maxCapacityMAh, max > 0 else {
            return nil
        }
        return "\(current.formatted()) / \(max.formatted()) mAh"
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
            return "Charging On Hold"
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
            return isCharged || percentage >= 100 ? "Fully Charged" : "Charging On Hold"
        }

        if let minutes = timeToEmptyMinutes, minutes > 0 {
            return "\(Self.formatDuration(minutes)) remaining"
        }
        return nil
    }

    /// Compact title/value pair displayed on the right side of the metrics card.
    var timeMetric: (title: String, value: String) {
        guard hasBattery else {
            return ("Status", "—")
        }
        if isCharging {
            if let minutes = timeToFullMinutes, minutes > 0 {
                return ("Until Full", Self.formatDuration(minutes))
            }
            return ("Status", "Charging")
        }
        if isPluggedIn {
            if isCharged || percentage >= 100 {
                return ("Status", "Full")
            }
            return ("Status", "On Hold")
        }
        if let minutes = timeToEmptyMinutes, minutes > 0 {
            return ("Remaining", Self.formatDuration(minutes))
        }
        return ("Remaining", "Calculating…")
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
    private var systemHealthTask: Task<Void, Never>?
    private var systemReportedHealthPercent: Int?
    private var lastSystemHealthRefresh: Date?

    private static let systemHealthRefreshInterval: TimeInterval = 300

    init() {
        refresh(forceSystemHealth: true)
        startMonitoring()
    }

    isolated deinit {
        if let source = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        systemHealthTask?.cancel()
        for task in observationTasks {
            task.cancel()
        }
    }

    func refresh(forceSystemHealth: Bool = false) {
        var next = readPowerSourceState()
        next.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        if next.hasBattery, let systemHealth = systemReportedHealthPercent {
            next.healthPercent = systemHealth
        }
        if state != next {
            state = next
        }
        if next.hasBattery {
            refreshSystemHealth(force: forceSystemHealth)
        }
    }

    func openBatterySettings() {
        openSystemSettings(urlString: "x-apple.systempreferences:com.apple.Battery-Settings.extension")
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
                self?.refresh(forceSystemHealth: true)
            }
        }

        observationTasks = [powerStateTask, wakeTask]
    }

    private func refreshSystemHealth(force: Bool) {
        if systemHealthTask != nil {
            return
        }
        if !force,
           let lastRefresh = lastSystemHealthRefresh,
           Date().timeIntervalSince(lastRefresh) < Self.systemHealthRefreshInterval {
            return
        }

        systemHealthTask = Task { [weak self] in
            let health = await Task.detached(priority: .utility) {
                Self.readSystemProfilerMaxCapacityPercent()
            }.value

            guard let self, !Task.isCancelled else { return }
            self.systemHealthTask = nil
            self.lastSystemHealthRefresh = Date()

            if let health {
                self.systemReportedHealthPercent = health
                if self.state.hasBattery && self.state.healthPercent != health {
                    self.state.healthPercent = health
                }
            }
        }
    }

    nonisolated private static func readSystemProfilerMaxCapacityPercent() -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["SPPowerDataType"] as? [[String: Any]] else {
            return nil
        }

        for entry in entries {
            if let healthInfo = entry["sppower_battery_health_info"] as? [String: Any],
               let rawString = healthInfo["sppower_battery_health_maximum_capacity"] as? String {
                let cleaned = rawString
                    .replacingOccurrences(of: "%", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let percent = Int(cleaned), (1...100).contains(percent) {
                    return percent
                }
            }
        }

        return nil
    }

    private static let powerSourceCallback: IOPowerSourceCallbackType = { context in
        guard let context else { return }
        let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
        Task { @MainActor in
            monitor.refresh()
        }
    }

    private func readPowerSourceState() -> BatteryState {
        let adapterWatts = Self.readAdapterWatts()
        let details = Self.readSmartBatteryDetails()

        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryState(adapterWatts: adapterWatts, hasBattery: false)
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
                cycleCount: details.cycleCount,
                healthPercent: details.healthPercent,
                adapterWatts: isPluggedIn ? adapterWatts : nil,
                currentCapacityMAh: details.currentCapacityMAh,
                maxCapacityMAh: details.maxCapacityMAh,
                designCapacityMAh: details.designCapacityMAh,
                hasBattery: true
            )
        }

        return BatteryState(adapterWatts: adapterWatts, hasBattery: false)
    }

    private static func readAdapterWatts() -> Int? {
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
              let watts = details[kIOPSPowerAdapterWattsKey] as? Int,
              watts > 0 else {
            return nil
        }
        return watts
    }

    private static func readSmartBatteryDetails() -> (
        cycleCount: Int?,
        healthPercent: Int?,
        currentCapacityMAh: Int?,
        maxCapacityMAh: Int?,
        designCapacityMAh: Int?
    ) {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else {
            return (nil, nil, nil, nil, nil)
        }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(
            service,
            &propertiesRef,
            kCFAllocatorDefault,
            0
        ) == KERN_SUCCESS,
              let properties = propertiesRef?.takeRetainedValue() as? [String: Any] else {
            return (nil, nil, nil, nil, nil)
        }

        let batteryData = properties["BatteryData"] as? [String: Any]
        let cycleCount = properties["CycleCount"] as? Int
        let rawDesignCapacity = (properties["DesignCapacity"] as? Int) ?? (batteryData?["DesignCapacity"] as? Int)
        let rawNominalCapacity = (properties["NominalChargeCapacity"] as? Int) ?? (batteryData?["NominalChargeCapacity"] as? Int)
        let rawMaxCapacity = (properties["AppleRawMaxCapacity"] as? Int) ?? (batteryData?["AppleRawMaxCapacity"] as? Int)
        let rawCurrentCapacity = (properties["AppleRawCurrentCapacity"] as? Int) ?? (batteryData?["AppleRawCurrentCapacity"] as? Int)

        let designCapacity = (rawDesignCapacity ?? 0) > 0 ? rawDesignCapacity : nil
        let nominalCapacity = (rawNominalCapacity ?? 0) > 0 ? rawNominalCapacity : nil
        let maxCapacity = (rawMaxCapacity ?? 0) > 0 ? rawMaxCapacity : nil
        let currentCapacity = (rawCurrentCapacity ?? 0) > 0 ? rawCurrentCapacity : nil

        // Fallback when system_profiler hasn't reported Maximum Capacity yet (or on Intel Macs).
        // Avoid top-level MaxCapacity: on Apple Silicon it is a normalized 0...100 charge scale, not health.
        let healthPercent: Int?
        if let nominal = nominalCapacity, let design = designCapacity {
            healthPercent = min(Int((Double(nominal) / Double(design) * 100.0).rounded()), 100)
        } else if let rawMax = maxCapacity, let design = designCapacity {
            healthPercent = min(Int((Double(rawMax) / Double(design) * 100.0).rounded()), 100)
        } else {
            healthPercent = nil
        }

        return (cycleCount, healthPercent, currentCapacity, maxCapacity, designCapacity)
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
