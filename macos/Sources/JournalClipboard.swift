import AppKit

// The log writer has no clipboard read operations.
protocol LogDestination {
    func prepareForNewContents(with options: NSPasteboard.ContentsOptions) -> Int
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
}
extension NSPasteboard: LogDestination {}

enum JournalClipboard {
    static func write(_ value: String, to board: LogDestination = NSPasteboard.general) -> Bool {
        guard !value.isEmpty else { return false }
        _ = board.prepareForNewContents(with: .currentHostOnly)
        return board.setString(value, forType: .string)
    }
}
