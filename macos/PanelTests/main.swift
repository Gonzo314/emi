import AppKit

// No application delegate, windows, monitors, live data or event loop.
let host = NSApplication.shared
let view = EMIView()
_ = view.view
let fixture = Snapshot(tables: [[:],[:],[:]], proxy: ProxyInfo(active:false,digest:Data()))
var session = Session()
let now = Date(timeIntervalSince1970:1_700_000_000)
session.accept(fixture,[Change(label:areas[0].label, details:"Added  local-fixture.plist")],now)
func pane(_ v:NSView) -> NSTextView? {
    if let t = v as? NSTextView { return t }
    for child in v.subviews {
        if let t = pane(child) { return t }
    }
    return nil
}
let text = pane(view.view)!
func refresh(){ view.display(fixture,now,session,now) }
view.resize = { refresh() }
refresh()
precondition(text.string.isEmpty)
view.setExpanded(true)
precondition(text.string.contains("local-fixture.plist"))
view.setExpanded(false)
precondition(text.string.isEmpty)
refresh()
precondition(text.string.isEmpty)
precondition(session.unread == 1)
view.setExpanded(true)
precondition(text.string.contains("local-fixture.plist"))
print("Panel: 6 checks passed without opening a window.")

let previousLog=session.log
var signal: LinkReview.Level?
view.linkSignal = {signal=$0}
view.showLink()
let sheet = view.linkSheet!
precondition(!view.expanded && text.string.isEmpty)
sheet.entry.stringValue="https://mail.example@notice.invalid:8080/PRIVATE?auth=PRIVATE"
sheet.inspect()
precondition(sheet.entry.stringValue.isEmpty)
precondition(sheet.result?.level == .stop && sheet.result?.host == "notice.invalid" && sheet.result?.port == 8080)
precondition(signal == .stop)
refresh()
precondition(session.log == previousLog && sheet.result?.level == .stop)
sheet.controlTextDidChange(Notification(name: NSText.didChangeNotification))
precondition(sheet.result == nil && signal == nil)
sheet.entry.stringValue=String(repeating:"x",count:4097)
sheet.controlTextDidChange(Notification(name: NSText.didChangeNotification))
precondition(sheet.entry.stringValue.isEmpty && signal == .unclear)
sheet.entry.stringValue="https://example.test/PRIVATE"
sheet.closeSheet()
precondition(sheet.entry.stringValue.isEmpty && sheet.result == nil && view.linkSheet == nil)
view.showLink()
precondition(view.linkSheet?.result == nil && view.linkSheet?.entry.stringValue.isEmpty == true)
view.dismissLink()
refresh()
precondition(text.string.isEmpty && session.log == previousLog)
view.showLink()
let hostName=[63,63,63,61].map{String(repeating:"x",count:$0)}.joined(separator:".")
view.linkSheet!.entry.stringValue="https://"+hostName
view.linkSheet!.inspect()
let hostLabel=view.linkSheet!.subviews.compactMap{$0 as? NSTextField}.first{$0.stringValue == hostName}!
let measured=hostLabel.cell!.cellSize(forBounds:NSRect(x:0,y:0,width:hostLabel.frame.width,height:1000))
precondition(measured.height <= hostLabel.frame.height)
print("Longest host fits:",measured.height,"of",hostLabel.frame.height)
view.dismissLink()
print("Link UI: 11 synthetic checks passed.")

// Use the real tracker and panel with invented data and no application window.
let wake = "com.google.GoogleUpdater.wake.plist"
func sampleTask(_ version: UInt64) -> Snapshot {
    let file = Entry(identity: version, size: 12, mode: 0o100644, changeSec: 1, changeNS: 0)
    return Snapshot(tables: [[wake: file], [:], [:]], proxy: fixture.proxy)
}
var tracker = Tracker()
session = Session()
let before = sampleTask(7), after = sampleTask(8)
session.accept(before, tracker.take(before), now)
session.accept(after, tracker.take(after), now.addingTimeInterval(60))
view.resize = { view.display(after, now.addingTimeInterval(60), session, now) }
view.resize()
precondition(text.string.isEmpty)
view.setExpanded(true)
let explained = text.string
precondition(explained.hasPrefix("Google Updater") && explained.contains("Name match only"))
precondition(explained.contains("verified") && explained.contains("Chrome") && explained.hasSuffix(wake))
precondition(!explained.contains("recent installs") && !text.isEditable && !text.isAutomaticLinkDetectionEnabled)
precondition(session.unread == 1 && session.signal == .attention)
let scroll = text.enclosingScrollView!
let layout = text.layoutManager!, container = text.textContainer!
layout.ensureLayout(for: container)
let required = layout.usedRect(for: container).height + 2 * text.textContainerInset.height
precondition(required <= scroll.contentSize.height, "Explanation clipped at the default width")
print("Updater explanation fits:", required, "of", scroll.contentSize.height)
view.showLink()
precondition(text.string.isEmpty && session.unread == 1)
view.dismissLink()
view.setExpanded(true)
precondition(text.string == explained)
session.markReviewed()
view.resize()
precondition(text.string == explained && session.signal == .normal)
view.setExpanded(false)
precondition(text.string.isEmpty)
print("Updater panel checks passed without opening a window.")
