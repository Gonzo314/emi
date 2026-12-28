import AppKit

// No window or running EMI instance. No live collectors, Keychain, preferences or app launches.
let host = NSApplication.shared
let now = Date(timeIntervalSince1970:1_720_000_000)
let proxy = ProxyInfo(active:false,digest:Data())
let stable = Snapshot(tables:[[:],[:],[:]],proxy:proxy)
let gap = Snapshot(tables:[nil,[:],[:]],proxy:nil)
let entry = Entry(identity:1,size:9,mode:0o100666,changeSec:1,changeNS:0)
let issue = Snapshot(tables:[[:],["example.plist":entry],[:]],proxy:proxy)
var session = Session()
session.accept(stable,[],now)
var count = 0
func check(_ value: Bool, _ why: String) {
    guard value else { fatalError(why) }
    count += 1
}
func audit(_ s: Snapshot) -> ReviewResult { LocalAudit.report(s,session:session,reference:nil,now:now) }
check(audit(stable).body.contains("No saved reference"),"first check")
check(audit(gap).title.contains("Only part") && audit(gap).subtitle.contains("2 of 4"),"coverage")
check(audit(issue).title.contains("Permissions") && session.signal == .normal,"audit does not confirm")
check(LocalAudit.report(stable,session:session,reference:("Changed",true,true),now:now).title.contains("differs"),"different state")
check(LocalAudit.report(stable,session:session,reference:("Unavailable",false,false),now:now).title.contains("unavailable"),"missing key")
session.noteReference(now,changed:false,complete:true)
check(session.log.isEmpty,"known state")
session.noteReference(now,changed:true,complete:true)
check(session.signal == .attention && session.details(expanded:true).first?.text.contains("Mac memory") == true,"cross-launch note")
session.markReviewed()
session.noteReference(now,changed:false,complete:false)
check(session.signal == .attention && session.log.first?.line.contains("incomplete") == true,"unreadable memory")
session.accept(issue,[],now)
session.accept(issue,[],now.addingTimeInterval(6))
check(audit(issue).title.contains("active warning"),"active issue first")
for change in ["Added  a.plist","Removed  b.plist","Modified  c.plist","Unavailable","Available again"] {
    session.accept(stable,[Change(label:areas[0].label,details:change)],now)
    check(session.log.first?.explanation != nil,"explanation")
}
let about = LocalAudit.about(Choices(hidden:[.network]),saved:false,usage:"Example CPU",network:"Example TCP",count:2)
check(about.contains("Example CPU") && about.contains("Example TCP") && about.contains("Remove EMI") && about.contains("github.com/Gonzo314/emi"),"transparency")

