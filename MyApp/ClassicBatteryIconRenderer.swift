#if os(macOS)
import AppKit
import SwiftUI

/// Renders the classic macOS 26 (Tahoe) rectangular menu bar battery icon,
/// optionally paired with the percentage text placed beside it.
enum ClassicBatteryIconRenderer {
    private static let bodyWidth: CGFloat = 23.0
    private static let bodyHeight: CGFloat = 11.5
    private static let terminalGap: CGFloat = 1.0
    private static let terminalWidth: CGFloat = 1.6
    private static let terminalHeight: CGFloat = 4.2
    private static let iconWidth: CGFloat = bodyWidth + terminalGap + terminalWidth
    private static let canvasHeight: CGFloat = 18.0
    private static let textSpacing: CGFloat = 4.5
    private static let strokeWidth: CGFloat = 1.05
    private static let bodyCornerRadius: CGFloat = 2.8
    private static let fillInset: CGFloat = 2.0
    private static let fillCornerRadius: CGFloat = 1.35

    static func renderMenuBarImage(
        for state: BatteryState,
        showPercentage: Bool,
        useStatusColors: Bool,
        isDarkMenuBar: Bool
    ) -> NSImage {
        let shouldShowText = showPercentage && state.hasBattery
        let fillTint = statusFillColor(for: state, useStatusColors: useStatusColors)
        let usesCustomColor = fillTint != nil

        let textColor: NSColor = usesCustomColor
            ? (isDarkMenuBar ? NSColor.white.withAlphaComponent(0.88) : NSColor.black.withAlphaComponent(0.88))
            : .black

        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular),
            .foregroundColor: textColor
        ]

        let percentageString = shouldShowText ? "\(state.percentage)%" : ""
        let textSize = shouldShowText
            ? (percentageString as NSString).size(withAttributes: textAttributes)
            : .zero

        let totalWidth = ceil(
            (shouldShowText ? textSize.width + textSpacing : 0) + iconWidth + 1.0
        )
        let size = NSSize(width: totalWidth, height: canvasHeight)

        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }

            let baseColor: NSColor = usesCustomColor
                ? (isDarkMenuBar ? NSColor.white.withAlphaComponent(0.88) : NSColor.black.withAlphaComponent(0.88))
                : .black

            // Draw percentage beside the icon (classic macOS 26 Tahoe placement).
            var batteryOriginX: CGFloat = 0.5
            if shouldShowText {
                let textY = (canvasHeight - textSize.height) / 2.0 + 0.5
                (percentageString as NSString).draw(
                    at: NSPoint(x: 0.5, y: textY),
                    withAttributes: textAttributes
                )
                batteryOriginX = 0.5 + textSize.width + textSpacing
            }

            let bodyY = (canvasHeight - bodyHeight) / 2.0
            let bodyRect = NSRect(x: batteryOriginX, y: bodyY, width: bodyWidth, height: bodyHeight)

            // Outer rounded rectangular battery shell (subtle translucency mirrors Tahoe).
            let outlineRect = bodyRect.insetBy(dx: strokeWidth / 2.0, dy: strokeWidth / 2.0)
            let outlinePath = NSBezierPath(
                roundedRect: outlineRect,
                xRadius: bodyCornerRadius,
                yRadius: bodyCornerRadius
            )
            outlinePath.lineWidth = strokeWidth
            baseColor.withAlphaComponent(usesCustomColor ? 0.55 : 0.45).setStroke()
            outlinePath.stroke()

            // Right-side battery terminal cap.
            let terminalRect = NSRect(
                x: bodyRect.maxX + terminalGap,
                y: (canvasHeight - terminalHeight) / 2.0,
                width: terminalWidth,
                height: terminalHeight
            )
            let terminalPath = NSBezierPath(
                roundedRect: terminalRect,
                xRadius: terminalWidth / 2.0,
                yRadius: terminalWidth / 2.0
            )
            baseColor.withAlphaComponent(usesCustomColor ? 0.55 : 0.45).setFill()
            terminalPath.fill()

            // Inner charge fill bar.
            if state.hasBattery && state.percentage > 0 {
                let maxFillRect = bodyRect.insetBy(dx: fillInset, dy: fillInset)
                let fraction = CGFloat(min(max(state.percentage, 0), 100)) / 100.0
                let rawFillWidth = maxFillRect.width * fraction
                let clampedFillWidth = max(min(rawFillWidth, maxFillRect.width), 1.8)
                let fillRect = NSRect(
                    x: maxFillRect.minX,
                    y: maxFillRect.minY,
                    width: clampedFillWidth,
                    height: maxFillRect.height
                )
                let fillPath = NSBezierPath(
                    roundedRect: fillRect,
                    xRadius: fillCornerRadius,
                    yRadius: fillCornerRadius
                )
                (fillTint ?? baseColor).setFill()
                fillPath.fill()
            }

            // Overlay charging bolt or plugged-in indicator centered inside the battery.
            if state.hasBattery && (state.isCharging || state.isPluggedIn) {
                let overlayPath = state.isCharging
                    ? chargingBoltPath(in: bodyRect)
                    : powerPlugPath(in: bodyRect)

                context.saveGState()
                context.setBlendMode(.clear)
                overlayPath.lineWidth = 2.0
                overlayPath.lineJoinStyle = .round
                NSColor.black.setStroke()
                overlayPath.stroke()
                context.restoreGState()

                baseColor.setFill()
                overlayPath.fill()
            }

            return true
        }

        image.isTemplate = !usesCustomColor
        return image
    }

    private static func statusFillColor(for state: BatteryState, useStatusColors: Bool) -> NSColor? {
        guard useStatusColors, state.hasBattery else {
            return nil
        }
        if state.isLowPowerMode {
            return NSColor.systemYellow
        }
        if state.isLowBattery {
            return NSColor.systemRed
        }
        return nil
    }

    private static func chargingBoltPath(in rect: NSRect) -> NSBezierPath {
        let cx = rect.midX
        let cy = rect.midY
        let path = NSBezierPath()
        // Classic compact Tahoe lightning bolt centered in the battery shell.
        path.move(to: NSPoint(x: cx + 1.1, y: cy + 5.1))
        path.line(to: NSPoint(x: cx - 2.9, y: cy - 0.5))
        path.line(to: NSPoint(x: cx - 0.1, y: cy - 0.5))
        path.line(to: NSPoint(x: cx - 1.1, y: cy - 5.1))
        path.line(to: NSPoint(x: cx + 2.9, y: cy + 0.5))
        path.line(to: NSPoint(x: cx + 0.1, y: cy + 0.5))
        path.close()
        return path
    }

    private static func powerPlugPath(in rect: NSRect) -> NSBezierPath {
        let cx = rect.midX
        let cy = rect.midY
        let path = NSBezierPath()

        // Plug body
        let body = NSRect(x: cx - 2.2, y: cy - 1.6, width: 4.4, height: 4.0)
        path.appendRoundedRect(body, xRadius: 1.0, yRadius: 1.0)

        // Two top prongs
        path.appendRect(NSRect(x: cx - 1.4, y: cy + 2.3, width: 0.9, height: 2.0))
        path.appendRect(NSRect(x: cx + 0.5, y: cy + 2.3, width: 0.9, height: 2.0))

        // Short bottom stem
        path.appendRect(NSRect(x: cx - 0.5, y: cy - 4.0, width: 1.0, height: 2.5))

        return path
    }
}

