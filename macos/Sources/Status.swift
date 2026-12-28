import Foundation

enum Signal: Int {
    case normal, limited, attention, critical
}

struct StartupJob {
    let id: Int
    let candidate: StartupCandidate
    let observed: Date
}

// Only these bounded, display-safe facts may outlive a check. A signature is
// evidence about the executable, not the plist, arguments or initiating app.
struct StartupFacts: Equatable {
    enum Timing { case package, file, unknown }
    let team: String
    let identifier: String
    let product: String
    let publisher: String
    let location: String
    let timing: Timing
}

enum StartupResult: Equatable {
    case checking, busy, changed, unsupported, path, unverified
    case signed(StartupFacts)

    var reason: String {
        switch self {
        case .checking: return "Checking the startup target locally…"
        case .busy: return "Publisher check skipped to limit background work."
        case .changed: return "The entry changed or became unavailable during the check."
        case .unsupported: return "EMI couldn’t identify a direct app launch."
        case .path: return "EMI couldn’t confirm the target’s location or permissions."
        case .unverified: return "EMI couldn’t verify the executable’s publisher offline."
        case .signed: return ""
        }
    }
}

// No sampling, storage or UI here. The caller supplies both observations and time.
struct Session {
    struct LogItem: Equatable {
        let line: String
        let hint: Change.Hint?
        var explanation: String? = nil
        var id = 0
        var tick: TimeInterval = 0
        var groupClosed = false
        var addedEntry: String?
        var result: StartupResult?
        var group = 0
    }

    struct DetailLine: Equatable {
        enum Style { case plain, heading, explanation, limit, nextStep, source }
        let text: String
        var style: Style = .plain
    }

