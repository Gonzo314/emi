import Foundation
import Darwin

// The monitored folders and targets below are disposable fixtures. Never
// register a real task, launch a target, touch a receipt or query a user app.
private var count = 0
let unavailableTrust = Array(CommandLine.arguments.dropFirst()) == ["--expect-unavailable-trust"]
func expect(_ value: Bool,_ reason: String) {
    precondition(value,reason)
    count += 1
}
let base = Snapshot(tables:[[:],[:],[:]],proxy:ProxyInfo(active:false,digest:Data()))
let stamp = Date(timeIntervalSince1970:1_700_000_000)
let testEntry = Entry(identity:1,size:400,mode:0o100644,changeSec:1,changeNS:0)
func signed(_ id:String = "org.example.Helper", team:String = "EXAMPLE123",
            location:String = "Applications",timing:StartupFacts.Timing = .unknown) -> StartupResult {
    .signed(StartupFacts(team:team,identifier:id,product:"Helper",publisher:"Example Labs",location:location,timing:timing))
}
func submit(_ session:inout Session,_ stem:String,_ second:Double,_ area:Int = 0,added:Bool = true) -> StartupJob {
    let name = stem.hasSuffix(".plist") ? stem : stem + ".plist"
    var capture: StartupJob?
    let change = Change(label:areas[area].label,details:(added ? "Added  " : "Modified  ") + name,
                        startup:StartupCandidate(area:area,name:name,entry:testEntry,added:added))
    let alert = session.accept(base,[change],stamp.addingTimeInterval(second)) { capture = $0; return true }
    expect(alert,"original alert is immediate")
    return capture!
}
func text(_ s:Session) -> String { s.details(expanded:true).map(\.text).joined(separator:"\n") }
func eventTests() {
    var s = Session(), t = Tracker()
    var jobs = [StartupJob]()
    let collect: (StartupJob) -> Bool = { jobs.append($0); return true }
    var tables = base.tables
    var snap:Snapshot { Snapshot(tables:tables,proxy:base.proxy) }
    tables[1]?["existing.plist"] = testEntry
    s.accept(snap,t.take(snap),stamp,inspect:collect)
    for _ in 0..<1000 {
        s.accept(snap,t.take(snap),stamp,inspect:collect)
    }
    expect(jobs.isEmpty && s.log.isEmpty,"baseline and 1000 idle testEntrys cost no inspections")
    tables[2]?["org.example.one.plist"] = testEntry
    s.accept(snap,t.take(snap),stamp,inspect:collect)
    tables[0]?["other.name.plist"] = testEntry
    s.accept(snap,t.take(snap),stamp.addingTimeInterval(128),inspect:collect)
    expect(jobs.count == 2 && s.unread == 2 && s.log.count == 2,"queue by actual change")
    expect(s.mightJoin(jobs[1]) && !s.mightJoin(jobs[0]),"defer only the second motion")
    expect(s.finish(jobs[0],signed(location:"System Library",timing:.package)),"first")
    expect(s.finish(jobs[1],signed(location:"Your Library",timing:.file)),"second")
    expect(!s.finish(jobs[1],signed()),"ignore duplicate callback")
    let journal = text(s)
    expect(s.signal == .attention && s.unread == 1 && s.pending.count == 2 && s.log.count == 2,"one review with both flags and raw entries")
    expect(journal.contains("matching package") && journal.contains("2 startup entries added") &&
           journal.contains("Your Library and System Library") && journal.components(separatedBy:"signed by Example Labs").count == 2,"one summary")
    for item in s.log { expect(journal.components(separatedBy:item.line).count == 2,"each original line once") }
    expect(s.details(expanded:false).isEmpty,"no details rendered while hidden")
    s.markReviewed()
    expect(s.unread == 0 && s.signal == .normal && text(s) == journal,"history survives review")
    tables[0]?.removeAll()
    s.accept(snap,t.take(snap),stamp,inspect:collect)
    expect(jobs.count == 2 && s.unread == 1,"no inspection for a removal")
    tables[1]?["existing.plist"] = Entry(identity:2,size:100,mode:0o100644,changeSec:2,changeNS:0)
    s.accept(snap,t.take(snap),stamp,inspect:collect)
    expect(jobs.count == 3 && !jobs[2].candidate.added,"modification also inspected")
    var disabled = Session()
    let c = jobs[0].candidate
    let change = Change(label:areas[c.area].label,details:"Added  sample.plist",startup:c)
    disabled.accept(snap,[change],stamp)
    expect(disabled.unread == 1 && disabled.log[0].result == nil,"metadata-only path when off")
    var large = Session()
    var survived = [Int]()
    large.accept(snap,Array(repeating:change,count:38),stamp) { survived.append($0.id); return survived.count <= 6 }
    expect(survived == Array(15...38) && large.log.count == 24 && large.unread == 38,"skip evicted rows")
    expect(large.log.filter { $0.result == .busy }.count == 18 && text(large).contains("skipped"),"no hidden overflow")
    for (other,delta,add,name) in [(signed("org.other.Helper"),1.0,true,"b"),(signed(team:"OTHER00000"),1,true,"b"),
                                  (signed(),301,true,"b"),(signed(),-10,true,"b"),(signed(),2,false,"b"),
                                  (signed(),2,true,"a"),(.unverified,1,true,"b"),(.unsupported,1,true,"b"),
                                  (.changed,1,true,"b"),(.path,1,true,"b"),(.busy,1,true,"b")] {
        var m = Session()
        let x = submit(&m,"a",0), y = submit(&m,name,delta,added:add)
        m.finish(x,signed())
        m.finish(y,other)
        expect(m.unread == 2 && m.signal == .attention && !text(m).contains("2 startup entries"),"distinct events stay separate")
    }
    var filled = Session()
    for pos in [0,300] {
        let j = submit(&filled,"t" + String(pos),Double(pos))
        filled.finish(j,signed())
    }
    let filler = Change(label:areas[0].label,details:"Available again")
    filled.accept(base,Array(repeating:filler,count:22),stamp.addingTimeInterval(300))
    let newest = submit(&filled,"new",301)
    filled.finish(newest,signed())
    expect(filled.unread == 2 && filled.log.count == 24,"eviction cannot extend a group")
    let huge = Entry(identity:1,size:65537,mode:0o100644,changeSec:1,changeNS:0)
    let skip = Change(label:areas[0].label,details:"Added  huge.plist",
                      startup:StartupCandidate(area:0,name:"huge.plist",entry:huge,added:true))
    var budget = Session(), admitted = 0
    budget.accept(base,Array(repeating:skip,count:6)+[change],stamp) { _ in admitted += 1; return true }
    expect(admitted == 1 && budget.unread == 7 && budget.log.last?.result == .unsupported,"preserve the inspection budget")
    var v = Session()
    for delta in [0,300,301] {
        let job = submit(&v,"\(delta).plist",Double(delta))
        v.finish(job,signed())
    }
    expect(v.unread == 2,"window is bounded, no chain")
    let delayed = submit(&v,"delayed",302)
    v.markReviewed()
    let fresh = submit(&v,"fresh",303)
    v.finish(fresh,signed())
    v.finish(delayed,signed())
    expect(v.unread == 1 && text(v).contains("fresh"),"never group across review")
    let cancelled = submit(&v,"cancelled",304)
    v.cancelChecks()
    expect(!v.finish(cancelled,signed()) && !text(v).contains("Checking the startup"),"disable during check")
    let evicted = submit(&v,"evicted",305)
    for _ in 0..<25 { v.noteReference(stamp,changed:true,complete:true) }
    expect(!v.finish(evicted,signed()) && v.log.count == 24,"eviction")
    var unsafeTables = base.tables
    unsafeTables[2]?["wide.plist"] = Entry(identity:3,size:10,mode:0o100666,changeSec:2,changeNS:0)
    let risky = Snapshot(tables:unsafeTables,proxy:base.proxy)
    v.accept(risky,[],stamp)
    v.accept(risky,[],stamp.addingTimeInterval(5))
    v.markReviewed()
    expect(v.signal == .critical,"signature and review never suppress critical signal")
}
func ioTests() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("trial-\(UUID().uuidString)")
    let launch = root.appendingPathComponent("agents")
    let app = root.appendingPathComponent("apps")
    let version = app.appendingPathComponent("2.0")
    try fm.createDirectory(at:version,withIntermediateDirectories:true)
    try fm.createDirectory(at:launch,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:root) }
    let file = launch.appendingPathComponent("agent.plist")
    let binary = version.appendingPathComponent("Helper")
    let tag = app.appendingPathComponent("Current")
    let contents = Data([0xcf,0xfa,0xed,0xfe,1,2,3,4])
    func write(_ data: Data, _ out: URL) throws {
        try data.write(to:out)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:out.path)
    }
    try write(contents,binary)
    try fm.createSymbolicLink(atPath:tag.path,withDestinationPath:"2.0")
    let plist = try PropertyListSerialization.data(fromPropertyList:[
        "Label":"org.example.fixture","ProgramArguments":[tag.path+"/Helper","--background","--interval=12"]
    ] as [String:Any],format:.xml,options:0)
    try write(plist,file)
    var inspect = StartupInspection()
    inspect.folders = [Location(label:"Synthetic",path:launch.path)]
    inspect.receipts = root.appendingPathComponent("fake").path
    inspect.locations = [.init(path:app.path,label:"Test",personal:true)]
    func job(_ date:Date = Date()) -> StartupJob {
        StartupJob(id:1,candidate:StartupCandidate(area:0,name:file.lastPathComponent,
              entry:listEntries(launch.path)![file.lastPathComponent]!,added:true),observed:date)
    }
    var calls = 0
    let id = StartupSigner.Identity(publisher:"Example Labs",team:"EXAMPLE123",identifier:"org.example.Helper",product:"Helper")
    inspect.signer = { path in
        calls += 1
        expect(path == binary.path,"scoped alias resolution")
        return id
    }
    let first = job()
    let result = inspect.inspect(first)
    expect(result == signed(location:"Test",timing:.file),"real XML and a local version link")
    expect(inspect.inspect(job(stamp)) == signed(location:"Test"),"no invented receipt or file time")
    var real = inspect
    real.locations = [.init(path:"/usr/bin",label:"System")]
    real.signer = StartupSigner.verify
    let systemJob = try PropertyListSerialization.data(fromPropertyList:["Program":"/usr/bin/true"],format:.binary,options:0)
    try write(systemJob,file)
    if unavailableTrust {
        expect(real.inspect(job()) == .unverified,"do not attribute an unverified target to Apple")
    } else {
        guard case .signed(let facts) = real.inspect(job()) else { fatalError("offline Apple fixture") }
        expect(facts.publisher == "Apple" && facts.identifier == "com.apple.true","from plist through actual signature")
    }
    try write(plist,file)
    var s = Session()
    let item = submit(&s,"agent.plist",0)
    s.finish(item,result)
    expect(!text(s).contains(root.path) && !text(s).contains("--interval") && !text(s).contains("EXAMPLE123"),"private data excluded")
    try write(Data([1,2,3,4]),binary)
    expect(inspect.inspect(job()) == .unverified,"not Mach-O")
    try write(contents,binary)
    try fm.removeItem(at:tag)
    try fm.createSymbolicLink(atPath:tag.path,withDestinationPath:"../apps/2.0")
    expect(inspect.inspect(job()) == .path,"link escape")
    try fm.removeItem(at:tag)
    try fm.createSymbolicLink(atPath:tag.path,withDestinationPath:version.path)
    try fm.setAttributes([.posixPermissions:0o777],ofItemAtPath:binary.path)
    expect(inspect.inspect(job()) == .path,"writable target")
    try write(contents,binary)
    try write(Data(repeating:1,count:65537),file)
    expect(inspect.inspect(job()) == .unsupported && inspect.inspect(first) == .changed,"oversize and stale metadata")
    try fm.removeItem(at:file)
    try fm.createSymbolicLink(at:file,withDestinationURL:binary)
    expect(inspect.inspect(job()) == .unsupported,"source link")
    try fm.removeItem(at:file)
    try write(plist,file)
    expect(calls == 2,"refusals never reach verifier")
    inspect.signer = { _ in try! write(Data([1]),file); return id }
    expect(inspect.inspect(job()) == .changed,"source replacement during verification")
    try write(plist,file)
    inspect.signer = { _ in try! write(Data([1]),binary); return id }
    expect(inspect.inspect(job()) == .changed,"target replacement during verification")
    let receipt = try PropertyListSerialization.data(fromPropertyList:["PackageIdentifier":id.identifier,
        "InstallDate":stamp] as [String:Any],format:.binary,options:0)
    expect(StartupInspection.nearbyPackage(receipt,id:id.identifier,at:stamp.addingTimeInterval(600)),"exact identifier and nearby time")
    expect(!StartupInspection.nearbyPackage(receipt,id:"org.other.Helper",at:stamp),"unrelated install ignored")
    expect(!StartupInspection.nearbyPackage(receipt,id:id.identifier,at:stamp.addingTimeInterval(601)),"stale receipt")
}
func queueTests() {
    var s = Session()
    let job = submit(&s,"fake",0)
    var now = 100.0
    let budget = SignatureBudget()
    expect(budget.reserve(64*1024*1024,at:now) && !budget.reserve(1,at:159) && budget.reserve(1,at:160),"byte limit")
    let gate = DispatchSemaphore(value:0)
    var responses = 0
    let q = StartupQueue(check:{ _ in
        precondition(!Thread.isMainThread)
        _ = gate.wait(timeout:.now()+2)
        return .unverified
    },clock:{ now })
    q.deliver = { _,_ in responses += 1 }
    for _ in 0..<6 { expect(q.enqueue(job),"bounded burst") }
    for _ in 0..<1000 { precondition(!q.enqueue(job)) }
    q.cancel()
    expect(!q.enqueue(job),"reset cannot bypass the budget")
    now += 60
    expect(q.enqueue(job),"recovery")
    gate.signal()
    gate.signal()
    let deadline = Date().addingTimeInterval(3)
    while responses == 0 && deadline > Date() { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
    expect(responses == 1,"queued jobs cancelled and old in-flight response ignored")
}
signerFixtures()
plistFixtures()
eventTests()
try ioTests()
queueTests()
print("Startup context: \(count) checks passed.")