let controller = EMIView()
_ = controller.view
controller.resize = { controller.view.setFrameSize(controller.desiredSize); controller.display(stable,now,session,now) }
controller.resize()
var requests = [ReviewPage]()
var late: ((ReviewResult)->Void)?
var saves = 0
var opens = 0
controller.saveChoices = { _ in saves += 1 }
controller.openPermissions = { opens += 1 }
controller.requestCheck = { page, reply in
    requests.append(page)
    switch page {
    case .overview: reply(audit(stable))
    case .tool(.resources):
        late = reply
    case .tool(.privacy): reply(ReviewResult("Who can access my data?","Sample","Example only"))
    case .about: reply(ReviewResult("EMI 2.11","Sample",about))
    default: reply(ReviewResult("Local data","Only here","Example entry\nSample line"))
    }
}
func tree(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(tree) }
func buttons(_ view: NSView) -> [NSButton] { tree(view).compactMap { $0 as? NSButton } }
func field(_ view: NSView) -> NSTextView? { tree(view).compactMap { $0 as? NSTextView }.first }
func click(_ view: NSView, _ title: String) {
    let b = buttons(view).first { $0.title == title }!
    check(b.sendAction(b.action,to:b.target),"button")
}
func label(_ view: NSView, _ title: String) -> Bool { tree(view).compactMap { $0 as? NSTextField }.contains { $0.stringValue == title } }
check(requests.isEmpty,"idle")
controller.checkMyMac()
let sheet = controller.reviewSheet!
check(requests == [.overview] && controller.desiredSize.height == 516,"one click audit only")
check(label(sheet,"Resources") && label(sheet,"Network") && label(sheet,"Privacy"),"optional checks visible")
sheet.show(.audit)
check(field(sheet)?.string.contains("Startup files") == true && requests.count == 1,"report reuses sample")
sheet.show(.tool(.resources))
sheet.show(.settings)
late?(ReviewResult("Stale","Stale","Private"))
check(field(sheet) == nil && !label(sheet,"Stale"),"stale response discarded")
let switches = sheet.subviews.compactMap { $0 as? NSSwitch }.filter { Tool(rawValue:$0.identifier?.rawValue ?? "") != nil }
check(switches.count == 4,"four choices")
for s in switches {
    s.state = .off
    check(s.sendAction(s.action,to:s.target),"switch")
}
check(saves == 4 && controller.choices.hidden.count == 4,"selection")
sheet.show(.overview)
check(!label(sheet,"Resources") && !label(sheet,"Network") && !label(sheet,"Privacy"),"hidden")
let before = requests
sheet.show(.tool(.network))
sheet.show(.tool(.resources))
sheet.show(.tool(.privacy))
check(requests == before,"disabled checks never dispatched")
sheet.show(.memory)
sheet.show(.save)
check(!requests.contains(.save),"save requires confirmation")
click(sheet,"Cancel")
check(!requests.contains(.save),"cancelled save")
sheet.show(.save)
click(sheet,"Save and compare")
check(requests.last == .save,"confirmed save")
sheet.show(.forget)
check(!requests.contains(.forget),"forget requires confirmation")
click(sheet,"Forget state")
check(requests.last == .forget,"confirmed forget")
sheet.show(.about)
let old = field(sheet)!
check(!old.isEditable && !old.isAutomaticLinkDetectionEnabled && old.string.contains("Remove EMI"),"safe text")
controller.dismissCheck()
check(old.string.isEmpty && controller.desiredSize.height == 350,"teardown")
controller.showLink()
check(controller.linkSheet == nil && buttons(controller.view).first { $0.title == "Check link" }!.isHidden,"link hidden")
controller.showCheck(.settings)
click(controller.reviewSheet!,"Reset tool choices")
check(controller.choices.hidden.isEmpty,"reset")
controller.reviewSheet!.show(.tool(.privacy))
check(opens == 0,"no automatic navigation")
click(controller.reviewSheet!,"Open Privacy & Security")
check(opens == 1,"explicit navigation simulated")
controller.dismissCheck()
controller.showLink()
check(controller.linkSheet != nil,"link restored")
controller.dismissLink()
print("Local review and settings:",count,"synthetic checks passed.")

