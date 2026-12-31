#if os(macOS)
import SwiftUI

/// Native macOS 26 (Tahoe) battery menu bar popover layout with battery metrics,
/// capacity breakdown, Low Power Mode, Charge Limit / Optimized Charging, and Options.
struct BatteryMenuView: View {
    let batteryMonitor: BatteryMonitor
    let powerControls: PowerControlsManager
    let launchAtLogin: LaunchAtLoginManager

    @Binding var showPercentage: Bool
    @Binding var percentagePlacementRaw: String
    @Binding var useStatusColors: Bool

    @State private var hoveredRow: String?
    @State private var showAdvancedSettings = false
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
            chargingUnavailableMessage: powerControls.chargingUnavailableMessage,
            hoveredRow: $hoveredRow,
            showAdvancedSettings: $showAdvancedSettings,
            onToggleLowPowerMode: { newValue in
                powerControls.setLowPowerMode(
                    newValue,
                    hasBattery: batteryMonitor.state.hasBattery,
                    isPluggedIn: batteryMonitor.state.isPluggedIn
                ) {
                    batteryMonitor.refresh()
                }
            },
            onChargeLimitEditingChanged: { editing in
                isDraggingLimit = editing
                if !editing {
                    if !powerControls.setChargeLimit(Int(sliderChargeLimit.rounded())) {
                        sliderChargeLimit = Double(powerControls.chargeLimit)
                    }
                }
            },
            onOpenBatterySettings: { batteryMonitor.openBatterySettings() }
        )
        .onAppear {
            batteryMonitor.refresh()
            powerControls.clearError()
            powerControls.refresh()
            launchAtLogin.refreshStatus()
            sliderChargeLimit = Double(powerControls.chargeLimit)
        }
        .onDisappear {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                showAdvancedSettings = false
            }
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
    let chargingUnavailableMessage: String?

    @Binding var hoveredRow: String?
    @Binding var showAdvancedSettings: Bool

    let onToggleLowPowerMode: (Bool) -> Void
    let onChargeLimitEditingChanged: (Bool) -> Void
    let onOpenBatterySettings: () -> Void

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

    private var hoverFillColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.12)
            : Color.black.opacity(0.08)
    }

    private let hoverShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            menuDivider

            lowPowerSection
                .padding(.horizontal, 6)
                .padding(.vertical, 5)

            if showAdvancedSettings {
                VStack(alignment: .leading, spacing: 0) {
                    if isChargeLimitSupported || isOptimizedChargingSupported {
                        menuDivider

                        chargingSection
                            .padding(.horizontal, 6)
                            .padding(.vertical, 6)
                    }

                    menuDivider

                    displaySection
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)

                    menuDivider

                    startupSection
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                }
            }
        }
        .padding(.bottom, 3)
        .frame(width: 292, alignment: .top)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    Text("BatteryBack")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if state.hasBattery && state.isLowPowerMode {
                        lowPowerBadge
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    headerIconButton(
                        id: "battery-settings",
                        systemImage: "battery.100percent.circle.fill",
                        helpText: "Battery Settings",
                        isActive: false,
                        action: onOpenBatterySettings
                    )
                    headerIconButton(
                        id: "advanced-settings",
                        systemImage: showAdvancedSettings ? "gearshape.fill" : "gearshape",
                        helpText: "Advanced Settings",
                        isActive: showAdvancedSettings
                    ) {
                        showAdvancedSettings.toggle()
                    }
                }
            }

            if state.hasBattery {
                VStack(alignment: .leading, spacing: 2) {
                    inlineDetailLine("Battery Level: \(state.percentage)%")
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

    private func headerIconButton(
        id: String,
        systemImage: String,
        helpText: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredRow == id
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isActive || isHovered ? .primary : .secondary)
                .frame(width: 24, height: 22)
                .background(
                    isHovered
                        ? hoverFillColor
                        : (isActive ? hoverFillColor.opacity(0.75) : Color.clear),
                    in: shape
                )
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(helpText)
        .onHover { isHovering in
            updateHover(id: id, isHovering: isHovering)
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
        let hasCapacityMetrics = state.currentCapacityMAh != nil
            || state.maxCapacityMAh != nil
            || state.designCapacityMAh != nil

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 12) {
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

            if hasCapacityMetrics {
                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 3) {
                    if let current = state.currentCapacityMAh {
                        capacityRow(label: "Current Capacity", value: "\(current.formatted()) mAh")
                    }
                    if let max = state.maxCapacityMAh {
                        capacityRow(label: "Maximum Capacity", value: "\(max.formatted()) mAh")
                    }
                    if let design = state.designCapacityMAh {
                        capacityRow(label: "Design Capacity", value: "\(design.formatted()) mAh")
                    }
                }
            }
        }
        .padding(.vertical, 7)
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

    private func capacityRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .monospacedDigit()
        }
    }

    private var lowPowerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            hoverableRow(id: "low-power") {
                HStack(spacing: 6) {
                    Text("Low Power Mode")
                        .font(.system(size: 13))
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
            }

            if let error = powerErrorMessage,
               !showAdvancedSettings || (!isChargeLimitSupported && !isOptimizedChargingSupported) {
                errorNote(error)
            }

            if let message = chargingUnavailableMessage {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 1) {
            sectionTitle("Display")

            switchRow(id: "show-percentage", title: "Show Percentage", isOn: $showPercentage)

            hoverableRow(id: "position", isEnabled: showPercentage) {
                HStack {
                    Text("Position")
                        .font(.system(size: 13))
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
            .disabled(!showPercentage)
            .opacity(showPercentage ? 1.0 : 0.45)

            switchRow(id: "status-colors", title: "Status Colors", isOn: $useStatusColors)
        }
    }

    private var chargingSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            sectionTitle("Charging")

            if isChargeLimitSupported {
                hoverableRow(id: "charge-limit", verticalPadding: 6) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Charge Limit")
                                .font(.system(size: 13))
                            Spacer()
                            Text("\(Int(sliderChargeLimit.rounded()))%")
                                .font(.system(size: 12.5, weight: .medium))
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
            }

            if isOptimizedChargingSupported {
                switchRow(
                    id: "optimized-charging",
                    title: "Optimized Battery Charging",
                    isOn: $isOptimizedChargingEnabled
                )
            }

            if let error = powerErrorMessage {
                errorNote(error)
            }
        }
    }

    private var startupSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            switchRow(id: "launch-at-login", title: "Launch at Login", isOn: $launchAtLoginEnabled)

            if let message = launchAtLoginStatusMessage {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 3)
    }

    private func errorNote(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 10.5))
            .foregroundStyle(.red)
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func switchRow(id: String, title: String, isOn: Binding<Bool>) -> some View {
        hoverableRow(id: id) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                Spacer()
                Toggle(title, isOn: isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
        }
    }

    private func hoverableRow<Content: View>(
        id: String,
        verticalPadding: CGFloat = 5,
        isEnabled: Bool = true,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isHovered = isEnabled && hoveredRow == id
        return content()
            .padding(.horizontal, 8)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered ? hoverFillColor : Color.clear, in: hoverShape)
            .contentShape(hoverShape)
            .onHover { isHovering in
                updateHover(id: id, isHovering: isEnabled && isHovering)
            }
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 12)
    }

    private func updateHover(id: String, isHovering: Bool) {
        if isHovering {
            hoveredRow = id
        } else if hoveredRow == id {
            hoveredRow = nil
        }
    }
}

