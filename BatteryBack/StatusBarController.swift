#if os(macOS)
import AppKit
import Observation
import SwiftUI

/// Observable wrapper around UserDefaults for menu bar display preferences.
@Observable
@MainActor
final class BatterySettings {
    @ObservationIgnored
    private let defaults: UserDefaults

    var showPercentage: Bool {
        didSet { defaults.set(showPercentage, forKey: Keys.showPercentage) }
    }

    var percentagePlacementRaw: String {
        didSet { defaults.set(percentagePlacementRaw, forKey: Keys.percentagePlacement) }
    }

    var useStatusColors: Bool {
        didSet { defaults.set(useStatusColors, forKey: Keys.useStatusColors) }
    }

    var placement: PercentagePlacement {
        PercentagePlacement(rawValue: percentagePlacementRaw) ?? .leading
    }

    private enum Keys {
        static let showPercentage = "showPercentage"
        static let percentagePlacement = "percentagePlacement"
        static let useStatusColors = "useStatusColors"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.showPercentage = defaults.object(forKey: Keys.showPercentage) as? Bool ?? true
        self.percentagePlacementRaw = defaults.string(forKey: Keys.percentagePlacement)
            ?? PercentagePlacement.leading.rawValue
        self.useStatusColors = defaults.object(forKey: Keys.useStatusColors) as? Bool ?? true
    }
}

/// Captures only the inputs that affect the rendered menu bar icon so unchanged
/// appearance notifications or popover-only telemetry ticks don't force a redraw.
struct StatusItemRenderKey: Equatable {
    let hasBattery: Bool
    let percentage: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let isLowPowerMode: Bool
    let showPercentage: Bool
    let placement: PercentagePlacement
    let useStatusColors: Bool
    let isDarkMenuBar: Bool

    init(
        state: BatteryState,
        showPercentage: Bool,
        placement: PercentagePlacement,
        useStatusColors: Bool,
        isDarkMenuBar: Bool
    ) {
        self.hasBattery = state.hasBattery
        self.percentage = state.percentage
        self.isCharging = state.isCharging
        self.isPluggedIn = state.isPluggedIn
        self.isLowPowerMode = state.isLowPowerMode
        self.showPercentage = showPercentage
        self.placement = placement
        self.useStatusColors = useStatusColors
        self.isDarkMenuBar = isDarkMenuBar
    }
}