// No ServiceManagement adapter is linked into this suite.
let priorCount = count
enum Rejection: Error { case denied }
var systemState = LoginStatus.off
var writes = [Bool]()
var reads = 0
var navigations = 0
var reject = false
var pending = false
var unchanged = false
let preferences = EMIView()
preferences.login = LoginControl(read:{ reads += 1; return systemState },change:{ value in
    writes.append(value)
    if reject { throw Rejection.denied }
    if !unchanged { systemState = value ? (pending ? .approval : .enabled) : .off }
},openSettings:{ navigations += 1 })
_ = preferences.view
preferences.resize = { preferences.view.setFrameSize(preferences.desiredSize) }
preferences.awaitFirstCheck(.waiting)
check(label(preferences.view,"Waiting for first check"),"starting")
preferences.awaitFirstCheck(.delayed)
check(label(preferences.view,"No check received"),"first sample failed")
check(reads == 0 && writes.isEmpty && navigations == 0,"idle never touches login service")
preferences.showCheck(.settings)
let settings = preferences.reviewSheet!
func control() -> NSSwitch {
    settings.subviews.compactMap { $0 as? NSSwitch }.first { $0.identifier?.rawValue == "Open at Login" }!
}
func flip(_ on: Bool) {
    let b = control()
    b.state = on ? .on : .off
    check(b.sendAction(b.action,to:b.target),"explicit choice")
}
func allFit(_ view: NSView) -> Bool {
    for label in tree(view).compactMap({$0 as? NSTextField}) where !label.isHiddenOrHasHiddenAncestor {
        if label.intrinsicContentSize.width > label.frame.width + 1 {
            print("Clipped label:",label.stringValue,label.intrinsicContentSize.width,label.frame.width)
            return false
        }
    }
    return true
}
check(label(settings,"Off") && reads == 1 && writes.isEmpty,"read on demand")
flip(true)
check(writes == [true] && control().state == .on && reads == 3 && label(settings,"On"),"system confirms")
let checkPublishers = settings.subviews.compactMap { $0 as? NSSwitch }.first { $0.identifier?.rawValue == "Startup publishers" }!
check(checkPublishers.state == .on && label(settings,"Startup publishers"),"local checks visible")
checkPublishers.state = .off
check(checkPublishers.sendAction(checkPublishers.action,to:checkPublishers.target),"disable extra reads")
check(!preferences.choices.publishers && writes == [true] && reads == 3,"independent of login and tools")
let staleSwitch = control()
let staleTool = settings.subviews.compactMap { $0 as? NSSwitch }.first {
    Tool(rawValue:$0.identifier?.rawValue ?? "") != nil
}!
click(settings,"Reset tool choices")
check(writes == [true] && control().state == .on,"reset never unregisters")
check(!preferences.choices.publishers,"tool reset preserves publisher choice")
checkPublishers.state = .on
_ = checkPublishers.sendAction(checkPublishers.action,to:checkPublishers.target)
staleTool.state = .off
_ = staleTool.sendAction(staleTool.action,to:staleTool.target)
check(!preferences.choices.publishers && preferences.choices.hidden.isEmpty,"discard detached switches")
staleSwitch.state = .off
_ = staleSwitch.sendAction(staleSwitch.action,to:staleSwitch.target)
check(writes == [true],"old controls inert")
reject = true
flip(false)
check(control().state == .on && label(settings,"Change failed. Check Login Items."),"failed removal")
reject = false
flip(false)
check(writes == [true,false,false] && control().state == .off,"disable confirmed")
unchanged = true
flip(true)
check(control().state == .off && label(settings,"Change unconfirmed. Check Login Items."),"no optimistic success")
unchanged = false
reject = true
flip(true)
check(control().state == .off && label(settings,"Change failed. Check Login Items."),"registration failure")
reject = false
pending = true
flip(true)
check(label(settings,"Off · Needs approval") && !control().isEnabled && control().state == .off,"pending is off")
let pendingWrites = writes
flip(true)
check(writes == pendingWrites && navigations == 0,"no workaround")
click(settings,"Login Items…")
check(navigations == 1 && writes == pendingWrites,"simulated navigation only")
click(settings,"Remove request")
check(writes == pendingWrites + [false] && systemState == .off && control().isEnabled,"cancel pending")
let confirmedWrites = writes
systemState = .enabled
flip(true)
check(writes == confirmedWrites && control().state == .on,"external change before click")
for status in LoginStatus.allCases {
    systemState = status
    settings.refreshLogin()
    check(label(settings,status.title) && allFit(settings),"system state and layout: \(status)")
    check(control().isHidden == (status == .unknown),"unavailable is not off")
    check(control().isEnabled == (status == .off || status == .enabled || status == .missing),"authorised paths")
}
let lastReads = reads
preferences.display(stable,now,session,now,health:.delayed)
check(tree(settings).compactMap { $0 as? NSTextField }.contains { $0.stringValue.hasPrefix("No recent background check") },"live status in Settings")
preferences.dismissCheck()
settings.refreshLogin()
check(reads == lastReads && writes == confirmedWrites && navigations == 1,"no automatic changes or polling")
print("Login settings:",count - priorCount,"isolated checks passed.")

