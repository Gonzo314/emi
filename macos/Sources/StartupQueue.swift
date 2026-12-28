import Foundation

// Main-thread admission, one utility worker. No timer, polling, retries or
// process cache. A burst cannot queue unbounded work or delay the watcher.
final class StartupQueue {
    private let worker = DispatchQueue(label:"emi.startup",qos:.utility)
    private let check: (StartupJob) -> StartupResult
    private let clock: () -> TimeInterval
    private var waiting = [StartupJob]()
    private var admissions = [TimeInterval]()
    private var generation = 0
    private var running = false
    var deliver: ((StartupJob, StartupResult) -> Void)?

    init(check: @escaping (StartupJob) -> StartupResult = StartupInspection().inspect,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.check = check
        self.clock = clock
    }
    func enqueue(_ job: StartupJob) -> Bool {
        let now = clock()
        admissions.removeAll { now - $0 >= 60 }
        guard admissions.count < 6, waiting.count + (running ? 1 : 0) < 6 else { return false }
        admissions.append(now)
        waiting.append(job)
        next()
        return true
    }
    func cancel() {
        generation += 1
        waiting.removeAll()
    }
    private func next() {
        guard !running, !waiting.isEmpty else { return }
        let job = waiting.removeFirst(), ticket = generation
        running = true
        worker.async { [weak self,check] in
            let result = autoreleasepool { check(job) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                if ticket == self.generation { self.deliver?(job,result) }
                self.next()
            }
        }
    }
}
