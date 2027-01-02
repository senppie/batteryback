import Foundation
import ObjectiveC
import Testing
@testable import BatteryBack

@Suite("BatteryState")
struct BatteryStateTests {
    @Test("timeMetric returns expected title and value for each power state")
    func timeMetricCases() {
        let cases: [(label: String, state: BatteryState, expectedTitle: String, expectedValue: String)] = [
            ("No battery", BatteryState(hasBattery: false), "Status", "—"),
            (
                "Charging with 65 minutes left",
                BatteryState(isCharging: true, isPluggedIn: true, timeToFullMinutes: 65),
                "Until Full",
                "1h 5m"
            ),
            (
                "Charging with time unknown",
                BatteryState(isCharging: true, isPluggedIn: true, timeToFullMinutes: nil),
                "Status",
                "Charging"
            ),
            (
                "Plugged in, not charging, 80%",
                BatteryState(percentage: 80, isCharging: false, isPluggedIn: true),
                "Status",
                "On Hold"
            ),
            (
                "Plugged in, 100%",
                BatteryState(percentage: 100, isCharging: false, isPluggedIn: true),
                "Status",
                "Full"
            ),
            (
                "On battery with 312 minutes left",
                BatteryState(isCharging: false, isPluggedIn: false, timeToEmptyMinutes: 312),
                "Remaining",
                "5h 12m"
            ),
            (
                "On battery with time unknown",
                BatteryState(isCharging: false, isPluggedIn: false, timeToEmptyMinutes: nil),
                "Remaining",
                "Calculating…"
            ),
            (
                "Plugged in and marked charged below 100%",
                BatteryState(percentage: 80, isCharging: false, isPluggedIn: true, isCharged: true),
                "Status",
                "Full"
            ),
            (
                "Charging with zero minutes",
                BatteryState(isCharging: true, isPluggedIn: true, timeToFullMinutes: 0),
                "Status",
                "Charging"
            ),
            (
                "Charging with negative minutes",
                BatteryState(isCharging: true, isPluggedIn: true, timeToFullMinutes: -10),
                "Status",
                "Charging"
            ),
            (
                "On battery with zero minutes",
                BatteryState(isCharging: false, isPluggedIn: false, timeToEmptyMinutes: 0),
                "Remaining",
                "Calculating…"
            ),
            (
                "On battery with negative minutes",
                BatteryState(isCharging: false, isPluggedIn: false, timeToEmptyMinutes: -5),
                "Remaining",
                "Calculating…"
            ),
            (
                "Charging under one hour",
                BatteryState(isCharging: true, isPluggedIn: true, timeToFullMinutes: 45),
                "Until Full",
                "45m"
            ),
            (
                "On battery under one hour",
                BatteryState(isCharging: false, isPluggedIn: false, timeToEmptyMinutes: 45),
                "Remaining",
                "45m"
            ),
        ]

        for testCase in cases {
            let metric = testCase.state.timeMetric
            #expect(metric.title == testCase.expectedTitle, "\(testCase.label) title")
            #expect(metric.value == testCase.expectedValue, "\(testCase.label) value")
        }
    }

    @Test("isLowBattery is true only at or below 20% on battery")
    func isLowBatteryCases() {
        #expect(BatteryState(percentage: 20, isCharging: false, isPluggedIn: false).isLowBattery)
        #expect(!BatteryState(percentage: 21, isCharging: false, isPluggedIn: false).isLowBattery)
        #expect(!BatteryState(percentage: 20, isCharging: false, isPluggedIn: true).isLowBattery)
        #expect(!BatteryState(percentage: 20, isCharging: true, isPluggedIn: false).isLowBattery)
        #expect(!BatteryState(percentage: 10, hasBattery: false).isLowBattery)
    }

    @Test("accessibilitySummary describes charging, plugged in, Low Power Mode, and no battery")
    func accessibilitySummaryCases() {
        let charging = BatteryState(percentage: 55, isCharging: true, isPluggedIn: true)
        #expect(charging.accessibilitySummary == "Battery 55 percent, charging")

        let pluggedIn = BatteryState(percentage: 80, isCharging: false, isPluggedIn: true)
        #expect(pluggedIn.accessibilitySummary == "Battery 80 percent, on power adapter")

        let lowPowerMode = BatteryState(percentage: 42, isLowPowerMode: true)
        #expect(lowPowerMode.accessibilitySummary == "Battery 42 percent, low power mode")

        let noBattery = BatteryState(hasBattery: false)
        #expect(noBattery.accessibilitySummary == "No battery")

        let fullyCharged = BatteryState(percentage: 100, isCharging: false, isPluggedIn: true)
        #expect(fullyCharged.accessibilitySummary == "Battery 100 percent, fully charged")

        let chargedBelowHundred = BatteryState(percentage: 80, isCharging: false, isPluggedIn: true, isCharged: true)
        #expect(chargedBelowHundred.accessibilitySummary == "Battery 80 percent, fully charged")

        let chargingLowPower = BatteryState(percentage: 55, isCharging: true, isPluggedIn: true, isLowPowerMode: true)
        #expect(chargingLowPower.accessibilitySummary == "Battery 55 percent, charging, low power mode")
    }
}

