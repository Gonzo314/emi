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

// Exercise the real writer with an isolated AppKit item, even in a build
// sandbox without a pasteboard server. Do not touch the user's clipboard.
final class TestDestination: LogDestination {
    var item = NSPasteboardItem()
    var prepared = 0
    var fail = false
    func prepareForNewContents(with options: NSPasteboard.ContentsOptions) -> Int {
        precondition(options == .currentHostOnly)
        item = NSPasteboardItem()
        prepared += 1
        return prepared
    }
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        precondition(type == .string && item.types.isEmpty)
        return !fail && item.setString(string, forType:type)
    }
    var value: String? { item.string(forType:.string) }
}
func checkJournalCopy() {
    let panel = EMIView()
    _ = panel.view
    let journal = pane(panel.view)!
    let buttons = panel.view.subviews.compactMap { $0 as? NSButton }
    let copy = buttons.first { $0.title == "Copy log" }!
    let mark = buttons.first { $0.title == "Mark reviewed" }!
    let board = TestDestination()
    var state = Session()
    var calls = 0
    var checks = 0
    func check(_ ok: Bool, _ why: String) {
        precondition(ok, why)
        checks += 1
    }
    func click() {
        check(copy.sendAction(copy.action, to:copy.target), "button target")
    }
    func refresh() { panel.display(fixture,now,state,now) }
    panel.resize = { refresh() }
    panel.review = { state.markReviewed(); refresh() }
    panel.writeLog = { value in
        calls += 1
        return JournalClipboard.write(value, to:board)
    }
    check(JournalClipboard.write("untouched",to:board), "fixture")
    check(!JournalClipboard.write("",to:board), "empty text refused")
    refresh()
    check(copy.isHidden, "no compact action")
    panel.setExpanded(true)
    check(copy.isHidden && !journal.string.isEmpty, "no copy of baseline filler")
    click()
    check(calls == 0 && board.prepared == 1 && board.value == "untouched", "empty journal untouched")
    let first = Calendar.current.startOfDay(for:now)
    for i in 1...27 {
        state.accept(fixture,[Change(label:areas[0].label,details:"Added  item-\(i).plist")],
                     first.addingTimeInterval(Double(i-14)))
    }
    refresh()
    check(calls == 0 && !copy.isHidden && !mark.isHidden, "opt-in only")
    check(!copy.frame.intersects(mark.frame) && copy.frame.maxX < EMIView.width,"adjacent actions")
    let title = panel.view.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "LATEST EVENTS · 24" }!
    check(title.frame.maxX < copy.frame.minX && title.intrinsicContentSize.width <= title.frame.width, "title fits")
    check(copy.intrinsicContentSize.width <= copy.frame.width && mark.intrinsicContentSize.width <= mark.frame.width, "actions fit")
    let retained = state.log
    let beforeCopy = journal.string
    let span = NSRange(location:7,length:4)
    journal.setSelectedRange(span)
    let position = journal.enclosingScrollView!.contentView.bounds.origin
    click()
    let result = board.value!
    check(calls == 1 && copy.title == "Copied", "one write and feedback")
    check(result.hasSuffix("\n\n" + beforeCopy) && result.contains("27 alerts to review"), "all explanations and counts")
    check(result.contains("LATEST EVENTS · 24") && !result.contains("item-3.plist"),"bounded copy")
    check(retained.count == 24 && retained.allSatisfy { result.components(separatedBy:$0.line).count == 2 }, "each retained row once")
    check(result.range(of:"item-27.plist")!.lowerBound < result.range(of:"item-4.plist")!.lowerBound, "newest first")
    check(retained.first!.line.prefix(10) != retained.last!.line.prefix(10), "different local days")
    check(board.item.types == [.string],"plain text")
    check(journal.selectedRange() == span && journal.enclosingScrollView!.contentView.bounds.origin == position,"selection and scroll preserved")
    check(state.unread == 27 && state.signal == .attention && state.log == retained, "copy is not acknowledgement")
    panel.mark()
    check(!copy.isHidden && mark.isHidden && copy.title == "Copy log" && calls == 1, "reviewed history remains available")
    click()
    check(calls == 2 && board.value!.contains("No pending changes"), "updated summary")
    panel.showLink()
    panel.linkSheet!.entry.stringValue = "https://example.test/PRIVATE"
    click()
    check(calls == 2 && copy.isHidden && journal.string.isEmpty,"hidden for links")
    panel.dismissLink()
    panel.showCheck(.overview)
    click()
    check(calls == 2 && copy.isHidden,"hidden for local reports")
    panel.dismissCheck()
    panel.setExpanded(true)
    click()
    check(calls == 3 && !board.value!.contains("PRIVATE"), "no link data on reopen")
    board.fail = true
    click()
    check(copy.title == "Copy failed" && copy.intrinsicContentSize.width <= copy.frame.width, "no false success")
    panel.setExpanded(false)
    check(copy.title == "Copy log" && copy.isHidden && journal.string.isEmpty, "clear panel on close")
    print("Copy log:",checks,"checks passed with an isolated AppKit item.")
}
checkJournalCopy()

// Local grouping must survive the panel formatter and the clipboard adapter.
func checkStartupPanel() {
    let v = EMIView()
    _ = v.view
    var state = Session()
    var jobs = [StartupJob]()
    let entry = Entry(identity:1,size:100,mode:0o100644,changeSec:1,changeNS:0)
    let first = Snapshot(tables:[[:],[:],[:]],proxy:fixture.proxy)
    var t = Tracker()
    state.accept(first,t.take(first),now)
    let second = Snapshot(tables:[["user.plist":entry],[:],["service.plist":entry]],proxy:fixture.proxy)
    state.accept(second,t.take(second),now) { jobs.append($0); return true }
    v.resize = { v.view.setFrameSize(v.desiredSize); v.display(second,now,state,now) }
    v.setExpanded(true)
    let journal = v.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
    let selected = (journal.string as NSString).range(of:"service.plist")
    precondition(selected.location != NSNotFound)
    journal.setSelectedRange(selected)
    for job in jobs {
        state.finish(job,.signed(StartupFacts(team:"EXAMPLE123",identifier:"org.example.Sync",
                product:"Sync",publisher:"Example Labs",location:job.candidate.area==0 ? "Your Library" : "System Library",timing:.file)))
        v.resize()
    }
    precondition((journal.string as NSString).substring(with:journal.selectedRange()) == "service.plist")
    let layout = journal.layoutManager!, container = journal.textContainer!
    layout.ensureLayout(for:container)
    let height = layout.usedRect(for:container).height + 2 * journal.textContainerInset.height
    print("Combined summary height:",height,"available",journal.enclosingScrollView!.contentSize.height)
    precondition(height <= journal.enclosingScrollView!.contentSize.height)
    let copy = v.view.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Copy log" }!
    var output = ""
    v.writeLog = { output = $0; return true }
    precondition(copy.sendAction(copy.action,to:copy.target))
    precondition(output.contains("1 alert to review") && output.contains("LATEST EVENTS · 2"))
    precondition(output.contains("2 startup entries added") && output.contains("signed by Example Labs"))
    precondition(output.contains("user.plist") && output.contains("service.plist"))
    precondition(!output.contains("EXAMPLE123") && !output.contains("org.example.Sync"))
    precondition(state.signal == .attention && state.unread == 1)
    print("Publisher summary, selection and grouped Copy log passed.")
}
checkStartupPanel()
