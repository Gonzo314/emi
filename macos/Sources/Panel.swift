import AppKit
import Darwin

// Only the session journal lives here. Optional checks use a separate sheet.
final class TopDown: NSView {
    override var isFlipped: Bool { true }
}
final class TintCard: NSView {
    var fill = NSColor.controlAccentColor { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        fill.withAlphaComponent(0.10).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 13, yRadius: 13).fill()
    }
}
private func symbol(_ name: String, _ size: CGFloat) -> NSImage? {
    (NSImage(systemSymbolName:name,accessibilityDescription:nil))?
        .withSymbolConfiguration(.init(pointSize:size,weight:.medium))
}
private let timeOnly: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier:"en_US_POSIX")
    f.dateFormat = "HH:mm:ss"
    return f
}()
private let healthy = NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ?
        NSColor(srgbRed:0.31,green:0.86,blue:0.68,alpha:1) :
        NSColor(srgbRed:0.01,green:0.43,blue:0.32,alpha:1)
}
private let caution = NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ?
        NSColor(srgbRed:1,green:0.83,blue:0.16,alpha:1) :
        NSColor(srgbRed:0.49,green:0.37,blue:0.01,alpha:1)
}
private let muted = NSColor.secondaryLabelColor
private let labels = areas.map(\.label) + ["Global proxy"]

private func text(_ parent:NSView, _ string:String, _ x:CGFloat, _ y:CGFloat, _ w:CGFloat,
                  _ size:CGFloat, _ weight:NSFont.Weight = .regular, _ color:NSColor = .labelColor,
                  _ right: Bool = false) -> NSTextField {
    let f = NSTextField(labelWithString: string)
    f.font = .systemFont(ofSize:size, weight:weight)
    f.frame = NSRect(x:x, y:y, width:w, height:ceil(size*1.6))
    f.maximumNumberOfLines = 1
    f.lineBreakMode = .byTruncatingTail
    f.textColor = color
    f.alignment = right ? .right : .left
    parent.addSubview(f)
    return f
}
private func icon(_ parent:NSView, _ x:CGFloat,_ y:CGFloat,_ side:CGFloat) -> NSImageView {
    let iv = NSImageView(frame:NSRect(x:x,y:y,width:side,height:side))
    iv.imageScaling = .scaleProportionallyDown
    parent.addSubview(iv)
    return iv
}


final class WinkView: NSView {
    var signal: Signal = .limited { didSet { needsDisplay = true } }
    var blink = false { didSet { needsDisplay = true } }
    override func draw(_ dirty: NSRect) {
        let c:NSColor = signal == .attention ? caution : signal == .critical ? .systemRed :
                        signal == .limited ? muted : .labelColor
        Artwork.wink(in:bounds.insetBy(dx:1,dy:1),flipped:isFlipped,
                     mode:blink && signal == .normal ? 4 : signal.rawValue,ink:.labelColor,accent:c)
    }
    func wink() {
        guard signal == .normal && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {return}
        blink = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.115) { [weak self] in self?.blink = false }
    }
}