@Suite("BatterySettings")
struct BatterySettingsTests {
    private func makeTemporarySuite() throws -> (name: String, defaults: UserDefaults) {
        let suiteName = "io.github.senppie.BatteryBackTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (suiteName, defaults)
    }

    @Test("uses expected defaults for a fresh store")
    func defaultValues() throws {
        let suite = try makeTemporarySuite()
        defer { suite.defaults.removePersistentDomain(forName: suite.name) }

        let settings = BatterySettings(defaults: suite.defaults)
        #expect(settings.showPercentage)
        #expect(settings.percentagePlacementRaw == PercentagePlacement.leading.rawValue)
        #expect(settings.placement == .leading)
        #expect(settings.useStatusColors)
    }

    @Test("remembers preference changes in UserDefaults")
    func persistsChanges() throws {
        let suite = try makeTemporarySuite()
        defer { suite.defaults.removePersistentDomain(forName: suite.name) }

        let settings = BatterySettings(defaults: suite.defaults)
        settings.showPercentage = false
        settings.percentagePlacementRaw = PercentagePlacement.trailing.rawValue
        settings.useStatusColors = false

        let reloaded = BatterySettings(defaults: suite.defaults)
        #expect(!reloaded.showPercentage)
        #expect(reloaded.percentagePlacementRaw == PercentagePlacement.trailing.rawValue)
        #expect(reloaded.placement == .trailing)
        #expect(!reloaded.useStatusColors)
    }

    @Test("falls back to leading placement when stored value is invalid")
    func invalidPlacementFallback() throws {
        let suite = try makeTemporarySuite()
        defer { suite.defaults.removePersistentDomain(forName: suite.name) }

        suite.defaults.set("invalid", forKey: "percentagePlacement")
        let settings = BatterySettings(defaults: suite.defaults)
        #expect(settings.placement == .leading)
    }
}

private final class DummyPowerUIClient: NSObject {
    @objc(initWithClientName:)
    init(clientName: NSString) {
        super.init()
    }

    @objc(isMCLSupported)
    func isMCLSupported() -> Bool { false }

    @objc(isOBCSupported)
    func isOBCSupported() -> Bool { false }

    @objc(availableChargeLimitsWithError:)
    func availableChargeLimits(withError error: NSErrorPointer) -> NSArray? { nil }

    @objc(isMCLCurrentlyEnabled:)
    func isMCLCurrentlyEnabled(_ error: NSErrorPointer) -> UInt { 0 }

    @objc(isSmartChargingCurrentlyEnabled:)
    func isSmartChargingCurrentlyEnabled(_ error: NSErrorPointer) -> UInt { 0 }

    @objc(getMCLLimitWithError:)
    func getMCLLimit(withError error: NSErrorPointer) -> UInt8 { 100 }

    @objc(setMCLLimit:error:)
    func setMCLLimit(_ limit: UInt8, error: NSErrorPointer) -> Bool { false }

    @objc(disableMCL:)
    func disableMCL(_ error: NSErrorPointer) -> Bool { false }

    @objc(enableSmartCharging:)
    func enableSmartCharging(_ error: NSErrorPointer) -> Bool { false }

    @objc(disableSmartCharging:)
    func disableSmartCharging(_ error: NSErrorPointer) -> Bool { false }
}

@Suite("PowerControlsManager signature matching")
struct PowerControlsSignatureTests {
    @Test("matches a method with the exact return type, argument count, and argument types")
    func matchesExactSignature() {
        let method = PowerControlsManager.matchingInstanceMethod(
            on: DummyPowerUIClient.self,
            signature: PowerControlsManager.PowerUISignatures.setMCLLimitError
        )
        #expect(method != nil)
    }

    @Test("rejects a method with a wrong return type")
    func rejectsWrongReturnType() {
        let wrongReturn = PowerControlsManager.MethodSignature(
            selectorName: "isMCLSupported",
            returnType: "Q",
            argumentTypes: []
        )
        #expect(PowerControlsManager.matchingInstanceMethod(on: DummyPowerUIClient.self, signature: wrongReturn) == nil)
    }

    @Test("rejects a method with a wrong argument type")
    func rejectsWrongArgumentType() {
        let wrongArgType = PowerControlsManager.MethodSignature(
            selectorName: "setMCLLimit:error:",
            returnType: "B",
            argumentTypes: ["Q", "^@"]
        )
        #expect(PowerControlsManager.matchingInstanceMethod(on: DummyPowerUIClient.self, signature: wrongArgType) == nil)
    }