// Regression: macOS could report notFound before the first registration.
// The UI and the write policy must agree, even with a changing system status.
let missingStart = count
for seen in LoginStatus.allCases {
    for current in LoginStatus.allCases {
        for desired in [false,true] {
            var requests = [Bool]()
            let service = LoginControl(read:{ current }, change:{ requests.append($0) })
            let answer = service.apply(desired,from:seen)
            let allowed = seen == current && (desired ? (seen == .missing || seen == .off) :
                (seen == .enabled || seen == .approval))
            check(requests == (allowed ? [desired] : []) && answer.status == current,"state changed before click")
        }
    }
}
func visible(_ page: ReviewPanel, _ title: String) -> Bool {
    buttons(page).contains { $0.title == title && !$0.isHiddenOrHasHiddenAncestor && $0.isEnabled }
}
func loginSwitch(_ page: ReviewPanel) -> NSSwitch {
    page.subviews.compactMap { $0 as? NSSwitch }.first { $0.identifier?.rawValue == "Open at Login" }!
}
func turnOn(_ button: NSSwitch) {
    button.state = .on
    check(button.sendAction(button.action,to:button.target),"real switch action")
}
for appearance in [NSAppearance.Name.aqua,.darkAqua] {
    for outcome in LoginStatus.allCases {
        for throwsError in [false,true] {
            var status = LoginStatus.missing
            var calls = [Bool]()
            var lookups = 0
            var opened = 0
            let screen = ReviewPanel(frame:NSRect(x:0,y:0,width:368,height:516))
            screen.appearance = NSAppearance(named:appearance)
            screen.login = LoginControl(read:{ lookups += 1; return status },change:{ [weak screen] value in
                calls.append(value)
                guard let screen else { fatalError("sheet released") }
                let button = loginSwitch(screen)
                check(!button.isEnabled && button.state == .off,"no optimistic On while registering")
                // Simulate foreground activation and a second action during the first.
                screen.refreshLogin()
                if calls.count == 1 { turnOn(button) }
                status = outcome
                if throwsError { throw Rejection.denied }
            },openSettings:{ opened += 1 })
            screen.start(Choices(),at:.settings)
            let toggle = loginSwitch(screen)
            check(label(screen,"Item not found") && visible(screen,"How to add…") && visible(screen,"Login Items…"),"missing controls")
            check(!toggle.isHidden && toggle.isEnabled && toggle.state == .off && allFit(screen),"missing switch visible")
            check(calls.isEmpty && lookups == 1 && opened == 0,"no implicit action")
            turnOn(toggle)
            check(calls == [true] && lookups == 3 && opened == 0,"exactly one request bracketed by reads")
            check(label(screen,outcome.title) && allFit(screen),"always use the system result")
            check(toggle.state == (outcome == .enabled ? .on : .off),"On requires enabled")
            check(visible(screen,"How to add…") == (outcome == .off || outcome == .missing),"no bypass")
            check(visible(screen,"Remove request") == (outcome == .approval),"only pending may cancel")
            if outcome == .missing {
                check(label(screen,throwsError ? "Couldn’t add EMI. See How to add…" : "Not confirmed. See How to add…"),"clear fallback")
                screen.refreshLogin()
                turnOn(toggle)
                check(!toggle.isEnabled && toggle.state == .off && calls == [true],"no retry on refresh or second tap")
                click(screen,"How to add…")
                let notes = field(screen)!
                check(notes.string.contains("don’t add another copy") && notes.string.contains("+ below Open at Login") &&
                      !notes.string.contains("~/Applications/EMI.app") && notes.string.contains("installed copy you opened") && notes.string.contains("click −"),"manual path and removal")
                check(!notes.isEditable && !notes.isAutomaticLinkDetectionEnabled && opened == 0 && calls == [true],"help is local")
                check(buttons(screen).filter { !$0.isHidden && !$0.title.isEmpty }.allSatisfy {
                    $0.intrinsicContentSize.width <= $0.frame.width && screen.bounds.contains($0.frame)
                },"help controls fit")
                click(screen,"Login Items…")
                click(screen,"Back to Settings")
                check(opened == 1 && calls == [true] && !loginSwitch(screen).isEnabled,"return cannot repeat")
                click(screen,"How to add…")
                status = .approval
                screen.refreshLogin()
                check(screen.page == .settings && visible(screen,"Remove request") && !visible(screen,"How to add…"),"withdraw stale advice")
            }
            screen.clear()
        }
    }
}
for changed in [LoginStatus.off,.enabled,.approval,.unknown] {
    var status = LoginStatus.missing
    var countWrites = 0
    let panel = ReviewPanel(frame:NSRect(x:0,y:0,width:368,height:516))
    panel.login = LoginControl(read:{ status },change:{ _ in countWrites += 1 })
    panel.start(Choices(),at:.settings)
    status = changed
    turnOn(loginSwitch(panel))
    check(label(panel,changed.title) && countWrites == 0,"stale request never writes")
    status = .missing
    panel.refreshLogin()
    status = changed
    click(panel,"How to add…")
    check(panel.page == .settings && label(panel,changed.title) && countWrites == 0,"stale help rechecks")
}
print("Missing login item:",count - missingStart,"isolated checks passed.")