final class EMIView: NSViewController {
    static let width: CGFloat = 368
    static let height: CGFloat = 350
    static let extensionHeight: CGFloat = 221
    private(set) var reviewSheet: ReviewPanel?
    private var inspect: NSButton!
    private var checkMac: NSButton!
    var choices = Choices() {
        didSet {
            guard isViewLoaded else { return }
            if reviewSheet == nil && linkSheet == nil { syncTools() }
        }
    }
    var requestCheck: (ReviewPage,@escaping (ReviewResult)->Void)->Void = {_,_ in}
    var cancelCheck: ()->Void = {}
    var saveChoices: (Choices)->Void = {_ in}
    var openPermissions: ()->Void = {}
    var openSystemSettings: ()->Void = {}
    var login = LoginControl()
    private var monitorTitle = Monitoring.State.waiting.title {
        didSet { reviewSheet?.monitorTitle = monitorTitle }
    }
    private func syncTools() {
        inspect.isHidden = !choices.shows(.links)
        checkMac.frame.origin.x = inspect.isHidden ? 182 : 69
    }
    private func switchToSheet(_ sheet: NSView) {
        for child in view.subviews where !child.isHidden && !(child is NSVisualEffectView) {
            hiddenForSheet.insert(ObjectIdentifier(child))
            child.isHidden = true
        }
        view.addSubview(sheet)
    }
    private func restorePanel() {
        for child in view.subviews where hiddenForSheet.contains(ObjectIdentifier(child)) {
            child.isHidden = false
        }
        hiddenForSheet.removeAll()
        syncTools()
        resize()
    }
    func dismissCheck() {
        guard let sheet = reviewSheet else { return }
        sheet.clear()
        sheet.removeFromSuperview()
        reviewSheet = nil
        restorePanel()
    }
    @objc func checkMyMac() { showCheck(.overview) }
    func showCheck(_ page: ReviewPage) {
        dismissLink()
        dismissCheck()
        setExpanded(false)
        let sheet = ReviewPanel(frame:NSRect(x:0,y:0,width:Self.width,height:516))
        sheet.onClose = { [weak self] in self?.dismissCheck() }
        sheet.onSettings = { [weak self] value in self?.choices = value; self?.saveChoices(value) }
        sheet.onPermissions = openPermissions
        sheet.onSystemSettings = openSystemSettings
        sheet.login = login
        sheet.monitorTitle = monitorTitle
        sheet.request = requestCheck
        sheet.cancel = cancelCheck
        reviewSheet = sheet
        switchToSheet(sheet)
        resize()
        sheet.start(choices,at:page)
    }
    private(set) var linkSheet: LinkSheet?
    var linkSignal: (LinkReview.Level?)->Void = {_ in}
    func dismissLink() {
        guard let sheet=linkSheet else { return }
        sheet.clear()
        sheet.removeFromSuperview()
        linkSheet=nil
        restorePanel()
    }
    private var hiddenForSheet = Set<ObjectIdentifier>()
    @objc func showLink() {
        guard linkSheet == nil, reviewSheet == nil, choices.shows(.links) else { return }
        setExpanded(false)
        let sheet = LinkSheet(frame:NSRect(origin:.zero,size:desiredSize))
        sheet.onClose = { [weak self] in self?.dismissLink() }
        sheet.onReview = { [weak self] in self?.linkSignal($0) }
        linkSheet=sheet
        switchToSheet(sheet)
        view.window?.makeFirstResponder(sheet.entry)
    }
    private let card = TintCard(frame:NSRect(x:16,y:50,width:336,height:72))
    private var headline: NSTextField!
    private var hint: NSTextField!
    private let face = WinkView(frame:NSRect(x:14,y:20,width:50,height:32))
    private var indicators: [NSImageView] = []
    private var values: [NSTextField] = []
    private var checked: NSTextField!
    private var usage: NSTextField!
    private var action: NSButton!
    private var acknowledge: NSButton!
    private var copyLogButton: NSButton!
    private var copyReset: DispatchWorkItem?
    var writeLog: (String) -> Bool = { JournalClipboard.write($0) }
    private var dismissButton: NSButton!
    private let events = NSScrollView(frame:NSRect(x:20,y:291,width:328,height:extensionHeight-51))
    private let eventText = NSTextView(frame:NSRect(x:0,y:0,width:328,height:extensionHeight-51))
    private var detailsTitle: NSTextField!
    private(set) var expanded = false
    private var bottom: [NSView] = []
    private var detailLines = [Session.DetailLine]()
    private var displayedEvent: Int?
    var review: () -> Void = {}
    var resize: () -> Void = {}
    var close: () -> Void = {}
    var showMenu: (NSButton) -> Void = {_ in}
    var desiredSize: NSSize {
        reviewSheet?.frame.size ?? NSSize(width: Self.width,height: Self.height + (expanded ? Self.extensionHeight : 0))
    }
    override func loadView() {
        let v = TopDown(frame:NSRect(origin:.zero,size:desiredSize))
        view = v
        v.wantsLayer = true
        v.layer?.cornerRadius = 19
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
        let backdrop = NSVisualEffectView(frame:v.bounds)
        backdrop.material = .popover
        backdrop.state = .active
        backdrop.blendingMode = .behindWindow
        backdrop.autoresizingMask = [.width,.height]
        v.addSubview(backdrop)
        _ = text(v,"EMI",18,13,58,19,.heavy)
        checkMac = NSButton(title:"Check My Mac",target:self,action:#selector(checkMyMac))
        checkMac.frame = NSRect(x:69,y:10,width:130,height:32)
        checkMac.toolTip = "Check startup files and proxy settings, then choose optional tools"
        v.addSubview(checkMac)
        inspect = NSButton(title:"Check link",target:self,action:#selector(showLink))
        inspect.frame=NSRect(x:206,y:10,width:109,height:32)
        inspect.toolTip="Review a web address locally without opening it"
        v.addSubview(inspect)
        syncTools()
        let more = NSButton(image:symbol("ellipsis.circle",17)!,target:self,action:#selector(options(_:)))
        more.isBordered = false
        more.frame = NSRect(x:320,y:9,width:32,height:32)
        more.toolTip = "More options"
        more.setAccessibilityLabel("More options")
        v.addSubview(more)
        v.addSubview(card)
        card.addSubview(face)
        headline = text(card, "Checking…",77,14,252,16,.semibold)
        hint = text(card, "Taking a local snapshot",77,39,252,12,.regular,muted)
        for i in labels.indices {
            let y = CGFloat(138+i*28)
            indicators.append(icon(v,18,y+1,15))
            let f = text(v,labels[i],41,y,191,13,.medium)
            f.toolTip = i < 3 ? (i==0 ? "~/Library/LaunchAgents" : areas[i].path) : "Global proxy settings only. No traffic inspection."
            values.append(text(v,"Checking",222,y+1,127,12,.medium,muted,true))
        }
        let rule = NSBox(frame:NSRect(x:18,y:251,width:332,height:1))
        rule.boxType = .separator
        v.addSubview(rule)
        events.drawsBackground = false
        events.hasVerticalScroller = true
        events.autohidesScrollers = true
        eventText.drawsBackground = false
        eventText.isEditable = false
        eventText.isSelectable = true
        eventText.isVerticallyResizable = true
        eventText.isHorizontallyResizable = false
        eventText.isAutomaticLinkDetectionEnabled = false
        eventText.isRichText = false
        eventText.isAutomaticDataDetectionEnabled = false
        eventText.allowsUndo = false
        eventText.textContainer?.widthTracksTextView = true
        eventText.textContainer?.lineFragmentPadding = 0
        eventText.textContainerInset = NSSize(width:0,height:3)
        eventText.font = .systemFont(ofSize:12)
        eventText.textColor = .labelColor
        events.documentView = eventText
        v.addSubview(events)
        events.isHidden = true
        detailsTitle = text(v,"SESSION DETAILS",18,265,124,10,.bold,muted)
        detailsTitle.isHidden = true
        copyLogButton = NSButton(title:"Copy log",target:self,action:#selector(copyLog))
        copyLogButton.controlSize = .small
        copyLogButton.bezelStyle = .rounded
        copyLogButton.frame = NSRect(x:143,y:257,width:91,height:29)
        copyLogButton.toolTip = "Copy all retained events and explanations as text on this Mac. Check filenames before sharing."
        copyLogButton.setAccessibilityHelp(copyLogButton.toolTip)
        copyLogButton.isHidden = true
        v.addSubview(copyLogButton)
        acknowledge = NSButton(title:"Mark reviewed",target:self,action:#selector(mark))
        acknowledge.bezelStyle = .rounded
        acknowledge.controlSize = .small
        acknowledge.frame = NSRect(x:235,y:257,width:121,height:29)
        acknowledge.toolTip = "Clear unread indicators and keep the session history"
        acknowledge.isHidden = true
        v.addSubview(acknowledge)
        checked = text(v,"",18,265,157,11.5,.medium,muted)
        usage = text(v,"",160,265,190,11.5,.regular,muted,true)
        usage.toolTip = "Cumulative CPU time and peak resident memory for EMI."
        action = NSButton(title:"Session details",target:self,action:#selector(details))
        action.bezelStyle = .rounded
        action.frame = NSRect(x:12,y:295,width:189,height:39)
        v.addSubview(action)
        dismissButton = NSButton(title:"Dismiss",target:self,action:#selector(hidePanel))
        dismissButton.bezelStyle = .rounded
        dismissButton.keyEquivalent = "\u{1B}"
        dismissButton.toolTip = "Hide this panel and keep monitoring (Esc)"
        dismissButton.frame = NSRect(x:204,y:295,width:152,height:39)
        v.addSubview(dismissButton)
        bottom = [checked,usage,action,dismissButton]
    }
    func opened() { face.wink() }
    @objc func hidePanel() { close() }
    @objc func options(_ sender:NSButton) { showMenu(sender) }
    @objc func mark() { review() }
    // Use the entire displayed journal, including lines above and below the viewport.
    // Never ask for a new snapshot, change a selection or mark events as reviewed.
    @objc private func copyLog() {
        guard expanded, reviewSheet == nil, linkSheet == nil, !copyLogButton.isHidden,
              !eventText.string.isEmpty else { return }
        let copied = writeLog("EMI  ·  " + detailsTitle.stringValue + "  ·  " + headline.stringValue
                              + "\n\n" + eventText.string)
        copyReset?.cancel()
        copyLogButton.title = copied ? "Copied" : "Copy failed"
        let reset = DispatchWorkItem { [weak self] in self?.resetCopyFeedback() }
        copyReset = reset
        DispatchQueue.main.asyncAfter(deadline:.now() + (copied ? 1.6 : 3), execute:reset)
    }
    private func resetCopyFeedback() {
        copyReset?.cancel()
        copyReset = nil
        copyLogButton.title = "Copy log"
    }
    @objc func details() { setExpanded(!expanded) }
    func setExpanded(_ value:Bool) {
        if expanded == value { return }
        expanded = value
        let delta: CGFloat = expanded ? Self.extensionHeight : -Self.extensionHeight
        for f in bottom { f.setFrameOrigin(NSPoint(x:f.frame.origin.x,y:f.frame.origin.y+delta)) }
        if !expanded {
            resetCopyFeedback()
            copyLogButton.isHidden = true
            eventText.string = ""
            displayedEvent = nil
            detailLines.removeAll()
        }
        events.isHidden = !expanded
        detailsTitle.isHidden = !expanded
        acknowledge.isHidden = true
        action.title = expanded ? "Hide details" : "Session details"
        resize()
    }
    func awaitFirstCheck(_ health: Monitoring.State) {
        monitorTitle = health.title
        guard linkSheet == nil, reviewSheet == nil else { return }
        _ = view
        let delayed = health == .delayed
        headline.stringValue = delayed ? "No check received" : "Starting monitoring…"
        hint.stringValue = delayed ? "If this persists, quit and reopen EMI." : health.title
        for field in values { field.stringValue = delayed ? "No result" : "Waiting" }
        checked.stringValue = delayed ? "Check delayed" : "Waiting…"
    }
    func display(_ snap:Snapshot, _ stamp:Date, _ session:Session, _ started:Date,
                 health: Monitoring.State = .active) {
        _ = view
        monitorTitle = health.title + " · " + timeOnly.string(from:stamp)
        guard linkSheet == nil, reviewSheet == nil else { return }
        let mode = health.signal(session.signal)
        let color:NSColor
        switch mode {
        case .normal: color = .labelColor
        case .limited: color = muted
        case .attention: color = caution
        case .critical: color = .systemRed
        }
        card.fill = mode == .normal ? muted : color
        face.signal = mode
        headline.textColor = color
        switch mode {
        case .normal: headline.stringValue = session.log.isEmpty ? "No changes observed" : "No pending changes"
        case .limited:
            switch health {
            case .delayed: headline.stringValue = "Checks delayed"
            case .unavailable: headline.stringValue = "Monitoring unavailable"
            case .waiting, .verifying: headline.stringValue = "Starting monitoring…"
            default: headline.stringValue = "Partial coverage"
            }
        case .attention: headline.stringValue = session.unread == 1 ? "1 alert to review" : "\(session.unread) alerts to review"
        case .critical: headline.stringValue = snap.readable == 0 ? "Monitoring unavailable" : "Check file permissions"
        }
        switch health {
        case .waiting: hint.stringValue = "Waiting for a check after wake"
        case .delayed: hint.stringValue = "No recent background check"
        case .verifying(let count): hint.stringValue = "\(count)/4 sources · Waiting for next check"
        case .active: hint.stringValue = "Monitoring · 4/4 · Since \(timeOnly.string(from:started))"
        default: hint.stringValue = "\(health.title) · Since \(timeOnly.string(from:started))"
        }
        hint.toolTip = health == .delayed ? "Last results shown. If this persists, quit and reopen EMI." : nil
        for i in labels.indices {
            let hasData: Bool
            var value = "Unavailable"
            if i < 3 {
                hasData = snap.tables[i] != nil
                if let n = snap.tables[i]?.count { value = "\(n) " + (n == 1 ? "entry" : "entries") }
            } else {
                hasData = snap.proxy != nil
                if let proxy = snap.proxy { value = proxy.active ? "Enabled" : "Off" }
            }
            let danger = session.criticalSources.contains(labels[i])
            let modified = session.pending.contains(labels[i])
            indicators[i].image = symbol(danger || modified ? "exclamationmark.circle.fill" : !hasData ? "minus.circle" : "circle.fill",(!hasData || modified || danger) ? 13 : 7)
            indicators[i].contentTintColor = danger ? .systemRed : modified ? caution : !hasData ? muted : .labelColor
            values[i].stringValue = value
            values[i].textColor = danger ? .systemRed : modified ? caution : muted
        }
        checked.stringValue = (health == .delayed || health == .waiting ? "Last result " : "Checked ") + timeOnly.string(from:stamp)
        var stats = rusage()
        if getrusage(RUSAGE_SELF,&stats) == 0 {
            let cpu = Double(stats.ru_utime.tv_sec+stats.ru_stime.tv_sec) +
                Double(Int(stats.ru_utime.tv_usec)+Int(stats.ru_stime.tv_usec))/1e6
            usage.stringValue = String(format:"CPU %.2f s  ·  Peak %.1f MiB",cpu,Double(stats.ru_maxrss)/1048576)
        }
        let entries = session.details(expanded: expanded)
        if detailLines != entries {
            resetCopyFeedback()
            let sameEvent = expanded && displayedEvent != nil && displayedEvent == session.log.first?.id
            let origin = events.contentView.bounds.origin
            let selected = eventText.selectedRange()
            let fragment = sameEvent && selected.length > 0 ? (eventText.string as NSString).substring(with:selected) : nil
            displayedEvent = expanded ? session.log.first?.id : nil
            detailLines = entries
            eventText.textStorage?.setAttributedString(formattedDetails(entries))
            if sameEvent {
                if let fragment {
                    let string = eventText.string as NSString
                    let match = string.range(of:fragment,options:.literal)
                    if match.location != NSNotFound && match == string.range(of:fragment,options:[.literal,.backwards]) {
                        eventText.setSelectedRange(match)
                    } else { eventText.setSelectedRange(NSRange(location:0,length:0)) }
                }
                events.contentView.scroll(to:origin)
                events.reflectScrolledClipView(events.contentView)
            } else { eventText.scrollToBeginningOfDocument(nil) }
        }
        acknowledge.isHidden = !expanded || session.unread == 0
        copyLogButton.isHidden = !expanded || session.log.isEmpty
        detailsTitle.stringValue = session.log.isEmpty ? "SESSION DETAILS" : "LATEST EVENTS · \(session.log.count)"
        action.title = expanded ? "Hide details" : (session.unread > 0 || mode == .critical) ? "View changes" : "Session details"
    }

    // Apply only local styles. The original, sanitized event remains selectable
    // plain text, with no automatic links or other actions.
    private func formattedDetails(_ lines: [Session.DetailLine]) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = 5
            var font = NSFont.systemFont(ofSize: 12)
            var color = NSColor.labelColor
            switch line.style {
            case .heading:
                font = .systemFont(ofSize: 13, weight: .semibold)
                color = caution
            case .nextStep:
                font = .systemFont(ofSize: 12, weight: .semibold)
            case .source:
                color = muted
                font = .systemFont(ofSize: 11)
                paragraph.paragraphSpacing = 12
            case .plain:
                paragraph.paragraphSpacing = 12
            case .explanation, .limit:
                break
            }
            let end = index == lines.count - 1 ? "" : "\n"
            output.append(NSAttributedString(string: line.text + end, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: paragraph
            ]))
        }
        return output
    }
}


// A manually invoked review. Keep the system's normal paste handling. There is
// no direct pasteboard access, URL handler or button to navigate to a site.
final class LinkSheet: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }
    let entry = NSSecureTextField()
    private let titleField = NSTextField(labelWithString: "")
    private let hostField = NSTextField(wrappingLabelWithString: "")
    private let explanation = NSTextField(wrappingLabelWithString: "")
    private(set) var result: LinkReview?
    var onClose: ()->Void = {}
    var onReview: (LinkReview.Level?)->Void = {_ in}
    required init?(coder:NSCoder){ fatalError("Programmatic view") }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        _ = text(self,"Check a link",18,16,226,18,.bold)
        let done=NSButton(title:"Done",target:self,action:#selector(closeSheet))
        done.frame=NSRect(x:272,y:10,width:82,height:32)
        done.keyEquivalent="\\u{1B}"
        addSubview(done)
        _ = text(self,"Private check on this Mac. Nothing opens.",18,48,334,12,.medium,muted)
        entry.frame=NSRect(x:18,y:75,width:234,height:26)
        entry.placeholderString="Paste a full web address"
        entry.setAccessibilityLabel("Web address for local review")
        entry.target=self
        entry.action = #selector(inspect)
        entry.delegate=self
        entry.isAutomaticTextCompletionEnabled=false
        entry.refusesFirstResponder=false
        addSubview(entry)
        let check=NSButton(title:"Check",target:self,action:#selector(inspect))
        check.frame=NSRect(x:255,y:70,width:99,height:35)
        addSubview(check)
        titleField.frame=NSRect(x:18,y:119,width:330,height:23)
        titleField.font = .systemFont(ofSize:14,weight:.semibold)
        addSubview(titleField)
        hostField.frame=NSRect(x:18,y:146,width:332,height:103)
        hostField.font = .monospacedSystemFont(ofSize:10.5,weight:.medium)
        hostField.lineBreakMode = .byCharWrapping
        hostField.maximumNumberOfLines=0
        hostField.baseWritingDirection = .leftToRight
        addSubview(hostField)
        explanation.frame=NSRect(x:18,y:252,width:332,height:64)
        explanation.font = .systemFont(ofSize:13)
        addSubview(explanation)
        _ = text(self,"No site lookup. Redirects and page content are unknown.",18,319,333,11,.regular,muted)
        clear()
    }
    func controlTextDidBeginEditing(_ obj:Notification) {
        if let editor = entry.currentEditor() as? NSTextView {
            editor.allowsUndo=false
            editor.isAutomaticLinkDetectionEnabled=false
            editor.isAutomaticDataDetectionEnabled=false
            editor.isAutomaticTextReplacementEnabled=false
            editor.isAutomaticSpellingCorrectionEnabled=false
            editor.isContinuousSpellCheckingEnabled=false
            editor.isAutomaticQuoteSubstitutionEnabled=false
            editor.isAutomaticDashSubstitutionEnabled=false
        }
    }
    func controlTextDidChange(_ obj:Notification) {
        resetOutput()
        if entry.stringValue.utf8.count > 4096 {
            entry.abortEditing()
            entry.stringValue = ""
            titleField.stringValue = "Link too long"
            explanation.stringValue = "EMI cleared the address. It exceeded the local check limit of 4,096 bytes."
            onReview(.unclear)
        }
    }
    private func resetOutput(){
        result=nil
        titleField.stringValue="Only the destination host will appear here."
        titleField.textColor = .secondaryLabelColor
        hostField.stringValue=""
        explanation.stringValue="Paste only a link you want to check. EMI will not save it to the session log."
        onReview(nil)
    }
    func clear() {
        entry.abortEditing()
        entry.stringValue=""
        resetOutput()
    }
    @objc func closeSheet(){ onClose() }
    @objc func inspect(){
        let r = LinkReview.check(entry.stringValue)
        entry.abortEditing()
        entry.stringValue=""
        result=r
        var headline:String
        switch r.level {
        case .unclear: headline="Cannot verify the address"
        case .ordinary: headline="Compare this host"
        case .review: headline="Check carefully"
        case .stop: headline="Misleading address"
        }
        if let port=r.port { headline += "  ·  Port " + String(port) }
        titleField.stringValue=headline
        titleField.textColor = r.level == .stop ? .systemRed : r.level == .ordinary ? .labelColor : caution
        hostField.stringValue=r.host
        explanation.stringValue=r.message
        onReview(r.level)
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
}
