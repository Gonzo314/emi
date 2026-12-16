import Foundation

enum Signal: Int {
    case normal, limited, attention, critical
}

// No sampling, storage or UI here. The caller supplies both observations and time.
struct Session {
    struct LogItem: Equatable {
        let line: String
        let hint: Change.Hint?
        var explanation: String? = nil
    }

    struct DetailLine: Equatable {
        enum Style { case plain, heading, explanation, limit, nextStep, source }
        let text: String
        var style: Style = .plain
    }

    private(set) var log: [LogItem] = []
    private(set) var pending: Set<String> = []
    private(set) var unread = 0
    private(set) var criticalSources: Set<String> = []
    private(set) var criticalReason: String?
    private var guidance = ""
    private var generalGuidanceSources = Set<String>()
    private var missedChecks = false
    // Produce detail text only on demand. No model, network or remote commands.
    func details(expanded: Bool) -> [DetailLine] {
        guard expanded else { return [] }
        var lines = [DetailLine]()
        if let criticalReason { lines.append(DetailLine(text: "Still active  ·  " + criticalReason)) }
        if !guidance.isEmpty { lines.append(DetailLine(text: guidance)) }
        if log.isEmpty {
            lines.append(DetailLine(text: "EMI checks startup file metadata and global proxy settings. The first check is a baseline. Checks run on changes, after wake and about every five seconds while awake. The latest 24 entries are kept in memory until you quit."))
        }
        for item in log {
            switch item.hint {
            case .googleUpdater:
                lines.append(DetailLine(text: "Google Updater  ·  Name match only", style: .heading))
                lines.append(DetailLine(text: "A startup file’s details changed. Google Updater uses this name for background update checks. An automatic update could explain the change.", style: .explanation))
                lines.append(DetailLine(text: "EMI hasn’t verified the file or who changed it.", style: .limit))
                lines.append(DetailLine(text: "Do you use Chrome or another Google app?", style: .nextStep))
                lines.append(DetailLine(text: item.line, style: .source))
            case nil:
                if let explanation = item.explanation {
                    lines.append(DetailLine(text: explanation,style:.explanation))
                    lines.append(DetailLine(text:item.line,style:.source))
                } else { lines.append(DetailLine(text: item.line)) }
            }
        }
        return lines
    }
    private var partial = true

    var signal: Signal {
        if criticalReason != nil { return .critical }
        if unread > 0 { return .attention }
        return partial ? .limited : .normal
    }

    mutating func markReviewed() {
        pending.removeAll()
        generalGuidanceSources.removeAll()
        missedChecks = false
        unread = 0
        updateGuidance()
    }

    private struct Observation {
        var first: Date
        var count = 0
        var confirmed = false

        // True exactly once per run of consecutive observations.
        mutating func record(_ now: Date, samples: Int, seconds: TimeInterval) -> Bool {
            guard !confirmed else { return false }
            if now < first { first = now; count = 0 }
            count += 1
            confirmed = count >= samples && now.timeIntervalSince(first) >= seconds
            return confirmed
        }
    }

    // Two files with the same name must not confirm each other after replacement.
    private struct FileKey: Hashable {
        let name: String
        let identity: UInt64
    }

    private var outage: Observation?
    private var files = [Int: [FileKey: Observation]]()
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // A session can span midnight. Keep the date next to the time even when copied.
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private mutating func note(_ now: Date, _ label: String, _ details: String, review: Bool,
                               count: Int = 1, hint: Change.Hint? = nil, familiar: Bool = false) {
        var context = hint == nil ? Self.explain(label,details) : nil
        if familiar { context = "These proxy settings appeared earlier this session. A match does not establish trust. " + (context ?? "") }
        log.insert(LogItem(line: "\(Self.clock.string(from: now))  \(label)  ·  \(details)", hint: hint, explanation:context), at: 0)
        if log.count > 24 { log.removeLast() }
        if review {
            unread += count
            pending.insert(label)
        }
    }

    mutating func noteReference(_ now: Date, changed: Bool, complete: Bool) {
        guard changed || !complete else { return }
        let title = changed ? "Different from saved state" : "Comparison incomplete"
        note(now,"Mac memory",title + (changed && !complete ? " · Partial" : ""),review:true)
    }

