import Foundation

// No system commands, service lookups, live network, event logs or real routes.
var count = 0
func check(_ value:Bool,_ reason:String) {
    precondition(value,reason)
    count += 1
}
typealias F = FirewallReview
let stamp = Date(timeIntervalSince1970:1_720_000_000)
let enabled = "Firewall is enabled. (State = 1)"
let disabled = "Firewall is disabled. (State = 0)"
func reading(_ text: String, _ exit: Int32 = 0, _ clean: Bool = true) -> F.Reading {
    F.Reading.parse(Data(text.utf8),exit:exit,clean:clean)
}
func assess(_ value:F.Reading, _ comparison: Bool? = nil, age:Double = 0) -> F.Result {
    F.assess(value,at:stamp,now:stamp.addingTimeInterval(age),comparedWith:comparison)
}
let on = reading(enabled+"\n"), off = reading(disabled)
check(on == .reported(true) && off == .reported(false),"known formats")
check(assess(on).state == .on,"on without exception list")
check(assess(reading("Firewall is enabled. (State = 2)")).state == .on,"block all configuration")
check(assess(on,true).state == .on && assess(off,false).state == .off,"independent comparison")
check(assess(on,false).state == .unknown && assess(off,true).state == .unknown,"Settings conflict")
check(assess(off).state == .unknown && !assess(off).body.contains("Off"),"false Off exit 0 without rules")
check(assess(off).date == stamp,"observation time")
for bad in ["","on","off","enabled","0","Disabled. (State = 0)",disabled + "\n" + enabled,
            disabled+"\npermission denied",enabled+" error",enabled+"\0","Firewall is enabled. (State = 0)",
            "Firewall is disabled. (State = 1)",String(repeating:" ",count:300) + disabled,"🔒"] {
    check(reading(bad) == .malformed,"reject ambiguous text")
}
for input: F.Reading in [.unavailable,.denied,.timeout,.conflict,.malformed,reading(enabled,1),reading(disabled,0,false)] {
    for compared: Bool? in [true,false,nil] {
        let v = assess(input,compared)
        check(v.state == .unknown && !v.detail.isEmpty && v.date == stamp,"never promote an error")
        check(v.body.contains("No event data") && v.body.contains("System Settings"),"scope and next step")
    }
}
for value in [on,off] {
    for age in [-0.1,60,61,300] {
        check(assess(value,false,age:age).access == "Expired","time invalid")
    }
    check(assess(value,true).body.contains("No event data"),"no invented packets")
}
check([on,.denied,off,.timeout,on].map { assess($0).state } == [.on,.unknown,.unknown,.unknown,.on],"loss and recovery")
check(ReviewResult.unknown(.firewall(false),at:stamp,timeout:true).title.contains("Unknown"),"UI timeout")
check(ReviewResult.unknown(.vpn,at:stamp,timeout:false).body.contains("expired"),"expired UI")
for page: ReviewPage in [.firewall(nil),.firewall(false),.firewall(true),.compareFirewall,.vpn,.connections,.tool(.network)] {
    check(page.networkOnly,"all behind the network switch")
}
let fwCount = count
print("Firewall and access checks:",fwCount)

let service = "Visible profiles report disconnected."
let tunnel = VPNRoutes.Snapshot(v4:"Two /1 routes via one tunnel",v6:"No general route visible",tunnelIndices:[4],comparable:true)
typealias Frame = PathCheck.Frame
func frame(_ routes: VPNRoutes.Snapshot = tunnel, _ value: UInt64? = 0, _ profile:String = service) -> Frame {
    Frame(services:profile,paths:routes,packets:value.map { [4:.init(received:$0,sent:2)] })
}
let before = frame(tunnel,25)
let after = frame(tunnel,27)
let report = PathCheck.report(before,after,elapsed:0.65)
for clause in ["disconnected","Third-party","Two /1","No general route","2 received","rule out leaks"] {
    check(report.contains(clause),"separate service, routes, activity and limitations")
}
for claim in ["VPN Off","VPN On","No leaks","protected","Tunnelblick","utun","192.0.2.1"] {
    check(!report.contains(claim),"no inference or personal data")
}
let switched = VPNRoutes.Snapshot(v4:tunnel.v4,v6:tunnel.v6,tunnelIndices:[5],comparable:true)
for end in [frame(switched),frame(VPNRoutes.unavailable),frame(tunnel,27,"Changing")] {
    check(PathCheck.report(before,end,elapsed:0.6).contains("Network changed"),"discard unstable sample")
}
for interval in [-3.0,0,0.12,3.8,90] {
    check(PathCheck.report(before,after,elapsed:interval).contains("interrupted"),"interrupted sample")
}
let missing = frame(tunnel,nil)
check(PathCheck.report(missing,missing,elapsed:0.7).contains("Counters missing"),"missing not idle")
check(PathCheck.report(before,before,elapsed:0.7).contains("No packet increase"),"zero sample")
check(PathCheck.report(frame(VPNRoutes.unavailable),frame(VPNRoutes.unavailable),elapsed:0.7).contains("incomplete"),"incomplete routes")

func pump(_ seconds: Double, until done: () -> Bool) {
    let end = Date().addingTimeInterval(seconds)
    while !done() && Date() < end { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
}
var delivered = [ReviewResult]()
func failFirewall() -> F.Reading { fatalError("unexpected configuration query") }
func failNetwork(_ keepGoing: () -> Bool) -> Frame? { fatalError("unexpected network read") }
let once = PathRequest()
once.run(.firewall(nil),firewall:{ off }, frame:failNetwork) { delivered.append($0) }
pump(2) { !delivered.isEmpty }
check(delivered.first?.title == "Application firewall · Unknown","manual worker preserves ambiguous Off")
let cancel = PathRequest()
cancel.run(.vpn,firewall:failFirewall,frame:{ keepGoing in
    cancel.cancel()
    precondition(!keepGoing())
    return before
}) { _ in fatalError("closed result") }
let runner = PathRequest()
runner.run(.vpn,firewall:failFirewall,frame:{ _ in before }) { delivered.append($0) }
pump(3) { delivered.count == 2 }
check(delivered.last?.body.contains("No packet increase") == true && delivered.count == 2,"cancel and retry")
let r = routeFixtureTests()
let s = signalFixtureTests()
print("VPN and request lifecycle:",count-fwCount,"Route checks:",r,"Signal checks:",s)
print("Path tests passed:",r+s+count)
