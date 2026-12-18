import ServiceManagement

extension LoginControl {
    static let system = LoginControl(read: {
        switch SMAppService.mainApp.status {
        case .notRegistered: return .off
        case .enabled: return .enabled
        case .requiresApproval: return .approval
        case .notFound: return .missing
        @unknown default: return .unknown
        }
    }, change: { enabled in
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }, openSettings: {
        SMAppService.openSystemSettingsLoginItems()
    })
}