    private static func explain(_ label: String, _ details: String) -> String? {
        if label == "Mac memory" {
            return "Open Check My Mac → Mac memory to compare again. A gap or a difference is not evidence of a break-in."
        }
        if details == "Unavailable" { return "EMI lost sight of this source. Check again later. Changes may be missed." }
        if details == "Available again" { return "EMI can check this source again. Changes during the gap may be missing." }
        if details.hasPrefix("Write bit") { return "Other users may be able to edit this startup file. Actual access is unknown. Ask someone you trust to check the permissions." }
        if label == "Global proxy" {
            let change = details == "Disabled" ? "The proxy switched off." : details == "Enabled" ? "A proxy switched on." : "The active proxy settings changed."
            return change + " A VPN can cause this. If unexpected, check your network settings. EMI cannot identify the app responsible."
        }
        if details.hasPrefix("Added  ") {
            return "A new startup entry appeared. Installing an app can add one. Check what you installed. This does not mean the app ran."
        }
        if details.hasPrefix("Removed  ") {
            return "A startup entry disappeared. An uninstall or update can remove it. Check what you recently removed."
        }
        if details.hasPrefix("Modified  ") {
            return "A startup file’s details changed. An update may explain it. Check the app’s update history. EMI cannot identify who made the change."
        }
        return nil
    }

    @discardableResult
    mutating func accept(_ snapshot: Snapshot, _ changes: [Change], _ now: Date) -> Bool {
        let before = unread
        partial = snapshot.readable < areas.count + 1
        for change in changes {
            let availability = change.details == "Unavailable" || change.details == "Available again"
            if !availability && change.hint == nil { generalGuidanceSources.insert(change.label) }
            note(now, change.label, change.details, review: !availability, count: change.count, hint: change.hint, familiar: change.familiarProxy)
        }

        if snapshot.readable == 0 {
            if outage == nil { outage = Observation(first: now) }
            if outage?.record(now, samples: 3, seconds: 10) == true {
                note(now, "All sources", "All four sources unavailable for at least 10 seconds", review: false)
                missedChecks = true
                pending.formUnion(areas.map(\.label) + ["Global proxy"])
                unread += 1
            }
        } else {
            outage = nil
        }

        var reasons: [String] = []
        criticalSources.removeAll(keepingCapacity: true)
        if outage?.confirmed == true {
            criticalSources.formUnion(areas.map(\.label) + ["Global proxy"])
            reasons.append("All four sources unavailable")
        }
        for index in [1, 2] {
            let label = areas[index].label
            let previous = files[index] ?? [:]
            guard let listing = snapshot.tables[index] else {
                // A failed read breaks the evidence for an unconfirmed file.
                // A previously confirmed issue needs a successful recheck to clear.
                let unresolved = previous.filter { $0.value.confirmed }
                files[index] = unresolved
                if !unresolved.isEmpty {
                    criticalSources.insert(label)
                    reasons.append("\(label) · Unable to recheck file permissions")
                }
                continue
            }
            var next: [FileKey: Observation] = [:]
            var flagged = [String]()
            for (name, entry) in listing {
                guard entry.mode & 0o170000 == 0o100000, // regular file
                      entry.mode & 0o002 != 0,          // write bit for others
                      name.lowercased().hasSuffix(".plist") else { continue }
                let key = FileKey(name: name, identity: entry.identity)
                var observation = previous[key] ?? Observation(first: now)
                let fresh = observation.record(now, samples: 2, seconds: 5)
                next[key] = observation
                if observation.confirmed {
                    let details = "Write bit for others set on \(displayName(name))"
                    if fresh { note(now, label, details, review: true) }
                    flagged.append(displayName(name))
                }
            }
            if !flagged.isEmpty {
                criticalSources.insert(label)
                let names = flagged.sorted().prefix(3).joined(separator: ", ")
                let more = flagged.count > 3 ? " (+\(flagged.count - 3) more)" : ""
                reasons.append("\(label) · Write bit for others set on \(names)\(more)")
            }
            files[index] = next
        }
        criticalReason = reasons.isEmpty ? nil : reasons.joined(separator: "\n")
        updateGuidance()
        return unread > before
    }
    private mutating func updateGuidance() {
        var lines = [String]()
        if missedChecks && !partial { lines.append("Monitoring resumed. Changes during the gap may have been missed.") }
        if partial { lines.append("Some checks are unavailable. EMI may have missed changes.") }
        if files.values.contains(where: { $0.values.contains(where: { $0.confirmed }) }) {
            lines.append("A startup file was flagged for broad write permissions. Ask someone you trust to check it before making changes.")
        }
        if generalGuidanceSources.contains("Global proxy") {
            lines.append("A proxy can redirect traffic. Did you recently change your VPN?")
        }
        if generalGuidanceSources.contains(where: { $0 != "Global proxy" }) {
            lines.append("Startup files can change during an update. Check your recent installs. EMI cannot tell which app made the change.")
        }
        guidance = lines.joined(separator: "\n")
    }
}
