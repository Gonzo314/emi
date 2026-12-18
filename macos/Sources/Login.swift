// Only the Settings screen receives this interface. The application never stores
// a parallel "enabled" preference or attempts to repair a system decision.
enum LoginStatus: CaseIterable {
    case off, enabled, approval, missing, unknown

    var title: String {
        switch self {
        case .off: return "Off"
        case .enabled: return "On"
        case .approval: return "Off · Needs approval"
        case .missing: return "Item not found"
        case .unknown: return "Status unknown"
        }
    }
    var explanation: String {
        switch self {
        case .off: return "Start quietly in the menu bar."
        case .enabled: return "macOS allows a quiet start at login."
        case .approval: return "Review in Login Items or remove the request."
        case .missing, .unknown: return "Check this copy of EMI in Login Items."
        }
    }
}

struct LoginControl {
    var read: () -> LoginStatus = { .unknown }
    var change: (Bool) throws -> Void = { _ in }
    var openSettings: () -> Void = {}

    struct Result {
        let status: LoginStatus
        let message: String?
    }

    // Act once, only on the exact state the user saw. Never re-register on
    // denial. A pending request can be removed via a separate explicit action.
    func apply(_ enabled: Bool, from displayed: LoginStatus) -> Result {
        let before = read()
        guard before == displayed,
              enabled ? before == .off : (before == .enabled || before == .approval)
        else { return Result(status:before,message:nil) }
        var failed = false
        do { try change(enabled) } catch { failed = true }
        let actual = read()
        let confirmed = actual == (enabled ? .enabled : .off)
        let pending = enabled && actual == .approval
        let message = failed && !pending ? "Change failed. Check Login Items." :
            (!confirmed && !pending ? "Change unconfirmed. Check Login Items." : nil)
        return Result(status:actual,message:message)
    }
}
