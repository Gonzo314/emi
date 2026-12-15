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
check(about.contains("Example CPU") && about.contains("Example TCP") && about.contains("Remove EMI") && about.contains("Source.zip"),"transparency")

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
    case .about: reply(ReviewResult("EMI 2.7","Sample",about))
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
let switches = sheet.subviews.compactMap { $0 as? NSSwitch }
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
