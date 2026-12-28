import AppKit

// Only the panel handles Escape. No global keyboard monitor or event tap.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var hide: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { hide() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { hide() } else { super.keyDown(with:event) }
    }
}

final class EMIApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var item: NSStatusItem!
    private var window: FloatingPanel?
    private var body: EMIView?
    private var session = Session()
    private lazy var startup = StartupQueue()
    private var deferredMotion = Set<Int>()
    private let instance = InstanceCoordinator()
    private var requestedPanel = false
    private var monitoring = Monitoring(start:ProcessInfo.processInfo.systemUptime)
    private var health: Monitoring.State { monitoring.state(at:ProcessInfo.processInfo.systemUptime) }
    private var deadline: DispatchSourceTimer?
    private lazy var checks = LocalChecks()
    private var nextSheet: ReviewPage?
    private var linkState: LinkReview.Level?
    private var shownSignal: Signal {
        if session.signal == .critical || linkState == .stop { return .critical }
        if linkState == .review || linkState == .unclear { return .attention }
        return health.signal(session.signal)
    }
    private var data: (Snapshot, Date)?
    private var first: Date?
    private var menuOpen = false
    private var interaction = Interaction()
    private var isOpen: Bool { interaction.visible }
    private var menuChoice: Interaction.Request?
    private var lastSignal: Signal?
    private var wake: NSObjectProtocol?
    private var outsideClick: Any?
    private var darkInkOnLastDraw: Bool?
    private var lastMotion = Date.distantPast
    private var motion: Timer?
    private var anchor: NSRect = .zero

    func applicationDidFinishLaunching(_ note:Notification) {
        let intent = LaunchIntent.classify(NSAppleEventManager.shared().currentAppleEvent,reopen:false)
        // A background open may be an explicit upgrade. Never promote it to
        // the foreground. An intentional tray click or Finder reopen still works.
        instance.launch(quiet:intent == .quiet) { [weak self] in
            guard let self else { return }
            if intent == .manual && NSApp.isActive { self.requestedPanel = true }
            self.startMonitoring()
        }
    }

    // This one-shot deadline only fires if periodic callbacks stop. No extra
    // repeating poll and no wakeup for healthy background checks.
    private func armDeadline() {
        let remaining = monitoring.deadline - ProcessInfo.processInfo.systemUptime
        if remaining > 0 { deadline?.schedule(deadline:.now()+remaining) }
    }
    private func awaitChecks() {
        monitoring = Monitoring(start:ProcessInfo.processInfo.systemUptime)
        armDeadline()
        updateItem(newEvent:false)
        render()
    }
    private func startMonitoring() {
        item = NSStatusBar.system.statusItem(withLength:TrayMark.itemWidth)
        // A single target/action path on every supported version. Do not mix
        // this with a permanent item.menu or an expanded-interface delegate.
        if let button = item.button {
            button.target = self
            button.action = #selector(trayClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.isEnabled = true
        }
        let deadline = DispatchSource.makeTimerSource(queue:.main)
        self.deadline = deadline
        deadline.setEventHandler { [weak self] in
            guard let self else { return }
            if self.health != .delayed { self.armDeadline(); return }
            self.updateItem(newEvent:false)
            self.render()
        }
        deadline.activate()
        awaitChecks()
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,
              object:nil,queue:.main) { [weak self] _ in
            self?.awaitChecks()
            Watcher.shared.refresh()
        }
        startup.deliver = { [weak self] job, result in
            guard let self, self.checks.choices.publishers else { return }
            let deferred = self.deferredMotion.remove(job.id) != nil
            let before = self.session.unread
            let c = job.candidate
            let current = self.data?.0.tables[c.area]?[c.name]
            if self.session.finish(job,current == c.entry ? result : .changed) {
                if deferred && self.session.unread == before { self.updateItem(newEvent:true) }
                self.render()
            }
        }
        Watcher.shared.start { [weak self] snapshot, updates, time, timing in
            guard let self else { return }
            self.monitoring.record(timing,readable:snapshot.readable)
            if timing.periodic { self.armDeadline() }
            if self.first == nil {
                self.first = time
                self.checks.compareAtStart(snapshot) { [weak self] changed, complete in
                    guard let self, changed || !complete else { return }
                    self.session.noteReference(time,changed:changed,complete:complete)
                    self.updateItem(newEvent:changed)
                    self.render()
                }
            }
            self.data = (snapshot,time)
            let before = self.session.unread
            let fresh: Bool
            var admitted: StartupJob?
            if self.checks.choices.publishers && !updates.isEmpty {
                let queue = self.startup
                fresh = self.session.accept(snapshot,updates,time,uptime:timing.uptime) { job in
                    guard queue.enqueue(job) else { return false }
                    admitted = job
                    return true
                }
            } else {
                fresh = self.session.accept(snapshot,updates,time,uptime:timing.uptime)
            }
            var animate = fresh
            if let job = admitted, self.session.unread == before + 1,
               self.session.signal != .critical, self.session.mightJoin(job) {
                self.deferredMotion.insert(job.id)
                animate = false
            }
            self.updateItem(newEvent:animate)
            self.render()
        }
        if requestedPanel {
            requestedPanel = false
            handle(.open)
        }
    }
    private func render() {
        guard isOpen else { return }
        let status = health
        if let (snap,time) = data, let start = first {
            body?.display(snap,time,session,start,health:status)
        } else {
            body?.awaitFirstCheck(status)
        }
    }
    private func drawMark(_ dx:CGFloat) {
        guard let button = item.button else {return}
        let mode = shownSignal
        let dark = button.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        darkInkOnLastDraw = dark
        button.image = TrayMark.image(mode,dark:dark,offset:dx * TrayMark.travel / 2)
    }
    private func updateItem(newEvent:Bool) {
        guard let btn = item.button else {return}
        let mode = shownSignal
        let needsTheme = mode == .attention || mode == .critical
        let nowDark = needsTheme && btn.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        if mode != lastSignal || (needsTheme && nowDark != darkInkOnLastDraw) {
            motion?.invalidate()
            motion = nil
            lastSignal = mode
            drawMark(0)
        }
        let info:String
        switch session.signal {
        case .normal, .limited: info = ""
        case .attention: info = "Changes to review · "
        case .critical: info = "Review now · "
        }
        let linkInfo:String
        switch linkState {
        case .stop: linkInfo = "Link warning · "
        case .review, .unclear: linkInfo = "Review link · "
        default: linkInfo = ""
        }
        let summary = "EMI · \(linkInfo)\(info)\(health.title)"
        if btn.toolTip != summary { btn.toolTip = summary; btn.setAccessibilityLabel(summary) }
        guard newEvent, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              Date().timeIntervalSince(lastMotion) > 3 else {return}
        motion?.invalidate()
        lastMotion = Date()
        let offsets:[CGFloat] = [-1.0,-2.0,-1.0,1.0,2.0,1.0,0,-1.0,-2.0,-1.0,1.0,2.0,1.0,0]
        var frame = 0
        let timer = Timer(timeInterval:0.027,repeats:true) { [weak self] timer in
            guard let self, frame < offsets.count else { timer.invalidate();return }
            self.drawMark(offsets[frame])
            frame += 1
            if frame == offsets.count { timer.invalidate(); self.motion = nil }
        }
        motion = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    private func prepare() {
        guard window == nil else { return }
        let vc = EMIView()
        vc.login = .system
        vc.choices = checks.choices
        vc.requestCheck = { [weak self] page, reply in
            guard let self else { return }
            self.checks.request(page,session:self.session,completion:reply)
        }
        vc.cancelCheck = { [weak self] in self?.checks.cancel() }
        vc.saveChoices = { [weak self] selection in
            guard let self else { return }
            if self.checks.choices.publishers && !selection.publishers {
                self.startup.cancel()
                self.deferredMotion.removeAll()
                self.session.cancelChecks()
            }
            self.checks.update(selection)
        }
        vc.openPermissions = { [weak self] in self?.showPrivacySettings() }
        vc.openSystemSettings = { [weak self] in
            guard let self, self.checks.choices.shows(.network),
                  let page = self.body?.reviewSheet?.page, case .firewall = page else { return }
            let settings = URL(fileURLWithPath:"/System/Applications/System Settings.app")
            NSWorkspace.shared.openApplication(at:settings,configuration:.init(),completionHandler:nil)
        }
        _ = vc.view
        let panel = FloatingPanel(contentRect: NSRect(origin:.zero,size:vc.desiredSize),
              styleMask:[.borderless],backing:.buffered,defer:false)
        panel.title = "EMI"
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.transient,.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
        panel.delegate = self
        panel.hide = { [weak self] in self?.handle(.close) }
        vc.linkSignal = { [weak self] level in
            self?.linkState=level
            self?.updateItem(newEvent:false)
        }
        vc.review = { [weak self] in
            guard let self else { return }
            self.deferredMotion.removeAll()
            self.session.markReviewed()
            self.updateItem(newEvent:false)
            self.render()
        }
        vc.close = { [weak self] in self?.handle(.close) }
        vc.resize = { [weak self] in self?.position(); self?.render() }
        vc.showMenu = { [weak self] sender in self?.options(sender) }
        panel.contentViewController = vc
        body = vc
        window = panel
    }
    private func position() {
        guard let panel = window, let size = body?.desiredSize, isOpen else { return }
        let screen = item.button?.window?.screen ?? NSScreen.main
        guard let screen else { return }
        let safe = screen.visibleFrame.insetBy(dx:6,dy:5)
        let x = anchor.isEmpty ? safe.maxX - size.width : anchor.midX - size.width/2
        let top = anchor.isEmpty ? safe.maxY : min(anchor.minY - 5,safe.maxY)
        let f = NSRect(x:max(safe.minX,min(safe.maxX-size.width,x)).rounded(),
                       y:max(safe.minY,top-size.height).rounded(),width:size.width,height:size.height)
        panel.setFrame(f,display:true)
        panel.invalidateShadow()
    }
    @objc private func trayClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isMouse = event?.type == .leftMouseUp || event?.type == .rightMouseUp ||
                      event?.type == .leftMouseDown || event?.type == .rightMouseDown
        let right = event?.type == .rightMouseUp || event?.type == .rightMouseDown
        let control = isMouse && event?.modifierFlags.contains(.control) == true
        let count = isMouse ? (event?.clickCount ?? 1) : 1
        handle(.click(right:right, control:control, count:count))
    }

    private func handle(_ input: Interaction.Request) {
        let response = interaction.receive(input)
        switch response {
        case .ignore: return
        case .show, .showDetails:
            present(details: response == .showDetails)
        case .hide: hidePanel()
        case .menu:
            hidePanel()
            if let button = item.button { options(button) }
        }
    }

    private func present(details:Bool) {
        prepare()
        guard let panel = window else { return }
        if let button = item.button {
            anchor = button.window?.convertToScreen(button.convert(button.bounds,to:nil)) ?? .zero
        } else {
            anchor = .zero
        }
        if details { body?.dismissCheck(); body?.dismissLink(); body?.setExpanded(true) }
        position()
        render()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        if !panel.isVisible { panel.orderFrontRegardless() }
        body?.opened()
        // Re-opening from Finder and double-clicking must not duplicate observers.
        if isOpen && outsideClick == nil {
            let generation = interaction.generation
            // Only observe other-app mouse downs during this particular panel
            // presentation. The event, including its position and target, is unused.
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
                guard let self, !self.menuOpen else { return }
                self.handle(.outside(generation))
            }
        }
        Watcher.shared.refresh()
    }

    private func hidePanel() {
        if let m = outsideClick { NSEvent.removeMonitor(m); outsideClick = nil }
        window?.orderOut(nil)
        body?.dismissCheck()
        body?.dismissLink()
        body?.setExpanded(false)
    }

    private func dismissIfInactive() {
        guard isOpen, !menuOpen else { return }
        let generation = interaction.generation
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.menuOpen, !NSApp.isActive, self.window?.isKeyWindow != true else { return }
            self.handle(.outside(generation))
        }
    }
    func windowDidResignKey(_ notification:Notification) { dismissIfInactive() }
    func applicationDidResignActive(_ notification:Notification) { dismissIfInactive() }
    func applicationDidBecomeActive(_ notification:Notification) {
        body?.reviewSheet?.refreshLogin()
    }

    private func options(_ sender:NSButton) {
        guard !menuOpen else { return }
        let menu = NSMenu(title:"EMI")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
        let ver = NSMenuItem(title:"EMI \(version)  ·  Local only", action:nil,keyEquivalent:"")
        ver.isEnabled = false
        menu.addItem(ver)
        menu.addItem(.separator())
        menu.addItem(withTitle:"Open panel",action:#selector(openFromMenu),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Session details",action:#selector(detailsFromMenu),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Check My Mac",action:#selector(checkFromMenu),keyEquivalent:"").target = self
        menu.addItem(withTitle:"About my activity",action:#selector(aboutFromMenu),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Settings",action:#selector(settingsFromMenu),keyEquivalent:",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"Quit EMI",action:#selector(quit),keyEquivalent:"").target = self
        menuOpen = true
        menuChoice = nil
        nextSheet = nil
        let y = sender.isFlipped ? sender.bounds.maxY : sender.bounds.minY
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:y),in:sender)
        menuOpen = false
        if let choice = menuChoice {
            menuChoice = nil
            body?.dismissCheck()
            body?.dismissLink()
            handle(choice)
            if let nextSheet { body?.showCheck(nextSheet) }
        } else if isOpen {
            if NSApp.isActive { window?.makeKey() } else { handle(.close) }
        }
    }
    @objc private func openFromMenu() { menuChoice = .open }
    @objc private func detailsFromMenu() { menuChoice = .details }
    @objc private func checkFromMenu() { nextSheet = .overview; menuChoice = .open }
    @objc private func settingsFromMenu() { nextSheet = .settings; menuChoice = .open }
    @objc private func aboutFromMenu() { nextSheet = .about; menuChoice = .open }
    // Only the explicit button can open this fixed Apple pane. Never use user input or the default URL handler.
    private func showPrivacySettings() {
        guard checks.choices.shows(.privacy), body?.reviewSheet?.page == .tool(.privacy),
              let page = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy") else { return }
        let settings = URL(fileURLWithPath:"/System/Applications/System Settings.app")
        NSWorkspace.shared.open([page],withApplicationAt:settings,configuration:.init(),completionHandler:nil)
    }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    func applicationShouldOpenUntitledFile(_ sender:NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if LaunchIntent.classify(NSAppleEventManager.shared().currentAppleEvent,reopen:true) == .manual {
            if item == nil { requestedPanel = true } else { handle(.open) }
        }
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if isOpen { handle(.close) }
    }
    func applicationWillTerminate(_ notification:Notification) {
        deadline?.cancel()
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        motion?.invalidate()
        handle(.close)
    }
}

// AppKit dispatches a user-initiated Paste to the active editor. The app
// never polls or programmatically reads the general pasteboard.
// EMI is designed for an ordinary, unprivileged graphical login.
guard getuid() != 0, getuid() == geteuid() else { exit(EXIT_FAILURE) }
let app = NSApplication.shared
let mainMenu = NSMenu()
let edit = NSMenu(title:"Edit")
edit.addItem(withTitle:"Paste",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
edit.addItem(withTitle:"Select All",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
edit.addItem(withTitle:"Copy",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
let editItem=NSMenuItem(title:"Edit",action:nil,keyEquivalent:"")
mainMenu.addItem(editItem)
editItem.submenu=edit
app.mainMenu=mainMenu
let delegate = EMIApp()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()

