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
    struct MethodSignature: Equatable, Sendable {
        let selectorName: String
        let returnType: String
        let argumentTypes: [String]
    }

    /// Expected Objective-C method signatures observed on macOS 27.2.1.
    /// `argumentTypes` excludes the implicit `self` (`@`) and `_cmd` (`:`) arguments.
    enum PowerUISignatures {
        static let initWithClientName = MethodSignature(
            selectorName: "initWithClientName:",
            returnType: "@",
            argumentTypes: ["@"]
        )
        static let isMCLSupported = MethodSignature(
            selectorName: "isMCLSupported",
            returnType: "B",
            argumentTypes: []
        )
        static let isOBCSupported = MethodSignature(
            selectorName: "isOBCSupported",
            returnType: "B",
            argumentTypes: []
        )
        static let availableChargeLimitsWithError = MethodSignature(
            selectorName: "availableChargeLimitsWithError:",
            returnType: "@",
            argumentTypes: ["^@"]
        )
        static let isMCLCurrentlyEnabled = MethodSignature(
            selectorName: "isMCLCurrentlyEnabled:",
            returnType: "Q",
            argumentTypes: ["^@"]
        )
        static let isSmartChargingCurrentlyEnabled = MethodSignature(
            selectorName: "isSmartChargingCurrentlyEnabled:",
            returnType: "Q",
            argumentTypes: ["^@"]
        )
        static let getMCLLimitWithError = MethodSignature(
            selectorName: "getMCLLimitWithError:",
            returnType: "C",
            argumentTypes: ["^@"]
        )
        static let setMCLLimitError = MethodSignature(
            selectorName: "setMCLLimit:error:",
            returnType: "B",
            argumentTypes: ["C", "^@"]
        )
        static let disableMCL = MethodSignature(
            selectorName: "disableMCL:",
            returnType: "B",
            argumentTypes: ["^@"]
        )
        static let enableSmartCharging = MethodSignature(
            selectorName: "enableSmartCharging:",
            returnType: "B",
            argumentTypes: ["^@"]
        )
        static let disableSmartCharging = MethodSignature(
            selectorName: "disableSmartCharging:",
            returnType: "B",
            argumentTypes: ["^@"]
        )
    }

    private(set) var isChargeLimitSupported = false
    private(set) var isOptimizedChargingSupported = false

    private(set) var isChargeLimitEnabled = false
    private(set) var chargeLimit: Int = 100
    private(set) var availableChargeLimits: [Int] = [80, 85, 90, 95, 100]
    private(set) var isOptimizedChargingEnabled = false

    private(set) var isUpdatingLowPowerMode = false
    private(set) var lastError: String?
    private(set) var chargingUnavailableMessage: String?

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
           let initImp: InitClientFn = Self.resolve(cls, signature: PowerUISignatures.initWithClientName),
           let alloc = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
           let client = initImp(alloc, NSSelectorFromString(PowerUISignatures.initWithClientName.selectorName), "BatteryBack" as NSString) {
            self.powerUIClient = client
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
            chargingUnavailableMessage = "Charging controls aren’t available on this macOS version."
            return
        }

        var chargeLimitUnavailable = false
        var optimizedChargingUnavailable = false

        if let fn: BoolGetterFn = Self.resolve(cls, signature: PowerUISignatures.isMCLSupported) {
            if fn(client, NSSelectorFromString(PowerUISignatures.isMCLSupported.selectorName)) {
                if let limitsFn: ObjErrFn = Self.resolve(cls, signature: PowerUISignatures.availableChargeLimitsWithError),
                   let isEnabledFn: UIntErrFn = Self.resolve(cls, signature: PowerUISignatures.isMCLCurrentlyEnabled),
                   let getLimitFn: U8ErrFn = Self.resolve(cls, signature: PowerUISignatures.getMCLLimitWithError),
                   let _: SetU8ErrFn = Self.resolve(cls, signature: PowerUISignatures.setMCLLimitError),
                   let _: BoolErrFn = Self.resolve(cls, signature: PowerUISignatures.disableMCL) {
                    isChargeLimitSupported = true

                    var error: NSError?
                    if let rawLimits = limitsFn(
                        client,
                        NSSelectorFromString(PowerUISignatures.availableChargeLimitsWithError.selectorName),
                        &error
                    ) as? [NSNumber], !rawLimits.isEmpty {
                        availableChargeLimits = rawLimits.map(\.intValue).sorted()
                    }

                    error = nil
                    let enabledState = isEnabledFn(
                        client,
                        NSSelectorFromString(PowerUISignatures.isMCLCurrentlyEnabled.selectorName),
                        &error
                    )
                    if error == nil {
                        isChargeLimitEnabled = enabledState != 0
                    }

                    error = nil
                    let rawLimit = Int(getLimitFn(
                        client,
                        NSSelectorFromString(PowerUISignatures.getMCLLimitWithError.selectorName),
                        &error
                    ))
                    if error == nil && (50...100).contains(rawLimit) {
                        chargeLimit = isChargeLimitEnabled ? rawLimit : 100
                    }
                } else {
                    isChargeLimitSupported = false
                    chargeLimitUnavailable = true
                }
            } else {
                isChargeLimitSupported = false
            }
        } else {
            isChargeLimitSupported = false
            chargeLimitUnavailable = true
        }

        if let fn: BoolGetterFn = Self.resolve(cls, signature: PowerUISignatures.isOBCSupported) {
            if fn(client, NSSelectorFromString(PowerUISignatures.isOBCSupported.selectorName)) {
                if let obcStateFn: UIntErrFn = Self.resolve(cls, signature: PowerUISignatures.isSmartChargingCurrentlyEnabled),
                   let _: BoolErrFn = Self.resolve(cls, signature: PowerUISignatures.enableSmartCharging),
                   let _: BoolErrFn = Self.resolve(cls, signature: PowerUISignatures.disableSmartCharging) {
                    isOptimizedChargingSupported = true

                    var error: NSError?
                    let obcState = obcStateFn(
                        client,
                        NSSelectorFromString(PowerUISignatures.isSmartChargingCurrentlyEnabled.selectorName),
                        &error
                    )
                    if error == nil {
                        isOptimizedChargingEnabled = obcState != 0
                    }
                } else {
                    isOptimizedChargingSupported = false
                    optimizedChargingUnavailable = true
                }
            } else {
                isOptimizedChargingSupported = false
            }
        } else {
            isOptimizedChargingSupported = false
            optimizedChargingUnavailable = true
        }

        if chargeLimitUnavailable && optimizedChargingUnavailable {
            chargingUnavailableMessage = "Charging controls aren’t available on this macOS version."
        } else if chargeLimitUnavailable {
            chargingUnavailableMessage = "Charge Limit isn’t available on this macOS version."
        } else if optimizedChargingUnavailable {
            chargingUnavailableMessage = "Optimized Battery Charging isn’t available on this macOS version."
        } else {
            chargingUnavailableMessage = nil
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
            if let fn: BoolErrFn = Self.resolve(cls, signature: PowerUISignatures.disableMCL) {
                triedDisable = true
                if fn(client, NSSelectorFromString(PowerUISignatures.disableMCL.selectorName), &error) {
                    succeeded = true
                }
            }
            if !succeeded {
                // Fallback: explicitly set limit to 100% if disable is unavailable or fails.
                if let setFn: SetU8ErrFn = Self.resolve(cls, signature: PowerUISignatures.setMCLLimitError) {
                    let disableError = error
                    error = nil
                    if setFn(client, NSSelectorFromString(PowerUISignatures.setMCLLimitError.selectorName), 100, &error) {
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
            if let fn: SetU8ErrFn = Self.resolve(cls, signature: PowerUISignatures.setMCLLimitError) {
                if fn(client, NSSelectorFromString(PowerUISignatures.setMCLLimitError.selectorName), UInt8(clamped), &error) {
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

        let signature = enabled ? PowerUISignatures.enableSmartCharging : PowerUISignatures.disableSmartCharging
        guard let fn: BoolErrFn = Self.resolve(cls, signature: signature) else {
            lastError = "Optimized Battery Charging control isn’t supported on this macOS version."
            return
        }

        var error: NSError?
        let ok = fn(client, NSSelectorFromString(signature.selectorName), &error)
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

    /// Verifies that an Objective-C instance method exists and matches the exact return type,
    /// argument count, and each argument type (including implicit `self` and `_cmd`).
    nonisolated static func matchingInstanceMethod(on cls: AnyClass, signature: MethodSignature) -> Method? {
        let selector = NSSelectorFromString(signature.selectorName)
        guard let method = class_getInstanceMethod(cls, selector) else {
            return nil
        }
        let returnTypePtr = method_copyReturnType(method)
        defer { free(returnTypePtr) }
        guard String(cString: returnTypePtr) == signature.returnType else {
            return nil
        }

        let expectedArgumentTypes = ["@", ":"] + signature.argumentTypes
        let argumentCount = Int(method_getNumberOfArguments(method))
        guard argumentCount == expectedArgumentTypes.count else {
            return nil
        }

        for (index, expectedType) in expectedArgumentTypes.enumerated() {
            guard let argumentTypePtr = method_copyArgumentType(method, UInt32(index)) else {
                return nil
            }
            let actualType = String(cString: argumentTypePtr)
            free(argumentTypePtr)
            guard actualType == expectedType else {
                return nil
            }
        }

        return method
    }

    nonisolated private static func resolve<T>(_ cls: AnyClass, signature: MethodSignature) -> T? {
        guard let method = matchingInstanceMethod(on: cls, signature: signature) else {
            return nil
        }
        return unsafeBitCast(method_getImplementation(method), to: T.self)
    }
}
#endif
