#if os(macOS)
import AppKit
import SwiftUI

/// Native macOS 26 (Tahoe) battery menu bar popover layout with battery metrics,
/// Low Power Mode, Charge Limit / Optimized Charging, and always-visible Options.
struct BatteryMenuView: View {
    let batteryMonitor: BatteryMonitor
    let powerControls: PowerControlsManager
    let launchAtLogin: LaunchAtLoginManager

    @Binding var showPercentage: Bool
    @Binding var percentagePlacementRaw: String
    @Binding var useStatusColors: Bool

    @State private var hoveredRow: String?
    @State private var sliderChargeLimit: Double = 100
    @State private var isDraggingLimit = false

    var body: some View {
        BatteryMenuContent(
            state: batteryMonitor.state,
            showPercentage: $showPercentage,
            percentagePlacementRaw: $percentagePlacementRaw,
            useStatusColors: $useStatusColors,
            launchAtLoginEnabled: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            ),
            launchAtLoginStatusMessage: launchAtLogin.statusMessage,
            isUpdatingLowPowerMode: powerControls.isUpdatingLowPowerMode,
            isChargeLimitSupported: powerControls.isChargeLimitSupported,
            isOptimizedChargingSupported: powerControls.isOptimizedChargingSupported,
            availableChargeLimits: powerControls.availableChargeLimits,
            isOptimizedChargingEnabled: Binding(
                get: { powerControls.isOptimizedChargingEnabled },
                set: { powerControls.setOptimizedChargingEnabled($0) }
            ),
            sliderChargeLimit: $sliderChargeLimit,
            powerErrorMessage: powerControls.lastError,
            hoveredRow: $hoveredRow,
            onToggleLowPowerMode: { newValue in
                powerControls.setLowPowerMode(newValue) {
                    batteryMonitor.refresh()
                }
            },
            onChargeLimitEditingChanged: { editing in
                isDraggingLimit = editing
                if !editing {
                    powerControls.setChargeLimit(Int(sliderChargeLimit.rounded()))
                }
            },
            onOpenMenuBarSettings: { batteryMonitor.openMenuBarSettings() },
            onOpenBatterySettings: { batteryMonitor.openBatterySettings() },
            onQuit: { NSApplication.shared.terminate(nil) }
        )
        .onAppear {
            batteryMonitor.refresh()
            powerControls.refresh()
            launchAtLogin.refreshStatus()
            sliderChargeLimit = Double(powerControls.chargeLimit)
        }
        .onChange(of: powerControls.chargeLimit) { _, newValue in
            if !isDraggingLimit {
                sliderChargeLimit = Double(newValue)
            }
        }
    }
}

private struct BatteryMenuContent: View {
    @Environment(\.colorScheme) private var colorScheme

    let state: BatteryState
    @Binding var showPercentage: Bool
    @Binding var percentagePlacementRaw: String
    @Binding var useStatusColors: Bool
    @Binding var launchAtLoginEnabled: Bool
    let launchAtLoginStatusMessage: String?

    let isUpdatingLowPowerMode: Bool
    let isChargeLimitSupported: Bool
    let isOptimizedChargingSupported: Bool
    let availableChargeLimits: [Int]
    @Binding var isOptimizedChargingEnabled: Bool
    @Binding var sliderChargeLimit: Double
    let powerErrorMessage: String?

    @Binding var hoveredRow: String?

    let onToggleLowPowerMode: (Bool) -> Void
    let onChargeLimitEditingChanged: (Bool) -> Void
    let onOpenMenuBarSettings: () -> Void
    let onOpenBatterySettings: () -> Void
    let onQuit: () -> Void

    private var chargeLimitRange: ClosedRange<Double> {
        let minLimit = Double(availableChargeLimits.min() ?? 80)
        let maxLimit = Double(availableChargeLimits.max() ?? 100)
        return minLimit...max(maxLimit, minLimit + 5)
    }

