

import Foundation
import Darwin

let fm = FileManager.default
let temp = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("trial-\(UUID().uuidString)", isDirectory: true)
try fm.createDirectory(at: temp, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: temp) }
let dirs = (0..<3).map{temp.appendingPathComponent("dummy-\($0)", isDirectory: true)}
for url in dirs { try fm.createDirectory(at: url, withIntermediateDirectories: false) }
for (n,dir) in dirs.enumerated() {
    for k in 0..<[3,0,2][n] {
        try Data("sample".utf8).write(to: dir.appendingPathComponent("fixture-\(k).plist"))
    }
}
let disabled: [String: Any] = ["HTTPEnable":0, "HTTPSEnable":0, "SOCKSEnable":0]
let enabled: [String: Any] = ["HTTPEnable":1,"HTTPProxy":"test.invalid","HTTPPort":3128]
func fixture(_ d: [String:Any]? = disabled) -> Snapshot {
    Snapshot(tables: dirs.map {listEntries($0.path)}, proxy: proxyInfo(d))
}
var state = Tracker()
var checks = 0
func test(_ x: Bool, _ why: String) {
    guard x else { fatalError(why) }
    checks += 1
}
test(state.take(fixture()).isEmpty, "baseline")
test(fixture().readable == 4 && fixture().tables.compactMap{$0?.count} == [3,0,2],"counts")
test(state.take(fixture()).isEmpty,"stable")
let extra = dirs[1].appendingPathComponent("trial.plist")
try Data("example".utf8).write(to:extra)
test(state.take(fixture()).first?.details.contains("Added") == true, "add")
try Data("bigger example".utf8).write(to:extra)
test(state.take(fixture()).first?.details.contains("Modified") == true, "modify")
try fm.removeItem(at: extra)
test(state.take(fixture()).first?.details.contains("Removed") == true, "remove")
test(state.take(fixture(enabled)).count==1, "proxy")
test(state.take(fixture(enabled)).isEmpty, "stable proxy")
test(state.take(fixture(nil)).first?.details.contains("Unavailable") == true, "proxy unavailable")
test(state.take(fixture()).count==2, "resume and compare")
let absent = Snapshot(tables: [nil]+Array(fixture().tables.dropFirst()),proxy:proxyInfo(disabled))
test(state.take(absent).first?.details.contains("Unavailable") == true, "dir unavailable")
test(state.take(absent).isEmpty,"no repeat on unavailable")
test(state.take(fixture()).count==1,"restore")
test(displayName("a\u{202E}b\n.plist") == "a?b?.plist","display controls")
test(displayName("Demo App Helper.plist") == "Demo App Helper.plist","startup words")
test(displayName(" Demo  App\tHelper.plist") == "?Demo??App?Helper.plist","no indentation or tabs")
test(displayName("Demo\u{00a0}App.plist") == "Demo?App.plist","no invisible spacing")
test(displayName("Other Label") == "Other?Label","other identifiers unchanged")
test(listEntries(temp.appendingPathComponent("nonexistent").path) == nil,"missing directory")
test(proxyInfo(["HTTPEnable":"wrong type"]) == nil, "invalid switch")
test(proxyInfo(["HTTPEnable":1,"HTTPPort":-1]) == nil, "invalid port")
test(proxyInfo(["ProxyAutoConfigEnable":1,"ProxyAutoConfigJavaScript":String(repeating:"a",count:65_537)]) == nil, "oversize proxy input")
test(proxyInfo(["HTTPEnable":0,"HTTPProxy":"ignored"]) == proxyInfo([:]),"disabled settings ignored")
let alias = temp.appendingPathComponent("alias")
try fm.createSymbolicLink(at:alias,withDestinationURL:dirs[0])
test(listEntries(alias.path) == nil,"refuse linked directory")
print("tests", checks)
func usage() -> (Double,Int) {
    var u = rusage()
    getrusage(RUSAGE_SELF, &u)
    let tm = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + 1e-6 * Double(Int(u.ru_utime.tv_usec) + Int(u.ru_stime.tv_usec))
    return (tm,u.ru_maxrss)
}
for _ in 0..<100 { _ = state.take(fixture()) }
let runs=1000
for batch in 1...5 {
    let a = usage(), start=DispatchTime.now().uptimeNanoseconds
    var unexpected=0
    for _ in 0..<runs {
        autoreleasepool {unexpected += state.take(fixture()).count}
    }
    let elapsed = DispatchTime.now().uptimeNanoseconds - start, b = usage()
    precondition(unexpected==0)
    print("batch",batch,"runs",runs,"cpu_us", (b.0-a.0)*1e6/Double(runs),"wall_us",Double(elapsed)/1000.0/Double(runs),"maxRSS",b.1)
}
