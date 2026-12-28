#if os(macOS)
import AppKit
import SwiftUI

/// Native macOS 26 (Tahoe) battery menu bar popover layout.
struct BatteryMenuView: View {
    let batteryMonitor: BatteryMonitor
    let launchAtLogin: LaunchAtLoginManager

    @Binding var showPercentage: Bool
    @Binding var useStatusColors: Bool

    @State private var hoveredRow: String?

    var body: some View {
        BatteryMenuContent(
            state: batteryMonitor.state,
            showPercentage: $showPercentage,
            useStatusColors: $useStatusColors,
            launchAtLoginEnabled: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            ),
            launchAtLoginStatusMessage: launchAtLogin.statusMessage,
            hoveredRow: $hoveredRow,
            onOpenMenuBarSettings: { batteryMonitor.openMenuBarSettings() },
            onOpenBatterySettings: { batteryMonitor.openBatterySettings() },
            onQuit: { NSApplication.shared.terminate(nil) }
        )
        .onAppear {
            batteryMonitor.refresh()
            launchAtLogin.refreshStatus()
        }
    }
}

private struct BatteryMenuContent: View {
    let state: BatteryState
    @Binding var showPercentage: Bool
    @Binding var useStatusColors: Bool
    @Binding var launchAtLoginEnabled: Bool
    let launchAtLoginStatusMessage: String?
    @Binding var hoveredRow: String?

    let onOpenMenuBarSettings: () -> Void
    let onOpenBatterySettings: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            menuDivider

            optionsSection
                .padding(.horizontal, 6)
                .padding(.vertical, 6)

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
        .frame(width: 262)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Battery")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)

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
                    Text("Power Source: \(state.powerSourceLabel)")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(.secondary)

                    if let timeStatus = state.timeStatusDescription {
                        Text(timeStatus)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if state.isLowPowerMode {
                        Text("Low Power Mode")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.85))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.yellow, in: Capsule())
                            .padding(.top, 3)
                    }
                }
            } else {
                Text("No Battery Detected")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(.secondary)
                Text("Power Source: Power Adapter")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Options")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .padding(.bottom, 4)

            toggleRow(id: "show-percentage", title: "Show Percentage", isOn: $showPercentage)
            toggleRow(id: "status-colors", title: "Status Colors", isOn: $useStatusColors)
            toggleRow(id: "launch-at-login", title: "Launch at Login", isOn: $launchAtLoginEnabled)

            if let message = launchAtLoginStatusMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 3)
                    .padding(.bottom, 2)
            }
        }
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 12)
    }

    private func toggleRow(id: String, title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary)

                Spacer()

                Image(systemName: "checkmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .opacity(isOn.wrappedValue ? 1 : 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                hoveredRow == id ? Color.primary.opacity(0.10) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? [.isSelected] : [])
        .onHover { isHovering in
            updateHover(id: id, isHovering: isHovering)
        }
    }

    private func actionRow(
        id: String,
        title: String,
        shortcut: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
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
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                hoveredRow == id ? Color.primary.opacity(0.10) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
            percentage: 74,
            isCharging: false,
            isPluggedIn: false,
            timeToEmptyMinutes: 252
        )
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
            timeToFullMinutes: 65
        )
    )
    .preferredColorScheme(.dark)
}

private struct BatteryMenuPreviewHost: View {
    let state: BatteryState
    @State private var showPercentage = true
    @State private var useStatusColors = true
    @State private var launchAtLogin = false
    @State private var hoveredRow: String? = "battery-settings"

    var body: some View {
        BatteryMenuContent(
            state: state,
            showPercentage: $showPercentage,
            useStatusColors: $useStatusColors,
            launchAtLoginEnabled: $launchAtLogin,
            launchAtLoginStatusMessage: nil,
            hoveredRow: $hoveredRow,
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