struct BatteryMenuBarLabel: View {
    @Environment(\.colorScheme) private var colorScheme

    let state: BatteryState
    let showPercentage: Bool
    let useStatusColors: Bool

    var body: some View {
        Image(
            nsImage: ClassicBatteryIconRenderer.renderMenuBarImage(
                for: state,
                showPercentage: showPercentage,
                useStatusColors: useStatusColors,
                isDarkMenuBar: colorScheme == .dark
            )
        )
        .accessibilityLabel(state.accessibilitySummary)
    }
}

#Preview("Battery States") {
    VStack(alignment: .leading, spacing: 14) {
        previewRow("Full (100%)", BatteryState(percentage: 100))
        previewRow("Normal (72%)", BatteryState(percentage: 72))
        previewRow("Low Battery (15%)", BatteryState(percentage: 15))
        previewRow("Charging (48%)", BatteryState(percentage: 48, isCharging: true, isPluggedIn: true))
        previewRow("Low Power (55%)", BatteryState(percentage: 55, isLowPowerMode: true))
        previewRow("Plugged In (100%)", BatteryState(percentage: 100, isPluggedIn: true, isCharged: true))
        previewRow("Icon Only (72%)", BatteryState(percentage: 72), showPercentage: false)
    }
    .padding(20)
}

private func previewRow(_ title: String, _ state: BatteryState, showPercentage: Bool = true) -> some View {
    HStack {
        Text(title)
            .frame(width: 150, alignment: .leading)
        BatteryMenuBarLabel(
            state: state,
            showPercentage: showPercentage,
            useStatusColors: true
        )
    }
}
#endif
