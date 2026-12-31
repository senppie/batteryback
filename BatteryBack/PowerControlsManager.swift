#if os(macOS)
import Foundation
import ObjectiveC
import Observation

/// Manages macOS battery power settings:
/// - Low Power Mode (via `pmset -b/-c/-a lowpowermode` with native macOS administrator authentication)
/// - Charge Limit (80–100%) and Optimized Battery Charging (via `PowerUISmartChargeClient`
///   with runtime type-encoding verification so selectors never mismatch across OS updates).
@Observable
@MainActor
final class PowerControlsManager {
    private(set) var isChargeLimitSupported = false
    private(set) var isOptimizedChargingSupported = false

    private(set) var isChargeLimitEnabled = false
    private(set) var chargeLimit: Int = 100
    private(set) var availableChargeLimits: [Int] = [80, 85, 90, 95, 100]
    private(set) var isOptimizedChargingEnabled = false

    private(set) var isUpdatingLowPowerMode = false
    private(set) var lastError: String?

    @ObservationIgnored
    private let powerUIClient: AnyObject?
    @ObservationIgnored
    private let powerUIClass: AnyClass?

    private typealias InitClientFn = @convention(c) (AnyObject, Selector, NSString) -> AnyObject?
    private typealias BoolGetterFn = @convention(c) (AnyObject, Selector) -> Bool
    private typealias UIntErrFn = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> UInt
    private typealias U8ErrFn = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> UInt8
    private typealias SetU8ErrFn = @convention(c) (AnyObject, Selector, UInt8, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool
    private typealias BoolErrFn = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool
    private typealias ObjErrFn = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> AnyObject?

    init() {
        if let bundle = Bundle(path: "/System/Library/PrivateFrameworks/PowerUI.framework"),
           bundle.load(),
           let cls = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type,
           let initMethod = class_getInstanceMethod(cls, NSSelectorFromString("initWithClientName:")),
           let encoding = method_getTypeEncoding(initMethod),
           String(cString: encoding).hasPrefix("@"),
           let alloc = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() {
            let initImp = unsafeBitCast(method_getImplementation(initMethod), to: InitClientFn.self)
            self.powerUIClient = initImp(alloc, NSSelectorFromString("initWithClientName:"), "BatteryBack" as NSString)
            self.powerUIClass = cls
        } else {
            self.powerUIClient = nil
            self.powerUIClass = nil
        }

        refresh()
    }

    func refresh() {
        guard let client = powerUIClient, let cls = powerUIClass else {
            isChargeLimitSupported = false
            isOptimizedChargingSupported = false
            return
        }

        if let fn: BoolGetterFn = resolve(cls, selector: "isMCLSupported", expectedPrefix: "B") {
            isChargeLimitSupported = fn(client, NSSelectorFromString("isMCLSupported"))
        }

        if let fn: BoolGetterFn = resolve(cls, selector: "isOBCSupported", expectedPrefix: "B") {
            isOptimizedChargingSupported = fn(client, NSSelectorFromString("isOBCSupported"))
        }

        if isChargeLimitSupported {
            var error: NSError?
            if let fn: ObjErrFn = resolve(cls, selector: "availableChargeLimitsWithError:", expectedPrefix: "@"),
               let rawLimits = fn(client, NSSelectorFromString("availableChargeLimitsWithError:"), &error) as? [NSNumber],
               !rawLimits.isEmpty {
                availableChargeLimits = rawLimits.map(\.intValue).sorted()
            }

            error = nil
            if let fn: UIntErrFn = resolve(cls, selector: "isMCLCurrentlyEnabled:", expectedPrefix: "Q") {
                let enabledState = fn(client, NSSelectorFromString("isMCLCurrentlyEnabled:"), &error)
                if error == nil {
                    isChargeLimitEnabled = enabledState != 0
                }
            }

            error = nil
            if let fn: U8ErrFn = resolve(cls, selector: "getMCLLimitWithError:", expectedPrefix: "C") {
                let rawLimit = Int(fn(client, NSSelectorFromString("getMCLLimitWithError:"), &error))
                if error == nil && (50...100).contains(rawLimit) {
                    chargeLimit = isChargeLimitEnabled ? rawLimit : 100
                }
            }
        }

        if isOptimizedChargingSupported {
            var error: NSError?
            if let fn: UIntErrFn = resolve(cls, selector: "isSmartChargingCurrentlyEnabled:", expectedPrefix: "Q") {
                let obcState = fn(client, NSSelectorFromString("isSmartChargingCurrentlyEnabled:"), &error)
                if error == nil {
                    isOptimizedChargingEnabled = obcState != 0
                }
            }
        }
    }

    func clearError() {
        lastError = nil
    }

    @discardableResult
    func setChargeLimit(_ limit: Int) -> Bool {
        lastError = nil
        guard let client = powerUIClient, let cls = powerUIClass, isChargeLimitSupported else {
            lastError = "Charge Limit isn’t available on this Mac."
            return false
        }

        let clamped = min(max(limit, 80), 100)
        var error: NSError?
        var succeeded = false

        if clamped >= 100 {
            var triedDisable = false
            if let fn: BoolErrFn = resolve(cls, selector: "disableMCL:", expectedPrefix: "B") {
                triedDisable = true
                if fn(client, NSSelectorFromString("disableMCL:"), &error) {
                    succeeded = true
                }
            }
            if !succeeded {
                // Fallback: explicitly set limit to 100% if disable is unavailable or fails.
                if let setFn: SetU8ErrFn = resolve(cls, selector: "setMCLLimit:error:", expectedPrefix: "B") {
                    let disableError = error
                    error = nil
                    if setFn(client, NSSelectorFromString("setMCLLimit:error:"), 100, &error) {
                        succeeded = true
                    } else {
                        lastError = error?.localizedDescription
                            ?? disableError?.localizedDescription
                            ?? "Couldn’t update Charge Limit."
                    }
                } else {
                    lastError = error?.localizedDescription
                        ?? (triedDisable
                            ? "Couldn’t update Charge Limit."
                            : "Charge Limit control isn’t supported on this macOS version.")
                }
            }
        } else {
            // Do NOT call enableMCL: after setMCLLimit:error:, as it resets the target to 80%.
            if let fn: SetU8ErrFn = resolve(cls, selector: "setMCLLimit:error:", expectedPrefix: "B") {
                if fn(client, NSSelectorFromString("setMCLLimit:error:"), UInt8(clamped), &error) {
                    succeeded = true
                } else {
                    lastError = error?.localizedDescription ?? "Couldn’t set Charge Limit to \(clamped)%."
                }
            } else {
                lastError = "Charge Limit control isn’t supported on this macOS version."
            }
        }

        refresh()
        return succeeded
    }

    func setOptimizedChargingEnabled(_ enabled: Bool) {
        lastError = nil
        guard let client = powerUIClient, let cls = powerUIClass, isOptimizedChargingSupported else {
            lastError = "Optimized Battery Charging isn’t available on this Mac."
            return
        }

        let selectorName = enabled ? "enableSmartCharging:" : "disableSmartCharging:"
        guard let fn: BoolErrFn = resolve(cls, selector: selectorName, expectedPrefix: "B") else {
            lastError = "Optimized Battery Charging control isn’t supported on this macOS version."
            return
        }

        var error: NSError?
        let ok = fn(client, NSSelectorFromString(selectorName), &error)
        if !ok {
            lastError = error?.localizedDescription ?? "Couldn’t update Optimized Battery Charging."
        }

        refresh()
    }

    private enum LowPowerModeScope: Sendable {
        case battery
        case adapter
        case all
    }

    /// Toggles Low Power Mode for the active power source (`-b` on battery, `-c` on adapter,
    /// or `-a` on Macs without a battery) using macOS's native administrator prompt.
    func setLowPowerMode(
        _ enabled: Bool,
        hasBattery: Bool,
        isPluggedIn: Bool,
        onComplete: @escaping @MainActor () -> Void
    ) {
        lastError = nil
        isUpdatingLowPowerMode = true
        // Check hasBattery first because isPluggedIn is false on desktop Macs without a battery.
        let scope: LowPowerModeScope = if !hasBattery {
            .all
        } else if isPluggedIn {
            .adapter
        } else {
            .battery
        }

        Task {
            let errorMessage = await Task.detached(priority: .userInitiated) {
                Self.runLowPowerModeScript(scope: scope, enabled: enabled)
            }.value

            isUpdatingLowPowerMode = false
            if let errorMessage {
                lastError = errorMessage
            }
            onComplete()
        }
    }

    nonisolated private static func runLowPowerModeScript(scope: LowPowerModeScope, enabled: Bool) -> String? {
        // Build the privileged command strictly from fixed literals.
        let scopeFlag = switch scope {
        case .battery: "-b"
        case .adapter: "-c"
        case .all: "-a"
        }
        let valueFlag = enabled ? "1" : "0"
        let scriptSource = "do shell script \"/usr/bin/pmset \(scopeFlag) lowpowermode \(valueFlag)\" with administrator privileges"
        var errorInfo: NSDictionary?
        let script = NSAppleScript(source: scriptSource)
        _ = script?.executeAndReturnError(&errorInfo)

        guard let errorInfo else {
            return nil
        }
        let errorNumber = errorInfo[NSAppleScript.errorNumber] as? Int
        // -128 = user clicked Cancel in the authentication prompt.
        if errorNumber == -128 {
            return nil
        }
        return (errorInfo[NSAppleScript.errorMessage] as? String) ?? "Couldn’t change Low Power Mode."
    }

    private func resolve<T>(_ cls: AnyClass, selector name: String, expectedPrefix: String) -> T? {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(cls, selector),
              let encoding = method_getTypeEncoding(method),
              String(cString: encoding).hasPrefix(expectedPrefix) else {
            return nil
        }
        return unsafeBitCast(method_getImplementation(method), to: T.self)
    }
}
#endif
