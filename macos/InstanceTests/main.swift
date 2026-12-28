import AppKit
import Darwin

// Only use a temporary directory and copies of this CLI test. No EMI app,
// live process enumeration, Launch Services, or termination request.
let fm = FileManager.default
let args = CommandLine.arguments
if args.count == 3 && args[1] == "--compete" {
    let contender = InstanceLock(directory:URL(fileURLWithPath:args[2]))
    switch contender.acquire() {
    case .held: exit(0)
    case .busy: exit(10)
    case .unavailable: exit(11)
    }
}
let root = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("trial-\(UUID().uuidString)")
try fm.createDirectory(at:root,withIntermediateDirectories:false)
defer { try? fm.removeItem(at:root) }
var checks = 0
func check(_ value: Bool,_ message: String) {
    guard value else { fatalError(message) }
    checks += 1
}
func competitor() throws -> Int32 {
    let test = Process()
    test.executableURL = URL(fileURLWithPath:args[0])
    test.arguments = ["--compete",root.path]
    try test.run()
    test.waitUntilExit()
    return test.terminationStatus
}
var owner: InstanceLock? = InstanceLock(directory:root)
check(owner?.acquire() == .held,"first claim")
check(owner?.acquire() == .held,"idempotence")
let waiting = InstanceLock(directory:root)
check(waiting.acquire() == .busy,"second claim")
for _ in 0..<4 { check(try competitor() == 10,"other process cannot join") }
owner = nil
check(try competitor() == 0,"owner release")
check(waiting.acquire() == .held,"recovery after process exit")
let path = root.appendingPathComponent(".local.emi.instance.lock")
let data = try Data(contentsOf:path)
check(data.isEmpty,"no metadata on disk")
let other = root.appendingPathComponent("test")
try fm.createDirectory(at:other,withIntermediateDirectories:false)
let alias = other.appendingPathComponent(path.lastPathComponent)
try fm.createSymbolicLink(at:alias,withDestinationURL:path)
check(InstanceLock(directory:other).acquire() == .unavailable,"linked target refused")
try fm.removeItem(at:alias)
try Data("example".utf8).write(to:alias)
check(InstanceLock(directory:other).acquire() == .unavailable,"nonempty file refused")
let after = try Data(contentsOf:alias)
check(after == Data("example".utf8),"unrelated data unmodified")

