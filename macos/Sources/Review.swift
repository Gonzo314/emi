import Foundation

// These are display choices. Turning a tool on never initiates a process scan.
enum Tool: String, CaseIterable {
    case resources = "Resources", network = "Network", privacy = "Privacy", links = "Check link"
    var description: String {
        switch self {
        case .resources: return "CPU, memory and energy by process"
        case .network: return "TCP connections and listening apps"
        case .privacy: return "Audio activity and app permissions"
        case .links: return "Inspect an address without opening it"
        }
    }
    var symbol: String {
        switch self {
        case .resources: return "cpu"
        case .network: return "network"
        case .privacy: return "hand.raised"
        case .links: return "link"
        }
    }
}

struct Choices {
    var hidden = Set<Tool>()
    func shows(_ tool: Tool) -> Bool { !hidden.contains(tool) }
    var summary: String {
        let active = Tool.allCases.filter(shows).map(\.rawValue)
        return active.isEmpty ? "All optional tools are off." : "Available on request · " + active.joined(separator: ", ")
    }
}
enum ReviewPage: Equatable {
    case overview, audit, tool(Tool), memory, about, settings, loginHelp, save, forget
    var title: String {
        switch self {
        case .overview: return "Mac check"
        case .audit: return "Local report"
        case .tool(let tool): return tool.rawValue
        case .settings: return "Settings"
        case .loginHelp: return "Open at Login"
        case .memory: return "Mac memory"
        case .about: return "About my activity"
        case .save: return "Save this state?"
        case .forget: return "Forget this Mac?"
        }
    }
}
struct ReviewResult {
    var title: String
    var subtitle: String
    var body: String
    var saved = false
    init(_ title: String, _ subtitle: String, _ body: String, saved: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.saved = saved
    }
}

// One point-in-time audit. It never advances the watcher's confirmation timers.
enum LocalAudit {
    static func report(_ snap: Snapshot, session: Session, reference: (summary: String, changed: Bool, available: Bool)?, now: Date) -> ReviewResult {
        let n = snap.readable
        let stamp = DateFormatter.localizedString(from: now, dateStyle: .none, timeStyle: .medium)
        let flags = snap.tables.dropFirst().compactMap { $0 }.reduce(0) { count, table in
            count + table.values.filter { $0.mode & 0o170002 == 0o100002 }.count
        }
        let title: String
        var blocks = [String]()
        if let reason = session.criticalReason {
            title = "Review the active warning"
            blocks.append("Last monitoring update\n" + reason + "\nCheck View changes before making any changes to your Mac.")
        } else if flags > 0 {
            title = "Permissions to review"
        } else if n < 4 {
            title = "Only part of this Mac is visible"
        } else if reference?.available == false {
            title = "Saved state unavailable"
        } else if reference?.changed == true {
            title = "Saved state differs"
        } else if session.unread > 0 {
            title = "Changes to review"
        } else {
            title = "No pending changes"
        }
        if n < 4 { blocks.append("Some sources could not be read. Check again later. Changes during a gap may be missed.") }
        if flags > 0 {
            blocks.append("Startup permissions\nFiles allowing writes by others in their mode bits · \(flags). Actual access is unknown. A single check cannot confirm a persistent issue. Ask a trusted person to review it.")
        }
        if session.unread > 0 {
            blocks.append("Waiting for review · \(session.unread)\nOpen View changes on the main panel. A recent update or VPN may explain an event.")
        }
        if let reference { blocks.append("Compared with your saved state\n" + reference.summary) }
        var counts = areas.indices.map { i in
            areas[i].label + " · " + (snap.tables[i].map { String($0.count) } ?? "Unavailable")
        }
        counts.append("Global proxy · " + (snap.proxy.map { $0.active ? "On" : "Off" } ?? "Unavailable"))
        blocks.append("Startup files and proxy\n" + counts.joined(separator: "\n"))
        if snap.proxy?.active == true {
            blocks.append("A proxy may route some traffic. If you did not expect this, review your VPN or network settings. EMI cannot tell who set it.")
        }
        if reference == nil { blocks.append("No saved reference. To compare across restarts, open Mac memory and save a state you recognise.") }
        blocks.append("Scope of this check\nFile details and proxy settings only. No file contents or full disk scan. This cannot tell whether your Mac is safe. Run any optional tool separately.")
        return ReviewResult(title, "\(n) of 4 sources  ·  \(stamp)", blocks.joined(separator: "\n\n"), saved: reference != nil)
    }

    static func about(_ choices: Choices, saved: Bool, usage: String, network: String, count: Int) -> String {
        [
            "What I check\nThree startup folders and global proxy settings. I check on changes, after wake and about every five seconds. I look at file details, never the contents.",
            "Extra checks\n" + choices.summary + "\nOnly when you ask. A check already in progress may finish after you leave.",
            "My resource use\n" + usage,
            "My network use\n" + network + "\nNo upload feature or telemetry.",
            "One session\nI check for older EMI builds in your account. Only a recognised earlier build receives a normal Quit request. I use an empty lock file in Application Support (.local.emi.instance.lock). It contains no observations. The lock is released on exit.",
            "Access\nNo administrator or Full Disk Access request. I receive outside-click signals only while the panel is open. I never capture audio, read your messages or monitor typing.",
            "My records\n\(count) of 24 events in memory. I remember up to eight proxy fingerprints and compare process name fingerprints between manual network checks. Turning Network off clears its comparison. Quit clears the session. Link results and optional reports clear on close. Settings store only your tool choices.",
            saved ? "Mac memory\nA local reference is present or needs review. One encrypted set of fingerprints in Application Support, with a key in Keychain. No address or event history is saved." : "Mac memory\nNo saved reference found. You can save one explicitly in Mac memory.",
            "Open at Login\nOnly you can request a login item in Settings. macOS stores that choice for this build. No helper is installed. Quit stops this session. To stop future starts, turn off Open at Login or remove a pending request. Reset tool choices does not affect login.",
            "Monitoring\nA periodic check confirms monitoring. If checks are delayed, the panel shows the last results. If the time stays unchanged, quit and reopen EMI. Changes during a gap may be missed.",
            "Remove EMI\nTurn off Open at Login first and check Login Items. In Mac memory, choose Forget and confirm to remove the reference and key. Reset tool choices in Settings. Quit EMI from the menu, then move EMI.app to the Trash.",
            "Copy log\nOnly when you click Copy log, I put the displayed events and explanations on this Mac’s clipboard as plain text. File names may be personal. Other apps can keep a copy. Copying leaves alerts unchanged.",
            "Review my code\nSee EMI-2.9.2-Source.zip in the local folder. It includes Swift code, checks and build instructions. EMI is free, with no paid features."
        ].joined(separator: "\n\n")
    }
}
