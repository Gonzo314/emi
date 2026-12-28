import Foundation

// All data is synthetic. No real file, directory, proxy or app is queried.
private let off = ProxyInfo(active: false, digest: Data())
private let on = ProxyInfo(active: true, digest: Data([1]))
private let baseline = Snapshot(tables: [[:], [:], [:]], proxy: off)
private let unavailable = Snapshot(tables: [nil, nil, nil], proxy: nil)
private let partial = Snapshot(tables: [[:], nil, [:]], proxy: off)
private let changedProxy = Snapshot(tables: [[:], [:], [:]], proxy: on)
private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func fixture(_ index: Int = 1, mode: UInt16 = 0o100666, inode: UInt64 = 10,
                     name: String = "fixture.plist") -> Snapshot {
    var tables = baseline.tables
    tables[index] = [name: Entry(identity: inode, size: 32, mode: mode, changeSec: 1, changeNS: 0)]
    return Snapshot(tables: tables, proxy: off)
}

private var checks = 0
private func check(_ ok: Bool, _ why: String) {
    guard ok else { fatalError(why) }
    checks += 1
}

private extension Session {
    func detailText(expanded: Bool) -> String {
        details(expanded: expanded).map(\.text).joined(separator: "\n")
    }
}

private struct Run {
    var session = Session()
    var tracker = Tracker()
    @discardableResult
    mutating func take(_ sample: Snapshot, _ seconds: Double) -> Bool {
        session.accept(sample, tracker.take(sample), epoch.addingTimeInterval(seconds))
    }
}

do {
    var r = Run()
    check(!r.take(baseline, 0) && r.session.signal == .normal, "baseline")
    check(!r.take(partial, 1) && r.session.signal == .limited, "partial")
    check(!r.take(baseline, 2) && r.session.signal == .normal, "recovery")
    check(r.session.log.count == 2 && r.session.log[0].line.contains("Available again"), "availability log")
    check(r.session.pending.isEmpty && r.session.unread == 0, "availability is informational")
    check(r.take(changedProxy, 3) && r.session.signal == .attention, "proxy change")
    check(r.session.pending == ["Global proxy"] && r.session.unread == 1, "source label")
    check(!r.take(changedProxy, 4) && r.session.signal == .attention, "no repeat")
    check(r.take(baseline, 5) && r.session.unread == 2, "fresh change on pending source")
    check(!r.take(partial, 6) && r.session.signal == .attention, "partial cannot dismiss attention")
    let history = r.session.log
    r.session.markReviewed()
    check(r.session.pending.isEmpty && r.session.unread == 0 && r.session.signal == .limited, "review partial")
    check(r.session.log == history, "history survives review")
    check(!r.take(baseline, 7) && r.session.signal == .normal, "reviewed recovery")
    check(r.take(fixture(0), 8) && r.session.signal == .attention, "new event after review")
    check(!r.take(fixture(0), 20) && r.session.signal == .attention, "user files cannot trigger critical")
    r.session.markReviewed()
    check(r.session.signal == .normal, "review normal")
}

do {
    var r = Run()
    check(!r.take(unavailable, 0) && r.session.signal == .limited, "offline baseline")
    check(!r.take(unavailable, 12) && r.session.signal == .limited, "need three samples")
    check(!r.take(partial, 13) && r.session.signal == .limited, "interruption")
    check(!r.take(unavailable, 14) && !r.take(unavailable, 19), "counter reset")
    check(!r.take(unavailable, 23.99) && r.session.signal == .limited, "too early")
    check(r.take(unavailable, 24) && r.session.signal == .critical, "outage threshold")
    check(r.session.pending.count == 4 && r.session.unread == 1, "one outage")
    check(r.session.log.first?.line.contains("10 seconds") == true, "outage reason")
    check(!r.take(unavailable, 25), "no repeated alert")
    check(!r.take(baseline, 26) && r.session.signal == .attention, "outage pending after recovery")
    r.session.markReviewed()
    check(r.session.signal == .normal && r.session.criticalReason == nil, "cleared outage")
    r.take(unavailable, 27)
    r.take(unavailable, 32)
    check(r.take(unavailable, 37), "second outage")
    r.session.markReviewed()
    check(r.session.signal == .critical && !r.take(unavailable, 40), "review cannot clear outage")
    check(!r.take(partial, 41) && r.session.signal == .limited, "reviewed outage ends")
}