for item in LegacyEMI.known {
    check(LegacyEMI.canReplace(item,expected:item.id,build:16),"archived version")
    check(!LegacyEMI.canReplace(item,expected:item.id,build:item.build),"never quit same build")
    check(!LegacyEMI.canReplace(item,expected:item.id,build:item.build-1),"never downgrade")
    check(!LegacyEMI.canReplace(item,expected:"org.example",build:16),"wrong ID")
    let wrong = LegacyEMI.Identity(item.id,item.build,String(repeating:"0",count:40))
    check(!LegacyEMI.canReplace(wrong,expected:item.id,build:16),"different signature")
}
check(!LegacyEMI.canReplace(nil,expected:"local.emi.development",build:16),"failure is not a match")
check(LegacyEMI.known.contains { $0.id == "local.emi.development.b10" && $0.build == 10 },"2.8 upgrade")
check(LegacyEMI.known.contains { $0.id == "local.emi.development.b11" && $0.build == 11 },"2.9 upgrade")
check(LegacyEMI.known.contains { $0.id == "local.emi.development.b12" && $0.build == 12 },"2.9.1 upgrade")
check(LegacyEMI.known.contains { $0.id == "local.emi.development.b13" && $0.build == 13 },"2.9.2 upgrade")
check(LegacyEMI.known.contains { $0.id == "local.emi.development.b14" && $0.build == 14 && $0.hash == "fc96b45d72617e01080e18c1899c77aeb3c50c8e" },"2.10 upgrade")
check(LegacyEMI.known.contains { $0.id == "local.emi.development.b15" && $0.build == 15 && $0.hash == "4bdb0c48b2988090cb78dba85350036c600476dd" },"2.11 build 15 upgrade")
check(!LegacyEMI.sameUser(getpid()),"never target self")
check(!LegacyEMI.sameUser(-1),"invalid PID")
func step(_ lock: InstanceLock.Result,_ prior: Bool = false,_ owner: Bool = false,
          timeout: Bool = false, waiting: Bool = false) -> Handoff.Step {
    Handoff.step(lock,prior:prior,replacingOwner:owner,timeout:timeout,waitingForExit:waiting)
}
check(step(.held) == .start,"clean launch")
check(step(.unavailable) == .warn,"failed guard")
check(step(.held,true) == .checkOlder,"check signatures before replacing")
check(step(.busy) == .wait && step(.busy,timeout:true) == .leave,"duplicate must exit")
check(step(.busy,true) == .wait,"non-owner must not issue quit")
check(step(.busy,true,true) == .checkOlder,"upgrade a cooperating owner")
check(step(.held,waiting:true) == .wait,"wait for actual exit")
check(step(.held,true,timeout:true,waiting:true) == .warn,"refusal cannot create a second item")
check(step(.busy,true,true,timeout:true) == .warn,"no forced exit")
for state in [InstanceLock.Result.held,.busy,.unavailable] {
    for prior in [true,false] { for owner in [true,false] { for timeout in [true,false] { for waiting in [true,false] {
        let start = step(state,prior,owner,timeout:timeout,waiting:waiting) == .start
        check(!start || (state == .held && !prior && !waiting),"invariant across all states")
        let quiet = Handoff.step(state,prior:prior,replacingOwner:owner,timeout:timeout,waitingForExit:waiting,quietStart:true)
        check(quiet == (state == .held && !prior && !waiting ? .start : .leave),"quiet launch never warns or replaces")
    }}}}
}
print("Single session:",checks,"checks passed, including independent process contention.")

// Local descriptors only. No sending or receiving Apple events.
let handoffChecks = checks
check(LaunchIntent.classify(nil,reopen:false) == .quiet,"unknown launch")
for again in [false,true] {
    func event() -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass:kCoreEventClass,eventID:again ? kAEReopenApplication : kAEOpenApplication,
            targetDescriptor:nil,returnID:Int16(kAutoGenerateReturnID),transactionID:Int32(kAnyTransactionID))
    }
    func quiet(_ e: NSAppleEventDescriptor) -> Bool { LaunchIntent.classify(e,reopen:again) == .quiet }
    check(!quiet(event()),"ordinary open or reopen")
    check(LaunchIntent.classify(event(),reopen:!again) == .quiet,"unexpected event")
    for key in [keyAELaunchedAsLogInItem,keyAELaunchedAsServiceItem] {
        let login = event()
        login.setParam(NSAppleEventDescriptor(enumCode:key),forKeyword:keyAEPropData)
        check(quiet(login),"login enum")
        let direct = event()
        direct.setParam(NSAppleEventDescriptor(boolean:true),forKeyword:key)
        check(quiet(direct),"direct marker")
        let nested = event()
        let properties = NSAppleEventDescriptor.record()
        properties.setDescriptor(NSAppleEventDescriptor(boolean:true),forKeyword:key)
        nested.setParam(properties,forKeyword:keyAEPropData)
        check(quiet(nested),"nested marker")
    }
    let restored = event()
    restored.setParam(NSAppleEventDescriptor(enumCode:kAEYes),forKeyword:keyAERestoreAppState)
    check(quiet(restored),"state restoration")
    restored.setParam(NSAppleEventDescriptor(enumCode:kAENo),forKeyword:keyAERestoreAppState)
    check(!quiet(restored),"no restoration")
    let hidden = event()
    hidden.setParam(NSAppleEventDescriptor(boolean:false),forKeyword:0x61617064)
    check(quiet(hidden),"no activation expected")
}
print("Launch classification:", checks - handoffChecks,"synthetic checks passed.")