#Preview("On Battery (Collapsed)") {
    BatteryMenuPreviewHost(
        state: BatteryState(
            percentage: 78,
            isCharging: false,
            isPluggedIn: false,
            timeToEmptyMinutes: 312,
            cycleCount: 64,
            healthPercent: 96,
            currentCapacityMAh: 3990,
            maxCapacityMAh: 5143,
            designCapacityMAh: 5263
        ),
        showChargingControls: true,
        initialShowAdvanced: false,
        initialHoverRow: "battery-settings"
    )
    .preferredColorScheme(.dark)
}

#Preview("Charging + Advanced (Dark)") {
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
        initialShowAdvanced: true,
        initialHoverRow: "show-percentage"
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
    @State private var showAdvancedSettings: Bool

    init(
        state: BatteryState,
        showChargingControls: Bool,
        initialShowAdvanced: Bool = false,
        initialHoverRow: String? = "show-percentage"
    ) {
        self.state = state
        self.showChargingControls = showChargingControls
        self._showAdvancedSettings = State(initialValue: initialShowAdvanced)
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
            chargingUnavailableMessage: nil,
            hoveredRow: $hoveredRow,
            showAdvancedSettings: $showAdvancedSettings,
            onToggleLowPowerMode: { _ in },
            onChargeLimitEditingChanged: { _ in },
            onOpenBatterySettings: {}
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