do {
    var r = Run()
    check(!r.take(fixture(), 0) && !r.take(fixture(), 4.99), "first observation only")
    check(r.take(fixture(), 5) && r.session.signal == .critical, "write bit threshold")
    check(r.session.log.first?.line.contains("fixture.plist") == true, "file name in history")
    check(r.session.pending == [areas[1].label] && r.session.unread == 1, "affected folder")
    r.session.markReviewed()
    check(!r.take(fixture(), 10) && r.session.signal == .critical, "active issue stays critical")
    check(!r.take(partial, 11) && r.session.signal == .critical, "failed read cannot clear confirmed file")
    check(r.session.criticalReason?.contains("recheck") == true, "unknown state is explicit")
    check(!r.take(fixture(), 12) && r.session.signal == .critical, "recheck does not alert again")
    check(r.take(fixture(mode: 0o100644), 13) && r.session.signal == .attention, "fix is a new change")
    r.session.markReviewed()
    check(r.session.signal == .normal, "issue cleared")
    check(r.take(fixture(), 14) && r.session.signal == .attention, "new modification")
    check(r.take(fixture(inode: 20), 19) && r.session.signal == .attention, "replacement resets file evidence")
    check(!r.take(partial, 20) && !r.take(fixture(inode: 20), 24), "gap resets evidence")
    check(r.take(fixture(inode: 20), 29) && r.session.signal == .critical, "reconfirmed")
    check(r.take(baseline, 30) && r.session.signal == .attention, "removal")
}

do {
    for snapshot in [fixture(0), fixture(mode: 0o120777), fixture(mode: 0o040777),
                     fixture(mode: 0o100664), fixture(name: "demo.txt")] {
        var r = Run()
        r.take(snapshot, 0)
        check(!r.take(snapshot, 15) && r.session.signal == .normal, "scope and file type")
    }
    let s = fixture(2, name: "sample\n\u{202e}.PLIST")
    var r = Run()
    r.take(s, 1)
    check(r.take(s, 6) && r.session.signal == .critical, "second system location")
    check(r.session.log.first?.line.contains("sample??.PLIST") == true, "sanitized log")
    check(r.session.criticalReason?.contains("sample??.PLIST") == true, "sanitized reason")
}

do {
    var session = Session()
    for n in 1...31 {
        let change = Change(label: "Global proxy", details: "Change \(n)")
        check(session.accept(baseline, [change], epoch.addingTimeInterval(Double(n))), "new event")
    }
    check(session.log.count == 24 && session.unread == 31, "bounded history, independent unread count")
    check(session.log.first?.line.hasSuffix("Global proxy  ·  Change 31") == true, "newest first")
    check(session.log.last?.line.hasSuffix("Change 8") == true, "oldest dropped")
    let stamp = session.log[0].line.prefix(19)
    check(stamp.prefix(10).split(separator: "-").count == 3 &&
          stamp.suffix(8).split(separator: ":").count == 3, "local date and clock")
}

do {
    var r = Run()
    var tables = baseline.tables
    for i in [1,2] { tables[i] = fixture(i, name: "private-\(i).plist").tables[i] }
    let both = Snapshot(tables: tables, proxy: off)
    r.take(both, 0)
    r.take(both, 5)
    check(r.session.criticalSources == [areas[1].label, areas[2].label], "two independent sources")
    check(r.session.detailText(expanded: true).contains("private-1.plist") && r.session.detailText(expanded:true).contains("private-2.plist"),"multiple reasons")
    check(r.session.detailText(expanded: false).isEmpty,"no hidden detail text")
    r.session.markReviewed()
    check(r.session.criticalSources.count == 2 && r.session.signal == .critical, "review does not conceal issues")
    tables[1] = [:]
    r.take(Snapshot(tables: tables,proxy:off),10)
    check(r.session.criticalSources == [areas[2].label], "resolve one at a time")
}