    private var chargeLimitStep: Double {
        let sorted = availableChargeLimits.sorted()
        guard sorted.count >= 2 else { return 5 }
        return Double(max(sorted[1] - sorted[0], 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            menuDivider

            lowPowerSection
                .padding(.horizontal, 14)
                .padding(.vertical, 9)

            menuDivider

            optionsSection
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            menuDivider

            VStack(alignment: .leading, spacing: 1) {
                actionRow(id: "menubar-settings", title: "Menu Bar Settings…", action: onOpenMenuBarSettings)
                actionRow(id: "battery-settings", title: "Battery Settings…", action: onOpenBatterySettings)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)

            menuDivider

            actionRow(id: "quit", title: "Quit", shortcut: "⌘Q", action: onQuit)
                .keyboardShortcut("q", modifiers: .command)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
        }
        .frame(width: 276)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text("Battery")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)

                if state.hasBattery && state.isLowPowerMode {
                    lowPowerBadge
                }

                Spacer()

                if state.hasBattery {
                    Text("\(state.percentage)%")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if state.hasBattery {
                VStack(alignment: .leading, spacing: 2) {
                    if let current = state.currentCapacityMAh {
                        inlineDetailLine("Current Capacity: \(current.formatted()) mAh")
                    }

                    if let max = state.maxCapacityMAh {
                        inlineDetailLine("Maximum Capacity: \(max.formatted()) mAh")
                    }

                    if let design = state.designCapacityMAh {
                        inlineDetailLine("Design Capacity: \(design.formatted()) mAh")
                    }

                    inlineDetailLine("Power Source: \(state.powerSourceLabel)")
                }

                detailsCard
                    .padding(.top, 5)
            } else {
                inlineDetailLine("No Battery Detected")
                inlineDetailLine("Power Source: Power Adapter")
            }
        }
    }

    private func inlineDetailLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .regular))
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }

    private var lowPowerBadge: some View {
        Text("Low Power Mode")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.black.opacity(0.85))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.yellow, in: Capsule())
            .fixedSize()
    }

    private var detailsCard: some View {
        let timeMetric = state.timeMetric
        let hasLeftMetrics = state.healthPercent != nil || state.cycleCount != nil || state.adapterWatts != nil

        return HStack(spacing: 12) {
            if hasLeftMetrics {
                HStack(spacing: 14) {
                    if let health = state.healthPercent {
                        detailMetric(title: "Health", value: "\(health)%")
                    }
                    if let cycles = state.cycleCount {
                        detailMetric(title: "Cycles", value: "\(cycles)")
                    }
                    if let watts = state.adapterWatts {
                        detailMetric(title: "Adapter", value: "\(watts)W")
                    }
                }
            }

            Spacer(minLength: 0)

            if hasLeftMetrics {
                Divider()
                    .frame(height: 24)
            }

            detailMetric(title: timeMetric.title, value: timeMetric.value)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func detailMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption.weight(.medium))
                .monospacedDigit()
        }
    }

    private var lowPowerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Low Power Mode")
                    .font(.system(size: 12))
                if isUpdatingLowPowerMode {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                }
                Spacer()
                Toggle(
                    "Low Power Mode",
                    isOn: Binding(
                        get: { state.isLowPowerMode },
                        set: onToggleLowPowerMode
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(isUpdatingLowPowerMode)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let error = powerErrorMessage, !isChargeLimitSupported && !isOptimizedChargingSupported {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            settingsGroup("Display") {
                switchRow("Show Percentage", isOn: $showPercentage)

                if showPercentage {
                    HStack {
                        Text("Position")
                            .font(.system(size: 12))
                        Spacer()
                        Picker("Percentage Position", selection: $percentagePlacementRaw) {
                            ForEach(PercentagePlacement.allCases) { option in
                                Text(option.label).tag(option.rawValue)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.mini)
                        .fixedSize()
                    }
                }

                switchRow("Status Colors", isOn: $useStatusColors)
            }

            if isChargeLimitSupported || isOptimizedChargingSupported {
                settingsGroup("Charging") {
                    if isChargeLimitSupported {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Charge Limit")
                                    .font(.system(size: 12))
                                Spacer()
                                Text("\(Int(sliderChargeLimit.rounded()))%")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }

                            Slider(
                                value: $sliderChargeLimit,
                                in: chargeLimitRange,
                                step: chargeLimitStep,
                                onEditingChanged: onChargeLimitEditingChanged
                            )
                            .controlSize(.small)

                            HStack {
                                Text("\(Int(chargeLimitRange.lowerBound))%")
                                Spacer()
                                Text("\(Int(chargeLimitRange.upperBound))%")
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                        }
                    }

                    if isOptimizedChargingSupported {
                        switchRow("Optimized Battery Charging", isOn: $isOptimizedChargingEnabled)
                    }

                    if let error = powerErrorMessage {
                        Text(error)
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            settingsGroup("Startup") {
                switchRow("Launch at Login", isOn: $launchAtLoginEnabled)

                if let message = launchAtLoginStatusMessage {
                    Text(message)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.3)

            VStack(alignment: .leading, spacing: 7) {
                content()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 12)
    }

    private var hoverFillColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.12)
            : Color.black.opacity(0.08)
    }

    private func actionRow(
        id: String,
        title: String,
        shortcut: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredRow == id
        return Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary)

                Spacer()

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isHovered ? hoverFillColor : Color.clear,
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            updateHover(id: id, isHovering: isHovering)
        }
    }

    private func updateHover(id: String, isHovering: Bool) {
        if isHovering {
            hoveredRow = id
        } else if hoveredRow == id {
            hoveredRow = nil
        }
    }
}

#Preview("On Battery (Dark)") {
    BatteryMenuPreviewHost(
        state: BatteryState(
            percentage: 78,
            isCharging: false,
            isPluggedIn: false,
            timeToEmptyMinutes: 312,
            cycleCount: 64,
            healthPercent: 98,
            currentCapacityMAh: 3990,
            maxCapacityMAh: 5143,
            designCapacityMAh: 5263
        ),
        showChargingControls: true,
        initialHoverRow: "menubar-settings"
    )
    .preferredColorScheme(.dark)
}

