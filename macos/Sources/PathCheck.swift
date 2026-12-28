import Foundation

// No connection attempts, packet capture, personal history or periodic checks.
// A second short sample exists only while the user is looking at VPN & routes.
enum PathCheck {
    struct Frame {
        let services: String
        let paths: VPNRoutes.Snapshot
        let packets: [UInt32:VPNSignals.Counters]?

        static func read(keepGoing: () -> Bool) -> Self? {
            guard keepGoing() else { return nil }
            let paths = VPNRoutes.read()
            guard keepGoing() else { return nil }
            let services = VPNSignals.services(keepGoing:keepGoing)
            guard keepGoing() else { return nil }
            return Self(services:services,paths:paths,
                        packets:paths.tunnelIndices.isEmpty ? nil : VPNSignals.counters())
        }
    }

    static func report(_ first: Frame, _ last: Frame, elapsed: TimeInterval) -> String {
        guard (0.35...3).contains(elapsed) else {
            return "Unknown · Sample interrupted\nCheck again after the network settles."
        }
        let stable = first.paths == last.paths && first.services == last.services
        let text: String
        if !stable {
            text = "Unknown · Network changed. Check again."
        } else if !last.paths.comparable && last.paths.tunnelIndices.isEmpty {
            text = "Unknown · Route data incomplete."
        } else {
            text = VPNSignals.activity(first.packets,last.packets,indices:last.paths.tunnelIndices)
        }
        let service = first.services == last.services ? last.services : "Status changed. Check again."
        let v4 = first.paths.v4 == last.paths.v4 ? last.paths.v4 : "Unknown · Routes changed"
        let v6 = first.paths.v6 == last.paths.v6 ? last.paths.v6 : "Unknown · Routes changed"
        return [
            "System VPN\n" + service + " Third-party clients may not appear here.",
            "Routes\nIPv4 · " + v4 + "\nIPv6 · " + v6,
            "Tunnel packets · " + String(format:"%.1f s",elapsed) + "\n" + text,
            "Limits\nTunnel interfaces can serve other purposes. Routes can have exceptions. This cannot prove a VPN is in use or rule out leaks."
        ].joined(separator:"\n\n")
    }
}

// One cancellable job on a dedicated serial worker. A slow system service
// cannot hold up Mac memory, the main panel or the background watcher.
final class PathRequest {
    private static let worker = DispatchQueue(label:"emi.manual.paths",qos:.utility)
    private let stopped = DispatchSemaphore(value:0)
    private let lock = NSLock()
    private var cancelled = false
    private var active: Bool { lock.lock(); defer { lock.unlock() }; return !cancelled }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        stopped.signal()
    }

    func run(_ page: ReviewPage, firewall: @escaping () -> FirewallReview.Reading = SystemFirewall.read,
             frame: @escaping (() -> Bool) -> PathCheck.Frame? = PathCheck.Frame.read,
             completion: @escaping (ReviewResult) -> Void) {
        let deadline = DispatchTime.now() + .seconds(4)
        Self.worker.async { [self] in
            let keepGoing = { [self] in active && DispatchTime.now() < deadline }
            guard keepGoing() else { return }
            let result: ReviewResult
            let stamp = Date()
            switch page {
            case .firewall(let compared):
                let reading = firewall()
                let now = Date()
                let outcome = FirewallReview.assess(reading,at:stamp,now:now,comparedWith:compared)
                result = .snapshot("Application firewall · " + outcome.state.rawValue,outcome.body,outcome.date)
            case .vpn:
                guard let first = frame(keepGoing) else { return }
                let sampled = ProcessInfo.processInfo.systemUptime
                guard keepGoing(), stopped.wait(timeout:.now() + .milliseconds(650)) == .timedOut,
                      keepGoing(), let last = frame(keepGoing) else { return }
                let detail = PathCheck.report(first,last,elapsed:ProcessInfo.processInfo.systemUptime - sampled)
                result = .snapshot("VPN & network paths",detail,stamp)
            default: return
            }
            guard active else { return }
            DispatchQueue.main.async { [self] in
                guard active else { return }
                guard DispatchTime.now() < deadline else {
                    completion(.unknown(page,at:stamp,timeout:true))
                    return
                }
                completion(result)
            }
        }
    }
}