let startCount = count
var pulse = Monitoring(start:20)
func sample(_ time: Double,_ n: Int,_ timer: Bool) {
    pulse.record(CheckTiming(periodic:timer,uptime:time),readable:n)
}
check(pulse.state(at:20) == .waiting && pulse.state(at:35) == .delayed,"no delivery")
sample(21,4,false)
check(pulse.state(at:21) == .verifying(4),"baseline insufficient")
sample(24,4,false)
check(pulse.state(at:24) == .verifying(4),"manual refresh insufficient")
sample(25,4,true)
check(pulse.state(at:25) == .active,"actual timer callback")
sample(30,2,true)
check(pulse.state(at:30) == .partial(2),"limited")
sample(31,0,false)
check(pulse.state(at:31) == .unavailable,"no sources")
sample(44,4,false)
check(pulse.state(at:45) == .delayed,"manual results cannot hide a stalled timer")
sample(46,4,true)
check(pulse.state(at:61) == .delayed,"delayed main queue cannot fake a fresh sample")
pulse = Monitoring(start:70)
sample(69,4,true)
check(pulse.state(at:71) == .waiting,"pre-wake results cannot certify recovery")
sample(72,3,false)
check(pulse.state(at:73) == .verifying(3),"wake refresh")
sample(75,4,true)
check(pulse.state(at:75) == .active,"recovered")
for state in [Monitoring.State.waiting,.verifying(4),.active,.partial(3),.unavailable,.delayed] {
    check(state.signal(.critical) == .critical && state.signal(.attention) == .attention,"keep warnings")
    check((state.signal(.normal) == .normal) == (state == .active),"no premature all clear")
    preferences.display(stable,now,Session(),now,health:state)
    check(allFit(preferences.view),"health text fits \(state)")
}
check(label(preferences.view,"Checks delayed"),"stale badge")
print("Background monitoring:",count - startCount,"synthetic checks passed.")

// No real probes or System Settings. Test generation, expiry and navigation.
let networkStart = count
for style in [NSAppearance.Name.aqua,.darkAqua] {
    let panel = ReviewPanel(frame:NSRect(x:0,y:0,width:368,height:516))
    panel.appearance = NSAppearance(named:style)
    var jobs = [ReviewPage]()
    var answer: ((ReviewResult) -> Void)?
    var opened = 0
    panel.request = { page, reply in jobs.append(page); answer = reply }
    panel.onSystemSettings = { opened += 1 }
    panel.start(Choices(hidden:[.network]),at:.tool(.network))
    for dest: ReviewPage in [.firewall(nil),.vpn,.connections,.compareFirewall] { panel.show(dest) }
    check(jobs.isEmpty && !label(panel,"Firewall"),"no hidden network checks")
    panel.start(Choices(),at:.tool(.network))
    check(jobs.isEmpty && label(panel,"Connections") && label(panel,"VPN & routes"),"opening menu is idle")
    panel.show(.firewall(false))
    check(jobs.isEmpty,"no implicit answer")
    panel.show(.firewall(nil))
    check(jobs == [.firewall(nil)] && opened == 0,"one explicit query")
    answer?(.snapshot("Example","Waiting",Date()))
    click(panel,"System Settings")
    check(opened == 1,"explicit navigation only")
    click(panel,"Compare…")
    check(jobs.count == 1 && panel.page == .compareFirewall,"comparison asks, never writes")
    click(panel,"I saw Off")
    check(jobs.last == .firewall(false),"separate fresh check")
    answer?(.snapshot("Application firewall · Off","Result",Date().addingTimeInterval(-61)))
    check(label(panel,"Firewall · Unknown") && field(panel)?.string.contains("expired") == true,"stale reply")
    click(panel,"Refresh")
    check(jobs.last == .firewall(nil),"no answer carried over")
    let oldReply = answer
    panel.show(.vpn)
    oldReply?(.snapshot("Stale","Discard me",Date()))
    check(jobs.last == .vpn && !label(panel,"Stale"),"stale source ignored")
    answer?(.snapshot("VPN & network paths","Routes\nSample",Date()))
    click(panel,"Check again")
    check(jobs.last == .vpn && jobs.count == 5,"explicit resample")
    panel.show(.connections)
    check(jobs.last == .connections,"keep process review separate")
    panel.clear()
    answer?(ReviewResult("Old connections","Stale","Discard me"))
    check(field(panel) == nil,"dismissal clears results")
}
print("Network panels:",count - networkStart,"checks passed.")
