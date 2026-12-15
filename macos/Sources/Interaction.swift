// UI decisions only. No AppKit, timers, event monitors, or recording.
struct Interaction {
    enum Request {
        case click(right: Bool, control: Bool, count: Int)
        case open, details, close, outside(UInt64)
    }
    enum Response: Equatable { case show, showDetails, hide, menu, ignore }
    private(set) var visible = false
    private(set) var generation: UInt64 = 0

    mutating func receive(_ request: Request) -> Response {
        switch request {
        case let .click(right, control, count):
            if right || control {
                visible = false
                return .menu
            }
            // Don't toggle a second time on the second half of a double-click.
            if count > 1 { return receive(.open) }
            return receive(visible ? .close : .open)
        case .open, .details:
            if !visible {
                visible = true
                generation &+= 1
            }
            if case .details = request { return .showDetails }
            return .show
        case .close:
            guard visible else { return .ignore }
            visible = false
            return .hide
        case let .outside(source):
            guard source == generation else { return .ignore }
            return receive(.close)
        }
    }
}