    private(set) var log: [LogItem] = []
    private(set) var pending: Set<String> = []
    private(set) var unread = 0
    private var sequence = 0
    private var reviewedThrough = 0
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
        var shown = Set<Int>()
        for item in log {
            if let result = item.result {
                if case .signed(let facts) = result {
                    guard shown.insert(item.group).inserted else { continue }
                    let group = log.filter { $0.group == item.group }
                    let action = item.addedEntry != nil ? "added" : "changed"
                    let summary = group.count == 1 ? "Startup entry " + action : "\(group.count) startup entries " + action
                    lines.append(DetailLine(text:facts.product + "  ·  " + summary,style:.heading))
                    lines.append(DetailLine(text:(group.count == 1 ? "Executable signed by " : "Executables signed by ") + facts.publisher,style:.explanation))
                    var locations = [String]()
                    var package = false, file = false
                    for row in group {
                        guard case .signed(let fact) = row.result else { continue }
                        if !locations.contains(fact.location) { locations.append(fact.location) }
                        package = package || fact.timing == .package
                        file = file || fact.timing == .file
                    }
                    lines.append(DetailLine(text:"Location · " + locations.joined(separator:" and "),style:.limit))
                    let timing = package ? "A matching package was installed within 10 min." :
                        file ? "A program file appeared within 10 min." :
                        "No matching installation time confirmed."
                    lines.append(DetailLine(text:timing,style:.explanation))
                    lines.append(DetailLine(text:"Did you expect this app to run in the background?",style:.nextStep))
                    for member in group { lines.append(DetailLine(text:member.line,style:.source)) }
                } else {
                    lines.append(DetailLine(text:result.reason,style:.limit))
                    lines.append(DetailLine(text:item.explanation ?? "Review the entry and your recent installs.",style:.explanation))
                    lines.append(DetailLine(text:item.line,style:.source))
                }
                continue
            }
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

    // Keep the yellow indication immediate, but defer the repeated motion
    // for an addition until we know whether it belongs to a pending group.
    func mightJoin(_ job: StartupJob) -> Bool {
        guard job.candidate.added, let current = log.first(where:{ $0.id == job.id }) else { return false }
        return log.contains { item in
            guard item.id > reviewedThrough, item.id < job.id, item.addedEntry != nil,
                  !item.groupClosed, (0...300).contains(current.tick - item.tick) else { return false }
            switch item.result {
            case .signed, .checking: return true
            default: return false
            }
        }
    }

    var signal: Signal {
        if criticalReason != nil { return .critical }
        if unread > 0 { return .attention }
        return partial ? .limited : .normal
    }

    mutating func markReviewed() {
        reviewedThrough = sequence
        pending.removeAll()
        generalGuidanceSources.removeAll()
        missedChecks = false
        unread = 0
        updateGuidance()
    }

    private struct Observation {
        var first: TimeInterval
        var count = 0
        var confirmed = false

        // True exactly once per run of consecutive observations.
        mutating func record(_ now: TimeInterval, samples: Int, seconds: TimeInterval) -> Bool {
            guard !confirmed else { return false }
            if now < first { first = now; count = 0 }
            count += 1
            confirmed = count >= samples && now - first >= seconds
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
        sequence += 1
        log.insert(LogItem(line: "\(Self.clock.string(from: now))  \(label)  ·  \(details)", hint: hint, explanation:context,
                           id:sequence,group:sequence), at: 0)
        if log.count > 24 {
            let removed = log.removeLast()
            // Once part of a group is gone we can no longer verify its full
            // span or all of its names. Do not retain the discarded data.
            if removed.addedEntry != nil {
                for j in log.indices where log[j].group == removed.group { log[j].groupClosed = true }
            }
        }
        if review {
            unread += count
            pending.insert(label)
        }
    }

    // Resolve only the original event, even after a rename, another event at
    // the same second, or a review. Never reuse an evicted row or create alerts.
    @discardableResult
    mutating func finish(_ job: StartupJob, _ result: StartupResult) -> Bool {
        guard let i = log.firstIndex(where:{ $0.id == job.id }), log[i].result == .checking,
              result != .checking else { return false }
        log[i].result = result
        guard case .signed(let facts) = result, log[i].addedEntry != nil, job.id > reviewedThrough,
              !facts.team.isEmpty, !facts.identifier.isEmpty else { return true }
        // All members must fit the five-minute span. Do not join merely
        // because two names, publishers or install timestamps are similar.
        for other in log where !other.groupClosed && other.id != job.id && other.addedEntry != nil && other.id > reviewedThrough {
            guard case .signed(let prior) = other.result, facts.team == prior.team,
                  facts.identifier == prior.identifier, facts.publisher == prior.publisher,
                  facts.product == prior.product else { continue }
            let members = log.filter { $0.group == other.group }
            guard members.allSatisfy({ row in
                let delta = log[i].tick - row.tick
                return (row.id < job.id ? delta : -delta) >= 0 && abs(delta) <= 300 &&
                    row.addedEntry != log[i].addedEntry
            }) else { continue }
            log[i].group = other.group
            unread -= 1
            break
        }
        return true
    }

    mutating func cancelChecks() {
        for i in log.indices where log[i].result == .checking { log[i].result = nil }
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
    mutating func accept(_ snapshot: Snapshot, _ changes: [Change], _ now: Date,
                         uptime: TimeInterval? = nil, inspect: ((StartupJob) -> Bool)? = nil) -> Bool {
        // The watcher supplies monotonic time. Synthetic replays can use their timeline.
        let tick = uptime ?? now.timeIntervalSinceReferenceDate
        let before = unread
        partial = snapshot.readable < areas.count + 1
        var candidates = [StartupJob]()
        for change in changes {
            let availability = change.details == "Unavailable" || change.details == "Available again"
            if !availability && change.hint == nil && (change.startup == nil || inspect == nil) { generalGuidanceSources.insert(change.label) }
            note(now, change.label, change.details, review: !availability, count: change.count, hint: change.hint, familiar: change.familiarProxy)
            if let candidate = change.startup, inspect != nil {
                guard candidate.inspectable else { log[0].result = .unsupported; continue }
                log[0].tick = tick
                if candidate.added { log[0].addedEntry = change.label + " " + change.details }
                candidates.append(StartupJob(id:sequence,candidate:candidate,observed:now))
            }
        }

        if snapshot.readable == 0 {
            if outage == nil { outage = Observation(first: tick) }
            if outage?.record(tick, samples: 3, seconds: 10) == true {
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
                var observation = previous[key] ?? Observation(first: tick)
                let fresh = observation.record(tick, samples: 2, seconds: 5)
                next[key] = observation
                if observation.confirmed {
                    let display = displayName(name)
                    if fresh { note(now, label, "Write bit for others set on \(display)", review: true) }
                    flagged.append(display)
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
        if let inspect {
            // A large batch can already have evicted its earliest entries.
            for job in candidates {
                guard let i = log.firstIndex(where:{ $0.id == job.id }) else { continue }
                log[i].result = inspect(job) ? .checking : .busy
            }
        }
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
