import Foundation
import Darwin
// Use only isolated temporary folders and a mock proxy.
let file = FileManager.default
let tmp = URL(fileURLWithPath:file.currentDirectoryPath).appendingPathComponent("event-\(UUID().uuidString)")
let folders = (0..<3).map { Location(label: "dummy",path: tmp.appendingPathComponent("f\($0)").path) }
for p in folders { try file.createDirectory(atPath: p.path, withIntermediateDirectories:true) }
let w = Watcher(paths:folders, get:{ Snapshot(tables:folders.map{listEntries($0.path)}, proxy:proxyInfo(["HTTPEnable":0])) })
var step = 0
let url = URL(fileURLWithPath: folders[0].path).appendingPathComponent("sample.plist")
var start = Date()
func finish(_ result: Int32) {
    try? file.removeItem(at: tmp)
    exit(result)
}
var monitoring = Monitoring(start:ProcessInfo.processInfo.systemUptime)
w.start { snap, updates, stamp, timing in
    monitoring.record(timing,readable:snap.readable)
    if timing.periodic && step == 5 {
        precondition(monitoring.state(at:ProcessInfo.processInfo.systemUptime) == .active)
        print("Periodic background check confirmed on isolated sources.")
        finish(0)
    }
    if step==0 {
        precondition(updates.isEmpty && snap.readable==4)
        precondition(monitoring.state(at:timing.uptime) == .verifying(4))
        step=1
        start = Date()
        try! Data("a".utf8).write(to: url)
    } else if step==1 && updates.first?.details.hasPrefix("Added") == true {
        print("addition detected after",stamp.timeIntervalSince(start))
        step=2
        try! Data("changed".utf8).write(to: url)
    } else if step==2 && updates.first?.details.hasPrefix("Modified") == true {
        print("in-place edit detected after",stamp.timeIntervalSince(start))
        step=3
        try! file.removeItem(at: url)
    } else if step==3 && updates.first?.details.hasPrefix("Removed") == true {
        print("removal detected after",stamp.timeIntervalSince(start))
        step=4
        w.refresh()
    } else if step==4 {
        precondition(updates.isEmpty && snap.tables[0]?.count == 0)
        print("refresh stable")
        step=5
    }
}
DispatchQueue.main.asyncAfter(deadline:.now()+20){print("timeout on step",step);finish(1)}
dispatchMain()
