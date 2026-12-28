import Foundation

// Fixed seed, fabricated data only. No live collectors or persistent stores.
private var seed: UInt64 = 211_016
private func next(_ limit: Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Int(seed >> 32) % limit
}
let start = Date(timeIntervalSince1970:1_700_000_000)
let proxy = ProxyInfo(active:false,digest:Data())
let blank = Snapshot(tables:[[:],[:],[:]],proxy:proxy)
let gap = Snapshot(tables:[nil,nil,nil],proxy:nil)
let safe = Entry(identity:1,size:300,mode:0o100644,changeSec:1,changeNS:0)
let names = ["Example","Δοκιμή","Demo App","\u{202e}Demo","試験","A\tB","👍","a\u{0301}"]
var tracker = Tracker()
var session = Session()
var expected = 0
_ = tracker.take(blank)
var table = Listing()
for i in 0..<20_000 {
    let n = next(256)
    let name = names[n % names.count] + "\(n).plist"
    if i.isMultiple(of:11) {
        let changes = tracker.take(gap)
        precondition(changes.allSatisfy { $0.details == "Unavailable" })
        session.accept(gap,changes,start,uptime:Double(i))
    }
    if table.removeValue(forKey:name) == nil { table[name] = safe }
    let snapshot = Snapshot(tables:[table,[:],[:]],proxy:proxy)
    let changes = tracker.take(snapshot)
    expected += 1
    let time = start.addingTimeInterval(Double(next(2000)-1000))
    session.accept(snapshot,changes,time,uptime:Double(i))
    precondition(session.unread == expected && session.log.count <= 24 && session.signal == .attention)
    precondition(tracker.take(snapshot).isEmpty)
    if i.isMultiple(of:31) {
        precondition(session.log.allSatisfy { !$0.line.contains("\t") && !$0.line.contains("\u{202e}") })
        session.markReviewed()
        expected = 0
        precondition(session.signal == .normal && session.unread == 0)
    }
}
print("20,000 changes, transient gaps, duplicate samples, clock shifts and review cycles passed.")
let full = Dictionary(uniqueKeysWithValues:(0..<1500).map { ("job-\($0).plist",safe) })
let burst = Snapshot(tables:[full,full,full],proxy:proxy)
var waves = Tracker()
var queue = Session()
_ = waves.take(blank)
for i in 0..<16 {
    let snapshot = i.isMultiple(of:2) ? burst : blank
    let events = waves.take(snapshot)
    precondition(events.count == 39 && events.reduce(0) { $0 + $1.count } == 4500)
    queue.accept(snapshot,events,start,uptime:Double(i))
    precondition(queue.log.count == 24 && queue.unread == 4500 * (i+1))
}
print("16 batches of 4,500 changes passed. 72,000 changes accounted for in 24 retained rows.")
let parts = ["x","%20","%2f","é","a.b","-","𝕒","8",":","#","?"," ","@","\u{200B}","/"]
for i in 0..<10_000 {
    autoreleasepool {
        let host = (0..<next(32)).map { _ in parts[next(parts.count)] }.joined()
        let input = "https://" + host + "/example?key=HIDDEN_SAMPLE_\(i)"
        let output = LinkReview.check(input)
        precondition(output == LinkReview.check(input))
        precondition(!output.host.contains("HIDDEN_SAMPLE") && !output.message.contains("HIDDEN_SAMPLE"))
        if output.level == .ordinary { precondition(!output.host.isEmpty) }
        let status = "Firewall is disabled. (State = 0)" + String(repeating:" ",count:next(48))
        let reading = FirewallReview.Reading.parse(Data(status.utf8),exit:Int32(next(2)),clean:next(2) == 0)
        let result = FirewallReview.assess(reading,at:start,now:start.addingTimeInterval(Double(next(121))),comparedWith:nil)
        precondition(result.state == .unknown)
        let first = UInt64(next(5000)), last = UInt64(next(5000))
        let packets = VPNSignals.activity([2:.init(received:first,sent:0)],[2:.init(received:last,sent:0)],indices:[2])
        if last < first { precondition(packets.contains("Unknown")) }
        else if last == first { precondition(packets.contains("No packet increase")) }
        else { precondition(packets.contains("· \(last-first) received")) }
    }
}
print("10,000 link, 10,000 firewall and 10,000 packet-counter cases passed.")
for i in 0..<2000 {
    try autoreleasepool {
        let target = "/Applications/Sample\(i).app/Contents/MacOS/Sample"
        let job = ["ProgramArguments":[target,"--example=\(i)"]]
        let bytes = try PropertyListSerialization.data(fromPropertyList:job,format:i.isMultiple(of:2) ? .binary : .xml,options:0)
        precondition(StartupPlist.executable(in:bytes) == target)
        let unsupported = ["ProgramArguments":[target,"--example","SYNTHETIC_\(i)"]]
        let extra = try PropertyListSerialization.data(fromPropertyList:unsupported,format:i.isMultiple(of:2) ? .binary : .xml,options:0)
        precondition(StartupPlist.executable(in:extra) == nil)
    }
}
print("2,000 direct and 2,000 unsupported job cases passed, evenly split between XML and binary plists.")