    @Test("rejects a method with too few or too many arguments")
    func rejectsWrongArgumentCount() {
        let tooFew = PowerControlsManager.MethodSignature(
            selectorName: "setMCLLimit:error:",
            returnType: "B",
            argumentTypes: ["C"]
        )
        let tooMany = PowerControlsManager.MethodSignature(
            selectorName: "isMCLSupported",
            returnType: "B",
            argumentTypes: ["^@"]
        )
        #expect(PowerControlsManager.matchingInstanceMethod(on: DummyPowerUIClient.self, signature: tooFew) == nil)
        #expect(PowerControlsManager.matchingInstanceMethod(on: DummyPowerUIClient.self, signature: tooMany) == nil)
    }

    @Test("rejects a missing method")
    func rejectsMissingMethod() {
        let missing = PowerControlsManager.MethodSignature(
            selectorName: "doesNotExistOnDummy:",
            returnType: "B",
            argumentTypes: ["^@"]
        )
        #expect(PowerControlsManager.matchingInstanceMethod(on: DummyPowerUIClient.self, signature: missing) == nil)
    }

    @Test("matches every expected PowerUI signature on the safe dummy class")
    func matchesAllExpectedPowerUISignatures() {
        let signatures = [
            PowerControlsManager.PowerUISignatures.initWithClientName,
            PowerControlsManager.PowerUISignatures.isMCLSupported,
            PowerControlsManager.PowerUISignatures.isOBCSupported,
            PowerControlsManager.PowerUISignatures.availableChargeLimitsWithError,
            PowerControlsManager.PowerUISignatures.isMCLCurrentlyEnabled,
            PowerControlsManager.PowerUISignatures.isSmartChargingCurrentlyEnabled,
            PowerControlsManager.PowerUISignatures.getMCLLimitWithError,
            PowerControlsManager.PowerUISignatures.setMCLLimitError,
            PowerControlsManager.PowerUISignatures.disableMCL,
            PowerControlsManager.PowerUISignatures.enableSmartCharging,
            PowerControlsManager.PowerUISignatures.disableSmartCharging,
        ]

        for signature in signatures {
            #expect(
                PowerControlsManager.matchingInstanceMethod(on: DummyPowerUIClient.self, signature: signature) != nil,
                "Expected signature for \(signature.selectorName) to match DummyPowerUIClient"
            )
        }
    }
}

@Suite("StatusItemRenderKey")
struct StatusItemRenderKeyTests {
    @Test("ignores battery details that don't appear in the menu bar icon")
    func ignoresNonVisibleTelemetry() {
        let baseState = BatteryState(
            percentage: 75,
            isCharging: false,
            isPluggedIn: false,
            isCharged: false,
            isLowPowerMode: false,
            timeToEmptyMinutes: 240,
            timeToFullMinutes: nil,
            cycleCount: 50,
            healthPercent: 98,
            adapterWatts: nil,
            currentCapacityMAh: 3800,
            maxCapacityMAh: 5100,
            designCapacityMAh: 5263,
            hasBattery: true
        )
        let updatedTelemetry = BatteryState(
            percentage: 75,
            isCharging: false,
            isPluggedIn: false,
            isCharged: true,
            isLowPowerMode: false,
            timeToEmptyMinutes: 210,
            timeToFullMinutes: 30,
            cycleCount: 51,
            healthPercent: 97,
            adapterWatts: 70,
            currentCapacityMAh: 3750,
            maxCapacityMAh: 5090,
            designCapacityMAh: 5263,
            hasBattery: true
        )

        let baseKey = StatusItemRenderKey(
            state: baseState,
            showPercentage: true,
            placement: .leading,
            useStatusColors: true,
            isDarkMenuBar: true
        )
        let updatedKey = StatusItemRenderKey(
            state: updatedTelemetry,
            showPercentage: true,
            placement: .leading,
            useStatusColors: true,
            isDarkMenuBar: true
        )

        #expect(baseKey == updatedKey)
    }

    @Test("changes when any visible icon field, setting, or menu bar appearance changes")
    func detectsVisibleChanges() {
        let state = BatteryState(percentage: 75)
        let base = StatusItemRenderKey(
            state: state,
            showPercentage: true,
            placement: .leading,
            useStatusColors: true,
            isDarkMenuBar: true
        )

        #expect(base != StatusItemRenderKey(state: BatteryState(percentage: 74), showPercentage: true, placement: .leading, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: BatteryState(percentage: 75, isCharging: true), showPercentage: true, placement: .leading, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: BatteryState(percentage: 75, isPluggedIn: true), showPercentage: true, placement: .leading, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: BatteryState(percentage: 75, isLowPowerMode: true), showPercentage: true, placement: .leading, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: BatteryState(percentage: 75, hasBattery: false), showPercentage: true, placement: .leading, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: state, showPercentage: false, placement: .leading, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: state, showPercentage: true, placement: .trailing, useStatusColors: true, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: state, showPercentage: true, placement: .leading, useStatusColors: false, isDarkMenuBar: true))
        #expect(base != StatusItemRenderKey(state: state, showPercentage: true, placement: .leading, useStatusColors: true, isDarkMenuBar: false))
    }
}