do {
    var r = Run()
    r.take(baseline, 0)
    let e = Entry(identity:1,size:2,mode:0o100644,changeSec:1,changeNS:0)
    let files = Dictionary(uniqueKeysWithValues: (1...20).map { ("test-\($0).plist",e) })
    r.take(Snapshot(tables:[files,[:],[:]],proxy:off), 10)
    check(r.session.unread == 20 && r.session.log.count == 13,"count changes independently of summary rows")
    check(r.session.detailText(expanded:true).contains("8 more changes"),"summarise overflow")
    check(r.session.detailText(expanded:true).contains("recent installs"),"explain without naming an actor")
    check(r.session.detailText(expanded:false).isEmpty,"collapse hides names")
    r.session.markReviewed()
    check(!r.session.detailText(expanded:true).contains("recent installs"),"review clears suggestion")
}

do {
    var r = Run()
    for t in [0.0,5,10] { r.take(unavailable,t) }
    r.take(baseline,11)
    check(r.session.detailText(expanded:true).contains("Monitoring resumed"),"gap recovery")
    check(!r.session.detailText(expanded:true).contains("VPN"),"outage alone is not a proxy change")
    r.take(changedProxy,12)
    check(r.session.detailText(expanded:true).contains("VPN"),"explain actual proxy change")
    check(r.session.detailText(expanded:false).isEmpty,"closed proxy log")
}
// Synthetic observations only. Do not query an installed updater or read a plist.
private let wake = "com.google.GoogleUpdater.wake.plist"
private func task(_ inode: UInt64, _ time: Int = 1, index: Int = 0, name: String = wake,
                  mode: UInt16 = 0o100644) -> Snapshot {
    var tables = baseline.tables
    tables[index] = [name: Entry(identity: inode, size: 32, mode: mode, changeSec: time, changeNS: 0)]
    return Snapshot(tables: tables, proxy: off)
}

do {
    var r = Run()
    check(!r.take(task(10), 0) && r.session.log.isEmpty, "no hint for an existing baseline")
    check(r.take(task(10, 2), 1), "metadata-only change")
    check(r.session.log.count == 1 && r.session.log[0].hint == .googleUpdater, "hint on the event")
    check(r.session.pending == [areas[0].label] && r.session.signal == .attention && r.session.unread == 1,
          "name does not change alert severity or count")
    let rows = r.session.details(expanded: true)
    check(rows.map(\.style) == [.heading, .explanation, .limit, .nextStep, .source], "one self-contained explanation")
    check(rows[0].text.contains("Name match only") && rows[2].text.contains("verified"), "explicit uncertainty")
    check(rows[4].text.hasSuffix("User launch agents  ·  Modified  " + wake), "preserve raw event label")
    check(!r.take(task(10, 2), 2) && r.session.log.count == 1, "stable sample never duplicates explanation")
    r.session.markReviewed()
    check(r.session.signal == .normal && r.session.details(expanded: true) == rows, "review retains event context")
    check(r.session.details(expanded: false).isEmpty, "closed details never expose the hint")
    check(r.take(task(11, 2), 3) && r.session.log[0].hint == .googleUpdater, "same name, new identity")
    for t in 4...27 { r.take(t.isMultiple(of: 2) ? baseline : changedProxy, Double(t)) }
    check(r.session.log.count == 24 && !r.session.detailText(expanded: true).contains("Google Updater"),
          "hint expires with its event")
}

