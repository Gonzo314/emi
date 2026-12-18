import Foundation
import SystemConfiguration
import Darwin

// One serial queue for snapshots. Coalescing prevents bursts of file events
// from forcing an unbounded number of rescans. Polling also catches in-place edits.
final class Watcher {
    static let shared = Watcher()
    private let queue = DispatchQueue(label: "emi.readOnly", qos: .utility)
    private var sources: [Int: DispatchSourceFileSystemObject] = [:]
    private var store: SCDynamicStore?
    private var clock: DispatchSourceTimer?
    private var pending = false
    private var tracker = Tracker()
    private var deliver: ((Snapshot, [Change], Date, CheckTiming) -> Void)?
    private let paths: [Location]
    private let snapshot: () -> Snapshot

    init(paths: [Location] = areas, get: @escaping () -> Snapshot = sample) {
        self.paths = paths
        self.snapshot = get
    }
    func start(onChange: @escaping (Snapshot, [Change], Date, CheckTiming) -> Void) {
        queue.async { [self] in
            guard self.clock == nil else { return }
            self.deliver = onChange
            if self === Watcher.shared { self.subscribeToProxy() }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + .seconds(5), repeating: .seconds(5), leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in self?.check(periodic:true) }
            self.clock = timer
            timer.resume()
            self.check()
        }
    }
    func refresh() { queue.async { self.schedule() } }
    private func schedule() {
        guard !pending else { return }
        pending = true
        queue.asyncAfter(deadline: .now() + .milliseconds(350)) {
            self.pending = false
            self.check()
        }
    }
    private func subscribeToProxy() {
        guard store == nil,
              let dynamicStore = SCDynamicStoreCreate(nil, "EMI" as CFString,
                { _, _, _ in Watcher.shared.refresh() }, nil),
              SCDynamicStoreSetNotificationKeys(dynamicStore, [SCDynamicStoreKeyCreateProxies(nil)] as CFArray, nil),
              SCDynamicStoreSetDispatchQueue(dynamicStore, queue)
        else { return }
        store = dynamicStore
    }
    private func attach(_ i: Int) {
        let fd = open(paths[i].path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .attrib, .rename, .delete, .revoke], queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self, let active = self.sources[i] else { return }
            if !active.data.intersection([.rename, .delete, .revoke]).isEmpty {
                self.sources.removeValue(forKey: i)?.cancel()
            }
            self.schedule()
        }
        sources[i] = source
        source.resume()
    }
    private func check(periodic: Bool = false) {
        autoreleasepool {
            let timing = CheckTiming(periodic:periodic,uptime:ProcessInfo.processInfo.systemUptime)
            for i in paths.indices where sources[i] == nil { attach(i) }
            let snap = snapshot()
            let updates = tracker.take(snap)
            let stamp = Date()
            let handler = deliver
            DispatchQueue.main.async { handler?(snap, updates, stamp, timing) }
        }
    }
}

