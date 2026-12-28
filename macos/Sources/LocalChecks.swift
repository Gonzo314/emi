import Foundation

// Store only the hidden-tool list after a deliberate choice. No event or process data.
enum ToolPreferences {
    // Keep tool choices in the original 2.6 domain across versioned builds.
    private static let store = UserDefaults(suiteName:"local.emi.development")
    private static let key = "EMIHiddenTools"
    private static let noPublishers = "Startup publishers"
    static func read() -> Choices {
        let names = store?.stringArray(forKey:key) ?? []
        return Choices(hidden:Set(names.compactMap(Tool.init(rawValue:))),publishers:!names.contains(noPublishers))
    }
    static func save(_ selection: Choices) {
        let names = selection.hidden.map(\.rawValue).sorted() + (selection.publishers ? [] : [noPublishers])
        if names.isEmpty {
            store?.removeObject(forKey:key)
        } else {
            store?.set(names, forKey:key)
        }
    }
}

final class LocalChecks {
    private let worker = DispatchQueue(label:"emi.manual",qos:.utility)
    private let memory = MacMemory()
    private var current: DispatchWorkItem?
    private var resourceStop: DispatchSemaphore?
    private var pathRequest: PathRequest?
    private(set) var choices = ToolPreferences.read()

    func update(_ selection: Choices) {
        choices = selection
        ToolPreferences.save(selection)
        if !selection.shows(.network) {
            pathRequest?.cancel()
            pathRequest = nil
            // Invalidate any in-flight result, then clear again after older jobs drain.
            NetworkReview.clearHistory()
            worker.async { NetworkReview.clearHistory() }
        }
    }
    func cancel() {
        pathRequest?.cancel()
        pathRequest = nil
        resourceStop?.signal()
        resourceStop = nil
        current?.cancel()
        current = nil
    }

    func compareAtStart(_ initial: Snapshot, _ completion: @escaping (Bool, Bool) -> Void) {
        worker.async { [memory] in
            guard memory.exists else { return }
            let reference = memory.comparison(initial)
            DispatchQueue.main.async { completion(reference.changed,reference.available && initial.readable == 4) }
        }
    }
    func request(_ page: ReviewPage, session: Session, completion: @escaping (ReviewResult) -> Void) {
        cancel()
        if case .tool(let tool) = page, !choices.shows(tool) { return }
        if page.networkOnly && !choices.shows(.network) { return }
        if page.isSnapshot {
            let request = PathRequest()
            pathRequest = request
            request.run(page,completion:completion)
            return
        }
        let stop = page == .tool(.resources) ? DispatchSemaphore(value:0) : nil
        resourceStop = stop
        let job = DispatchWorkItem { [memory,choices] in
            let report: ReviewResult
            let oneShot = "One local check  ·  Cleared when closed"
            switch page {
            case .overview:
                let snap = sample()
                let stamp = Date()
                let reference = memory.exists ? memory.comparison(snap) : nil
                report = LocalAudit.report(snap,session:session,reference:reference,now:stamp)
            case .memory:
                let saved = memory.exists
                let summary = saved ? memory.comparison(sample()).summary :
                    "EMI remembers changes only during this session. To spot differences after you quit, save a state you recognise."
                report = ReviewResult(saved ? "Your local reference" : "No saved state", "Startup files and proxy only",
                    summary + "\n\nHow this works\nEMI compares on startup and during a Mac check. Updates and VPNs may explain differences. Only you can replace this reference. A match does not establish safety.\n\nForget removes the local reference and its key, even if the file is missing.",saved:saved)
            case .save, .forget:
                let note = page == .save ? memory.save(sample()) : memory.forget()
                report = ReviewResult("Mac memory", "Local reference  ·  This Mac only",note,saved:memory.exists)
            case .tool(.resources):
                guard let stop, let result = ResourceReview.report(stop:stop) else { return }
                report = ReviewResult("What is using my Mac?",oneShot,result)
            case .connections:
                report = ReviewResult("Which processes are connected?","Local sample  ·  Names compared until quit",NetworkReview.report())
            case .tool(.privacy):
                report = ReviewResult("Who can access my data?",oneShot,PrivacyReview.report())
            case .about:
                let body = LocalAudit.about(choices,saved:memory.exists,usage:ResourceReview.ownReport(),
                                           network:NetworkReview.ownReport(),count:session.log.count)
                report = ReviewResult("EMI 2.11  ·  Local build","Free forever  ·  No account or ads",body)
            default: return
            }
            DispatchQueue.main.async { completion(report) }
        }
        // Confirmed writes run in order even if the user subsequently closes the sheet.
        if page != .save && page != .forget { current = job }
        worker.async(execute:job)
    }
}