do {
    var r = Run()
    r.take(baseline, 0)
    r.take(task(1), 1)
    r.take(baseline, 2)
    check(r.session.log.count == 2 && r.session.log.allSatisfy { $0.hint == nil }, "no modification hint on add or removal")
    for index in [1, 2] {
        var wrong = Run()
        wrong.take(task(1, index: index), 0)
        check(wrong.take(task(2, index: index), 1) && wrong.session.log[0].hint == nil, "wrong folder")
    }
    for name in [wake.lowercased(), "prefix." + wake, wake + ".plist", "com.google.G\u{043e}ogleUpdater.wake.plist",
                 "com.google.GoogleUpdater.wake\u{202e}.plist", "com.google.GoogleUpdater.wake.system.plist"] {
        var wrong = Run()
        wrong.take(task(1, name: name), 0)
        check(wrong.take(task(2, name: name), 1) && wrong.session.log[0].hint == nil, "reject near match")
    }
    for (before, after): (UInt16, UInt16) in [(0o120777, 0o100644), (0o100644, 0o120777), (0o040755, 0o040755)] {
        var wrong = Run()
        wrong.take(task(1, mode: before), 0)
        check(wrong.take(task(2, mode: after), 1) && wrong.session.log[0].hint == nil, "reject nonregular entry")
    }
}

do {
    var r = Run()
    r.take(task(1), 0)
    r.take(Snapshot(tables: [nil, [:], [:]], proxy: off), 1)
    r.take(task(2), 2)
    check(r.session.log[0].hint == .googleUpdater && r.session.log[1].line.contains("Available again"),
          "compare with last readable sample, preserving gap events")
    var tables = task(2).tables
    tables[1] = fixture().tables[1]
    r.take(Snapshot(tables: tables, proxy: on), 3)
    tables[0] = task(3).tables[0]
    r.take(Snapshot(tables: tables, proxy: on), 8)
    let details = r.session.detailText(expanded: true)
    check(r.session.signal == .critical && details.hasPrefix("Still active"), "critical condition stays first")
    check(details.contains("VPN") && details.contains("recent installs") && details.contains("Google Updater"),
          "unrelated alerts retain their guidance")
    r.session.markReviewed()
    check(r.session.signal == .critical && r.session.detailText(expanded: true).contains("Google Updater"),
          "review never conceals a critical condition or removes a hint")
    r.take(unavailable, 9)
    check(r.session.detailText(expanded: true).contains("Some checks are unavailable"), "coverage visible above hint")
}
do {
    var r = Run()
    r.take(task(10), 0)
    var tables = task(11).tables
    for i in 1...20 {
        tables[0]?["aaa-\(i).plist"] = Entry(identity: UInt64(100+i), size: 12, mode: 0o100644, changeSec: 1, changeNS: 0)
    }
    r.take(Snapshot(tables: tables, proxy: off), 1)
    check(r.session.log.count == 14 && r.session.unread == 21, "bulk count includes explained change once")
    check(r.session.log.first?.hint == .googleUpdater && r.session.log[1].line.hasSuffix("8 more changes"),
          "bulk summary retains 12 other names and a separate explanation")
}
do {
    var r = Run()
    r.take(changedProxy,0)
    r.take(baseline,1)
    r.take(changedProxy,2)
    check(r.session.log.first?.explanation?.contains("earlier this session") == true,"returning active proxy")
    check(r.session.unread == 2 && r.session.signal == .attention,"recognition never suppresses")
    for i in 2...12 {
        r.take(Snapshot(tables:baseline.tables, proxy:ProxyInfo(active:true,digest:Data([UInt8(i)]))),Double(i+1))
    }
    r.take(changedProxy,15)
    check(r.session.log.first?.explanation?.contains("earlier") == false,"bounded proxy memory")
}
do {
    for (sample,threshold) in [(unavailable,10.0),(fixture(),5.0)] {
        var clock = Session()
        clock.accept(sample,[],epoch,uptime:0)
        clock.accept(sample,[],epoch.addingTimeInterval(3600),uptime:0.35)
        clock.accept(sample,[],epoch.addingTimeInterval(3601),uptime:0.7)
        check(clock.signal != .critical,"clock jumps cannot confirm a warning")
        clock.accept(sample,[],epoch.addingTimeInterval(-3600),uptime:threshold)
        check(clock.signal == .critical,"confirmation uses actual elapsed time")
    }
}
print("Session checks passed:", checks)