/// Manages the menu bar NSStatusItem, left-click popover, right-click context menu,
/// and the About window without relying on SwiftUI MenuBarExtra.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let batteryMonitor = BatteryMonitor()
    private let powerControls = PowerControlsManager()
    private let launchAtLogin = LaunchAtLoginManager()
    private let settings = BatterySettings()

    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let contextMenu = NSMenu()
    private var aboutWindow: NSWindow?
    private var appearanceObservation: NSKeyValueObservation?
    private weak var observedStatusItemWindow: NSWindow?
    private var lastRenderKey: StatusItemRenderKey?
    private var lastAccessibilitySummary: String?

    override init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureStatusItem()
        configurePopover()
        configureContextMenu()
        observeStatusBarState()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // Keep the popover centered on the full status bar button when it resizes or slides
        // horizontally in the menu bar (for example, when toggling Show Percentage while open).
        button.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStatusItemPositionChange(_:)),
            name: NSView.frameDidChangeNotification,
            object: button
        )
        observeStatusItemWindowIfNeeded()

        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.updateStatusItemImage()
            }
        }
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true

        let rootView = BatteryMenuView(
            batteryMonitor: batteryMonitor,
            powerControls: powerControls,
            launchAtLogin: launchAtLogin,
            showPercentage: Binding(
                get: { [settings] in settings.showPercentage },
                set: { [settings] in settings.showPercentage = $0 }
            ),
            percentagePlacementRaw: Binding(
                get: { [settings] in settings.percentagePlacementRaw },
                set: { [settings] in settings.percentagePlacementRaw = $0 }
            ),
            useStatusColors: Binding(
                get: { [settings] in settings.useStatusColors },
                set: { [settings] in settings.useStatusColors = $0 }
            )
        )

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController
    }

    private func configureContextMenu() {
        contextMenu.delegate = self

        let aboutItem = NSMenuItem(
            title: "About",
            action: #selector(showAboutWindow),
            keyEquivalent: ""
        )
        aboutItem.target = self
        contextMenu.addItem(aboutItem)

        let quitItem = NSMenuItem(
            title: "Quit",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        contextMenu.addItem(quitItem)
    }

    private func observeStatusBarState() {
        withObservationTracking {
            updateStatusItemImage()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeStatusBarState()
            }
        }
    }

    private func updateStatusItemImage() {
        guard let button = statusItem.button else { return }
        let isDarkMenuBar = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let state = batteryMonitor.state
        let showPercentage = settings.showPercentage
        let placement = settings.placement
        let useStatusColors = settings.useStatusColors

        let renderKey = StatusItemRenderKey(
            state: state,
            showPercentage: showPercentage,
            placement: placement,
            useStatusColors: useStatusColors,
            isDarkMenuBar: isDarkMenuBar
        )

        // Skip re-rendering and reassigning button.image when nothing visible changed.
        // Reassigning button.image on repeated effectiveAppearance notifications triggers
        // an AppKit layout/replicant redraw loop (~95% CPU on macOS 27).
        if renderKey != lastRenderKey {
            lastRenderKey = renderKey
            button.image = ClassicBatteryIconRenderer.renderMenuBarImage(
                for: state,
                showPercentage: showPercentage,
                placement: placement,
                useStatusColors: useStatusColors,
                isDarkMenuBar: isDarkMenuBar
            )
        }

        let accessibilitySummary = state.accessibilitySummary
        if accessibilitySummary != lastAccessibilitySummary {
            lastAccessibilitySummary = accessibilitySummary
            button.setAccessibilityLabel(accessibilitySummary)
        }
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            if popover.isShown {
                popover.performClose(sender)
            }
            // Temporarily attach the menu so AppKit presents it cleanly under the icon,
            // then clear it in menuDidClose(_:) so left-click returns to toggling the popover.
            statusItem.menu = contextMenu
            sender.performClick(nil)
            return
        }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            observeStatusItemWindowIfNeeded()
            batteryMonitor.refresh()
            powerControls.clearError()
            powerControls.refresh()
            launchAtLogin.refreshStatus()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func observeStatusItemWindowIfNeeded() {
        let currentWindow = statusItem.button?.window
        guard currentWindow !== observedStatusItemWindow else { return }

        if let previousWindow = observedStatusItemWindow {
            NotificationCenter.default.removeObserver(
                self,
                name: NSWindow.didMoveNotification,
                object: previousWindow
            )
            NotificationCenter.default.removeObserver(
                self,
                name: NSWindow.didResizeNotification,
                object: previousWindow
            )
        }

        observedStatusItemWindow = currentWindow
        guard let window = currentWindow else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStatusItemPositionChange(_:)),
            name: NSWindow.didMoveNotification,
            object: window
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStatusItemPositionChange(_:)),
            name: NSWindow.didResizeNotification,
            object: window
        )
    }

    @objc private func handleStatusItemPositionChange(_ notification: Notification) {
        guard popover.isShown, let button = statusItem.button, !button.bounds.isEmpty else { return }
        // Assign positioningRect even when bounds itself is unchanged: when NSStatusBar slides
        // the status item window horizontally after resizing, NSPopover does not always follow
        // until positioningRect is written again.
        popover.positioningRect = button.bounds
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === contextMenu {
            statusItem.menu = nil
        }
    }

    @objc private func showAboutWindow() {
        if aboutWindow == nil {
            let hostingController = NSHostingController(rootView: AboutView())
            hostingController.sizingOptions = .preferredContentSize

            let window = NSWindow(contentViewController: hostingController)
            window.title = "About"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            aboutWindow = window
        }

        // Wait one main-actor turn so the status bar context menu finishes dismissing
        // before activating and ordering the About window in front of other apps.
        Task { @MainActor [weak self] in
            guard let aboutWindow = self?.aboutWindow else { return }
            NSApp.activate()
            aboutWindow.orderFrontRegardless()
            aboutWindow.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBarController = StatusBarController()
    }
}
#endif
