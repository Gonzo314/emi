import Foundation

// A configuration reading is never evidence that a connection was filtered.
// Do not collect rules, per-app exceptions or connection logs as a proxy.
enum FirewallReview {
    enum State: String { case on = "On", off = "Off", unknown = "Unknown" }
    enum Reading: Equatable {
        case reported(Bool), unavailable, denied, timeout, malformed, conflict

        static func parse(_ output: Data, exit: Int32, clean: Bool) -> Self {
            guard clean, exit == 0 else { return .unavailable }
            guard !output.isEmpty, output.count <= 256, let text = String(data:output,encoding:.ascii) else { return .malformed }
            let line = text.trimmingCharacters(in:.whitespacesAndNewlines)
            switch line {
            case "Firewall is enabled. (State = 1)", "Firewall is enabled. (State = 2)",
                 "Firewall is enabled. (State = 2) Block all incoming connections.",
                 "Firewall is enabled. (State = 2) Block all incoming connections": return .reported(true)
            case "Firewall is disabled. (State = 0)": return .reported(false)
            default: return .malformed
            }
        }
    }

    struct Result {
        let state: State
        let access: String
        let detail: String
        let date: Date

        var body: String {
            [
                "Data access · " + access + "\n" + detail,
                "Filtering · No event data\nThis check reads a setting. It cannot tell if a connection was blocked or allowed.",
                "Verify on your Mac\nOpen System Settings → Network → Firewall. Then use Compare in EMI to check what you saw. EMI cannot change the switch."
            ].joined(separator:"\n\n")
        }
    }

    // A restricted process can get a successful exit and a plausible disabled
    // response even when it cannot talk to the service. Negative evidence
    // (including an empty rule list) cannot independently confirm Off.
    static func assess(_ reading: Reading, at stamp: Date, now: Date, comparedWith setting: Bool? = nil,
                       expired: Bool = false) -> Result {
        func answer(_ state: State, _ access: String, _ detail: String) -> Result {
            Result(state:state,access:access,detail:detail,date:stamp)
        }
        guard !expired, (0..<60).contains(now.timeIntervalSince(stamp)) else {
            return answer(.unknown,"Expired","This reading is out of date. Check again.")
        }
        switch reading {
        case .unavailable: return answer(.unknown,"Unavailable","The system check did not finish cleanly.")
        case .denied: return answer(.unknown,"Restricted","EMI could not read the firewall setting.")
        case .timeout: return answer(.unknown,"Timed out","The system check took too long. Try again.")
        case .malformed: return answer(.unknown,"Incomplete","EMI could not interpret the system response.")
        case .conflict: return answer(.unknown,"Conflicting","System readings disagree. Check again.")
        case .reported(let value):
            if let setting {
                guard setting == value else {
                    return answer(.unknown,"Conflicting","The system response differs from what you saw in Settings.")
                }
                return answer(value ? .on : .off,"Compared","A fresh reading matches what you reported from System Settings.")
            }
            if value { return answer(.on,"System reading","macOS reports the application firewall is enabled.") }
            return answer(.unknown,"Unconfirmed","A restricted check can look like a disabled firewall. Compare with System Settings.")
        }
    }
}
