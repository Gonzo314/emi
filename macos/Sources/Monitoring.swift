import Foundation

// Monotonic time is captured by the watcher, before the main queue receives
// the sample. Opening the panel or running a one-off audit cannot prove liveness.
struct CheckTiming {
    let periodic: Bool
    let uptime: TimeInterval
}

struct Monitoring {
    enum State: Equatable {
        case waiting, verifying(Int), active, partial(Int), unavailable, delayed

        var title: String {
            switch self {
            case .waiting: return "Waiting for first check"
            case .verifying(let n): return "Starting · \(n)/4 sources"
            case .active: return "Monitoring · 4/4 sources"
            case .partial(let n): return "Partial · \(n)/4 sources"
            case .unavailable: return "Unavailable · 0/4 sources"
            case .delayed: return "No recent background check"
            }
        }
        func signal(_ original: Signal) -> Signal {
            if original == .normal && self != .active { return .limited }
            return original
        }
    }

    static let timeout: TimeInterval = 15
    let start: TimeInterval
    private var tick: TimeInterval?
    private var readable: Int?
    init(start: TimeInterval) { self.start = start }
    var deadline: TimeInterval { (tick ?? start) + Self.timeout }
    mutating func record(_ timing: CheckTiming, readable: Int) {
        guard timing.uptime >= start else { return }
        self.readable = readable
        if timing.periodic { tick = timing.uptime }
    }
    func state(at now: TimeInterval) -> State {
        if now >= deadline { return .delayed }
        guard let n = readable else { return .waiting }
        if n == 0 { return .unavailable }
        if tick == nil { return .verifying(n) }
        return n == 4 ? .active : .partial(n)
    }
}
