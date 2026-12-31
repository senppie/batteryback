#if os(macOS)
import Foundation
import Observation
import ServiceManagement

@Observable
@MainActor
final class LaunchAtLoginManager {
    private(set) var isEnabled: Bool = false
    private(set) var statusMessage: String?

    init() {
        refreshStatus()
    }

    func refreshStatus() {
        switch SMAppService.mainApp.status {
        case .enabled:
            isEnabled = true
            statusMessage = nil
        case .requiresApproval:
            isEnabled = false
            statusMessage = "Approve in System Settings › Login Items"
        case .notRegistered, .notFound:
            isEnabled = false
            statusMessage = nil
        @unknown default:
            isEnabled = false
            statusMessage = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshStatus()
        } catch {
            refreshStatus()
            if SMAppService.mainApp.status != .requiresApproval {
                statusMessage = "Could not update Login Items"
            }
        }
    }
}
#endif
