import AppKit

// Reusable sheet inside the existing panel. The view has no live collectors.
final class ReviewPanel: NSView {
    override var isFlipped: Bool { true }
    var onClose: () -> Void = {}
    var onSettings: (Choices) -> Void = { _ in }
    var onPermissions: () -> Void = {}
    var login = LoginControl()
    private var displayedLogin = LoginStatus.unknown
    private weak var loginSwitch: NSSwitch?
    private weak var loginStatus: NSTextField?
    private weak var loginHint: NSTextField?
    private weak var removeRequest: NSButton?
    private weak var addHelp: NSButton?
    private var changingLogin = false
    private var missingFeedback: String?
    private weak var monitor: NSTextField?
    var monitorTitle = "" { didSet { monitor?.stringValue = monitorTitle } }
    var request: (ReviewPage, @escaping (ReviewResult) -> Void) -> Void = { _,_ in }
    var cancel: () -> Void = {}
    private(set) var choices = Choices()
    private(set) var page = ReviewPage.overview
    private var generation = 0
    private var routes: [Int: () -> Void] = [:]
    private var backToMain = false
    private var audit: ReviewResult?
    private var resultText: NSTextView?
    private let muted = NSColor.secondaryLabelColor
    private var accent: NSColor { .controlAccentColor }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
    func start(_ selection: Choices, at initial: ReviewPage) {
        choices = selection
        missingFeedback = nil
        backToMain = initial != .overview
        show(initial)
    }
    func clear() {
        reset()
        audit = nil
    }
    private func reset() {
        generation &+= 1
        loginSwitch = nil
        monitor = nil
        cancel()
        resultText?.string = ""
        resultText = nil
        routes.removeAll()
        subviews.forEach { $0.removeFromSuperview() }
    }
    @discardableResult
    private func caption(_ parent: NSView, _ string: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
                         _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = .labelColor) -> NSTextField {
        let v = NSTextField(labelWithString: string)
        v.frame = NSRect(x:x,y:y,width:width,height:ceil(size*1.6))
        v.font = .systemFont(ofSize:size,weight:weight)
        v.maximumNumberOfLines = 1
        v.lineBreakMode = .byTruncatingTail
        v.textColor = color
        parent.addSubview(v)
        return v
    }
    private func wire(_ b: NSButton, _ action: @escaping () -> Void) {
        b.tag = routes.count + 1
        routes[b.tag] = action
        b.target = self
        b.action = #selector(tap(_:))
        addSubview(b)
    }
    @objc private func tap(_ sender: NSButton) {
        guard sender.superview === self, !sender.isHidden, sender.isEnabled else { return }
        routes[sender.tag]?()
    }
    private func button(_ title: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ action: @escaping () -> Void) {
        let b = NSButton(title:title,target:nil,action:nil)
        b.frame = NSRect(x:x,y:y,width:w,height:34)
        wire(b,action)
    }
    private func header(_ title: String) {
        let back = NSButton(image:NSImage(systemSymbolName:"chevron.left",accessibilityDescription:"Back")!,target:nil,action:nil)
        back.isBordered = false
        back.frame = NSRect(x:11,y:10,width:32,height:32)
        back.setAccessibilityLabel("Back")
        back.toolTip = "Back"
        wire(back) { [weak self] in self?.goBack() }
        caption(self,title,48,15,211,17,.bold)
        if page == .overview {
            button("Settings",257,9,99) { [weak self] in self?.show(.settings) }
        } else {
            button("Done",275,9,80) { [weak self] in self?.onClose() }
        }
    }
    private func goBack() {
        switch page {
        case .loginHelp: show(.settings)
        case .save, .forget: show(.memory)
        case .overview: onClose()
        default: if backToMain { onClose() } else { show(.overview) }
        }
    }
    private func row(_ title: String, _ sub: String, _ symbol: String, at y: CGFloat,
                     tool: Tool? = nil, action: (() -> Void)? = nil) {
        let box = TintCard(frame:NSRect(x:16,y:y,width:336,height:57))
        box.fill = muted
        addSubview(box)
        let iv = NSImageView(frame:NSRect(x:12,y:14,width:27,height:27))
        iv.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:17,weight:.medium))
        iv.contentTintColor = accent
        box.addSubview(iv)
        let w: CGFloat = tool == nil ? 261 : 226
        caption(box,title,48,8,w,13.4,.semibold)
        caption(box,sub,48,30,w,11.3,.regular,muted)
        if let tool {
            let b = NSSwitch(frame:NSRect(x:302,y:y+15,width:42,height:27))
            b.target = self
            b.action = #selector(toggle(_:))
            b.identifier = .init(tool.rawValue)
            b.state = choices.shows(tool) ? .on : .off
            b.setAccessibilityLabel(title)
            b.toolTip = sub
            addSubview(b)
        } else if let action {
            caption(box,"›",310,15,19,18,.medium,muted)
            let b = NSButton(title:"",target:nil,action:nil)
            b.isBordered = false
            b.frame = box.frame
            b.setAccessibilityLabel(title + ". " + sub)
            b.toolTip = sub
            wire(b,action)
        }
    }
    @objc private func toggle(_ sender: NSSwitch) {
        guard let id = sender.identifier?.rawValue, let tool = Tool(rawValue:id) else { return }
        if sender.state == .on { choices.hidden.remove(tool) } else { choices.hidden.insert(tool) }
        onSettings(choices)
    }
    private func settings() {
        let box = TintCard(frame:NSRect(x:16,y:54,width:336,height:102))
        box.fill = accent
        addSubview(box)
        caption(box,"Open at Login",12,10,113,14,.semibold)
        loginStatus = caption(box,"",129,12,149,11.5,.medium)
        loginHint = caption(box,"",12,37,313,12,.regular,muted)
        let control = NSSwitch(frame:NSRect(x:302,y:62,width:42,height:27))
        control.target = self
        control.action = #selector(toggleLogin(_:))
        control.identifier = .init("Open at Login")
        addSubview(control)
        loginSwitch = control
        loginItemsButton(at:114)
        let help = NSButton(title:"How to add…",target:nil,action:nil)
        help.frame = NSRect(x:174,y:114,width:172,height:34)
        help.toolTip = "Check for an existing entry and add this copy manually if needed."
        wire(help) { [weak self] in self?.show(.loginHelp) }
        addHelp = help
        let remove = NSButton(title:"Remove request",target:nil,action:nil)
        remove.frame = NSRect(x:174,y:114,width:172,height:34)
        wire(remove) { [weak self] in
            guard let self, self.displayedLogin == .approval else { return }
            self.changeLogin(false)
        }
        removeRequest = remove
        refreshLogin()
        caption(self,"Optional tools",19,169,152,14,.semibold)
        button("Reset tool choices",179,162,177) { [weak self] in
            guard let self else { return }
            self.choices = Choices()
            self.onSettings(self.choices)
            self.show(.settings)
        }
        for (i,t) in Tool.allCases.enumerated() {
            row(t.rawValue,t.description,t.symbol,at:200+CGFloat(i)*63,tool:t)
        }
        monitor = caption(self,monitorTitle,19,458,330,12,.medium)
        caption(self,"Quit EMI ends this session only.",19,479,330,11.5,.regular,muted)
    }
    private func loginItemsButton(at y: CGFloat) {
        button("Login Items…",21,y,141) { [weak self] in self?.login.openSettings() }
    }
    private func loginHelp() {
        let steps = """
        1   Check the list first
        Click Login Items… and look under Open at Login. If EMI is already there, don’t add another copy. Review any request for approval in macOS.

        2   Only if EMI is absent
        Click + below Open at Login. Select this same EMI.app and click Open. For a copy in your home Applications folder, choose
        ~/Applications/EMI.app

        3   Check or undo
        Check that EMI appears once. A manual entry may not change the switch here. To remove it, select that entry and click − in macOS.
        """
        document(ReviewResult("Add this copy manually","Only if the switch didn’t work",steps),bottom:449)
        loginItemsButton(at:464)
        button("Back to Settings",174,464,172) { [weak self] in self?.show(.settings) }
    }
    func refreshLogin() {
        guard !changingLogin else { return }
        if page == .loginHelp {
            if !login.read().canRequest { show(.settings) }
            return
        }
        guard page == .settings, loginSwitch != nil else { return }
        displayLogin(login.read())
    }
    private func displayLogin(_ status: LoginStatus, message: String? = nil) {
        displayedLogin = status
        // Keep the manual route available after an inconclusive add. A refresh
        // or a second tap in this same sheet must not submit another request.
        if status != .missing { missingFeedback = nil }
        let hint = message ?? missingFeedback ?? status.explanation
        loginSwitch?.isEnabled = status == .enabled || (status.canRequest && missingFeedback == nil)
        loginSwitch?.state = status == .enabled ? .on : .off
        loginSwitch?.isHidden = status == .unknown
        loginSwitch?.setAccessibilityLabel("Open at Login. " + status.title)
        loginSwitch?.toolTip = hint
        loginSwitch?.setAccessibilityHelp(hint)
        loginStatus?.stringValue = status.title
        loginHint?.stringValue = hint
        addHelp?.isHidden = !status.canRequest
        removeRequest?.isHidden = status != .approval
    }
    @objc private func toggleLogin(_ sender: NSSwitch) {
        guard sender === loginSwitch else { return }
        let enabled = sender.state == .on
        sender.state = displayedLogin == .enabled ? .on : .off
        guard sender.isEnabled, !sender.isHidden else { return }
        changeLogin(enabled)
    }
    private func changeLogin(_ enabled: Bool) {
        guard page == .settings, !changingLogin, let control = loginSwitch else { return }
        changingLogin = true
        defer { changingLogin = false }
        control.isEnabled = false
        removeRequest?.isEnabled = false
        addHelp?.isEnabled = false
        let result = login.apply(enabled,from:displayedLogin)
        guard control === loginSwitch else { return }
        if enabled && result.status == .missing { missingFeedback = result.message }
        removeRequest?.isEnabled = true
        addHelp?.isEnabled = true
        displayLogin(result.status,message:result.message)
    }

    private func overview(_ report: ReviewResult) {
        audit = report
        let box = TintCard(frame:NSRect(x:16,y:56,width:336,height:90))
        box.fill = accent
        addSubview(box)
        caption(box,report.title,14,11,308,15,.semibold)
        caption(box,report.subtitle,14,35,308,12,.medium,muted)
        caption(box,"View local report   ›",14,59,308,12.5,.semibold,accent)
        let b = NSButton(title:"",target:nil,action:nil)
        b.isBordered = false
        b.frame = box.frame
        b.setAccessibilityLabel("View local report")
        wire(b) { [weak self] in self?.show(.audit) }
        caption(self,"ONLY WHEN YOU ASK",19,161,330,10,.bold,muted)
        var y: CGFloat = 185
        for t in [Tool.resources, .network, .privacy] where choices.shows(t) {
            row(t.rawValue,t.description,t.symbol,at:y) { [weak self] in self?.show(.tool(t)) }
            y += 63
        }
        row("Mac memory",report.saved ? "Compare, replace or forget a saved state" : "Remember one state across restarts","clock.arrow.circlepath",at:y) { [weak self] in self?.show(.memory) }
        row("About my activity","What EMI checks, stores and uses","info.circle",at:y+63) { [weak self] in self?.show(.about) }
    }
    // Draw headings from report structure, never enable URL, attachment or drag actions.
    private func document(_ report: ReviewResult, bottom: CGFloat) {
        caption(self,report.title,19,59,330,15,.semibold)
        caption(self,report.subtitle,19,82,330,11.8,.medium,muted)
        let scroll = NSScrollView(frame:NSRect(x:19,y:114,width:330,height:bottom-114))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let v = NSTextView(frame:NSRect(origin:.zero,size:scroll.contentSize))
        v.drawsBackground = false
        v.isEditable = false
        v.isSelectable = true
        v.isRichText = false
        v.isAutomaticDataDetectionEnabled = false
        v.isAutomaticLinkDetectionEnabled = false
        v.allowsUndo = false
        v.isVerticallyResizable = true
        v.isHorizontallyResizable = false
        v.textContainer?.widthTracksTextView = true
        v.textContainer?.lineFragmentPadding = 0
        let text = NSMutableAttributedString()
        let blocks = report.body.components(separatedBy:"\n\n")
        for (i,block) in blocks.enumerated() {
            let lines = block.components(separatedBy:"\n")
            for (j,line) in lines.enumerated() {
                let heading = j == 0 && lines.count > 1
                let style = NSMutableParagraphStyle()
                style.lineSpacing = 2
                style.paragraphSpacing = j == lines.count-1 ? 12 : 4
                let end = (i == blocks.count-1 && j == lines.count-1) ? "" : "\n"
                text.append(NSAttributedString(string:line+end,attributes:[
                    .font:NSFont.systemFont(ofSize:13,weight:heading ? .semibold : .regular),
                    .foregroundColor:NSColor.labelColor, .paragraphStyle:style]))
            }
        }
        scroll.documentView = v
        v.textStorage?.setAttributedString(text)
        v.scrollToBeginningOfDocument(nil)
        resultText = v
        addSubview(scroll)
    }
    private func result(_ value: ReviewResult) {
        if page == .overview { overview(value); return }
        document(value,bottom:449)
        switch page {
        case .memory:
            button(value.saved ? "Replace…" : "Save state…",14,464,172) { [weak self] in self?.show(.save) }
            button("Forget…",193,464,158) { [weak self] in self?.show(.forget) }
        case .tool(.privacy):
            button("Refresh",12,464,97) { [weak self] in self?.show(.tool(.privacy)) }
            button("Open Privacy & Security",111,464,245) { [weak self] in self?.onPermissions() }
        case .audit, .tool, .about:
            button("Check again",98,464,172) { [weak self] in
                guard let self else { return }
                self.show(self.page == .audit ? .overview : self.page)
            }
        default: break
        }
    }
    private func confirm(_ operation: ReviewPage) {
        let saving = operation == .save
        let message = saving ?
            "Save one reference for automatic comparison next time EMI starts. This replaces any previous reference.\n\nWhat is saved\nEncrypted fingerprints of startup file names, file details and your proxy settings, plus the time. The key stays in your local Keychain. No event history or links.\n\nSave only a state you recognise. You can forget it at any time." :
            "This removes the saved reference and its local Keychain item. It cannot be undone.\n\nEMI will stop comparing across restarts. Session events stay in memory until you quit. Your Mac settings will not change."
        document(ReviewResult(saving ? "Remember this Mac" : "Remove the saved state", "Your choice  ·  This Mac only",message),bottom:449)
        button("Cancel",13,464,146) { [weak self] in self?.show(.memory) }
        button(saving ? "Save and compare" : "Forget state",170,464,185) { [weak self] in self?.load(operation) }
    }

    func show(_ destination: ReviewPage) {
        if destination == .loginHelp {
            guard page == .settings, !changingLogin, displayedLogin.canRequest else { return }
            let current = login.read()
            guard current == displayedLogin else { displayLogin(current); return }
        }
        if case .tool(let tool) = destination, !choices.shows(tool) || tool == .links { return }
        if destination == .audit && audit == nil { return }
        reset()
        page = destination
        header(page.title)
        switch page {
        case .settings: settings()
        case .loginHelp: loginHelp()
        case .audit: if let audit { result(audit) }
        case .save, .forget: confirm(page)
        default: load(page)
        }
    }
    private func load(_ operation: ReviewPage) {
        let changing = operation == .save || operation == .forget
        if changing {
            reset()
            audit = nil
            page = .memory
            header(page.title)
        }
        let status = caption(self,changing ? "Updating Mac memory…" : "Checking on this Mac…",20,74,330,14,.medium,muted)
        let token = generation
        request(operation) { [weak self,weak status] value in
            guard let self, self.generation == token else { return }
            status?.removeFromSuperview()
            self.result(value)
        }
    }
}