#Preview("Charging + Low Power") {
    BatteryMenuPreviewHost(
        state: BatteryState(
            percentage: 48,
            isCharging: true,
            isPluggedIn: true,
            isLowPowerMode: true,
            timeToFullMinutes: 65,
            cycleCount: 112,
            healthPercent: 95,
            adapterWatts: 70,
            currentCapacityMAh: 2450,
            maxCapacityMAh: 5100,
            designCapacityMAh: 5263
        ),
        showChargingControls: true,
        initialHoverRow: "battery-settings"
    )
    .preferredColorScheme(.dark)
}

private struct BatteryMenuPreviewHost: View {
    let state: BatteryState
    let showChargingControls: Bool

    @State private var showPercentage = true
    @State private var placementRaw = PercentagePlacement.leading.rawValue
    @State private var useStatusColors = true
    @State private var launchAtLogin = false
    @State private var optimizedCharging = true
    @State private var chargeLimit: Double = 80
    @State private var hoveredRow: String?

    init(
        state: BatteryState,
        showChargingControls: Bool,
        initialHoverRow: String? = "menubar-settings"
    ) {
        self.state = state
        self.showChargingControls = showChargingControls
        self._hoveredRow = State(initialValue: initialHoverRow)
    }

    var body: some View {
        BatteryMenuContent(
            state: state,
            showPercentage: $showPercentage,
            percentagePlacementRaw: $placementRaw,
            useStatusColors: $useStatusColors,
            launchAtLoginEnabled: $launchAtLogin,
            launchAtLoginStatusMessage: nil,
            isUpdatingLowPowerMode: false,
            isChargeLimitSupported: showChargingControls,
            isOptimizedChargingSupported: showChargingControls,
            availableChargeLimits: [80, 85, 90, 95, 100],
            isOptimizedChargingEnabled: $optimizedCharging,
            sliderChargeLimit: $chargeLimit,
            powerErrorMessage: nil,
            hoveredRow: $hoveredRow,
            onToggleLowPowerMode: { _ in },
            onChargeLimitEditingChanged: { _ in },
            onOpenMenuBarSettings: {},
            onOpenBatterySettings: {},
            onQuit: {}
        )
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .padding(16)
    }
}
#endif
