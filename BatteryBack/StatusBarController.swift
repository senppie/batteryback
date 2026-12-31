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

/// Transparent, hit-test-ignored view pinned to the trailing edge of the status bar button
/// so the popover anchor stays fixed horizontally when the percentage label toggles visibility.
private final class PassthroughAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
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
    private let popoverAnchorView = PassthroughAnchorView()
    private let popover = NSPopover()
    private let contextMenu = NSMenu()
    private var aboutWindow: NSWindow?
    private var appearanceObservation: NSKeyValueObservation?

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

        popoverAnchorView.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(popoverAnchorView)
        NSLayoutConstraint.activate([
            popoverAnchorView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            popoverAnchorView.topAnchor.constraint(equalTo: button.topAnchor),
            popoverAnchorView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            popoverAnchorView.widthAnchor.constraint(equalToConstant: 26)
        ])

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
        let image = ClassicBatteryIconRenderer.renderMenuBarImage(
            for: state,
            showPercentage: settings.showPercentage,
            placement: settings.placement,
            useStatusColors: settings.useStatusColors,
            isDarkMenuBar: isDarkMenuBar
        )
        button.image = image
        button.setAccessibilityLabel(state.accessibilitySummary)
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
            batteryMonitor.refresh()
            powerControls.clearError()
            powerControls.refresh()
            launchAtLogin.refreshStatus()
            popover.show(relativeTo: popoverAnchorView.bounds, of: popoverAnchorView, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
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
