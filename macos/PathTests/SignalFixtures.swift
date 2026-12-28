import Foundation
import Darwin
import SystemConfiguration

// No service, route or counter access. Only the pure reducers and byte parser run.
func signalFixtureTests() -> Int {
    typealias V = VPNSignals
    typealias C = VPNSignals.Counters
    var checks = 0
    func expect(_ ok: Bool, _ why: String) {
        precondition(ok, why)
        checks += 1
    }
    func key(_ n: Int) -> String { "Setup:/Network/Service/Sample-\(n)/Interface" }
    let profiles = [key(1):["Type":"VPN"], key(2):["Type":"IPSec"],
                    key(3):["Type":"PPP","SubType":"L2TP"]]
    let ordinary = [key(4):["Type":"Ethernet"], key(5):["Type":"PPP","SubType":"PPPoE"]]
    let missing = V.profiles([:]) { _ in fatalError() }
    expect(missing.contains("Unknown"),"missing profile data")
    expect(V.profiles(ordinary) { _ in fatalError() }.contains("No system VPN profile visible"),"ordinary")
    var seen = Set<String>()
    let stopped = V.profiles(profiles) { seen.insert($0); return .disconnected }
    expect(seen == ["Sample-1","Sample-2","Sample-3"],"public interface metadata")
    expect(stopped.contains("disconnected") && !stopped.contains("Off"),"a third party tunnel can coexist")
    expect(V.profiles(profiles) { _ in .invalid } == missing,"invalid status")
    for value in [SCNetworkConnectionStatus.connecting, .disconnecting] {
        expect(V.profiles(profiles) { _ in value }.contains("changing"),"transition")
    }
    let mixed = V.profiles(profiles) { $0 == "Sample-2" ? .connected : .invalid }
    expect(mixed.contains("reports connected") && mixed.contains("unavailable"),"partial visibility")
    expect(!mixed.contains("Sample-"),"no identifiers")
    expect(V.profiles([key(1):["Type":"VPN"]]) { _ in .connected }.contains("reports connected"),"active")
    expect(V.profiles([key(1):[:]]) { _ in fatalError() } == missing,"missing interface type")
    for bad in ["Bad","Setup:/Network/Service//Interface",key(2)+"/Other",
                key(99).replacingOccurrences(of:"Sample",with:"Private\nLabel")] {
        expect(V.profiles([bad:["Type":"VPN"]]) { _ in fatalError() } == missing,"malformed key")
    }
    let many = Dictionary(uniqueKeysWithValues:(0..<129).map { (key($0),["Type":"VPN"]) })
    expect(V.profiles(many) { _ in fatalError() } == missing,"service cap")
    var calls = 0
    expect(V.profiles(many.filter { $0.key != key(0) }) { _ in calls += 1; return .connected } == missing &&
           calls == 0,"no status reads for oversized input")
    let interrupted = V.profiles(profiles,keepGoing:{ calls == 0 }) { _ in
        calls += 1
        return .connected
    }
    expect(interrupted == missing && calls == 1,"stop between service reads")
    let atLimit = many.filter { (0..<16).map(key).contains($0.key) }
    calls = 0
    expect(V.profiles(atLimit) { _ in calls += 1; return .disconnected }.contains("disconnected")
           && calls == 16,"accept exactly the cap")

    let base: UInt64 = 1 << 35
    func entry(_ name: String, _ index: UInt16 = 4, _ update: (inout if_msghdr2, inout sockaddr_dl) -> Void = { _,_ in }) -> [UInt8] {
        var info = if_msghdr2()
        info.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.size + MemoryLayout<sockaddr_dl>.size)
        info.ifm_version = UInt8(RTM_VERSION)
        info.ifm_type = UInt8(RTM_IFINFO2)
        info.ifm_addrs = RTA_IFP
        info.ifm_flags = IFF_UP
        info.ifm_index = index
        info.ifm_data.ifi_ipackets = base
        info.ifm_data.ifi_opackets = 10
        info.ifm_data.ifi_ibytes = 90
        info.ifm_data.ifi_obytes = 80
        var link = sockaddr_dl()
        link.sdl_len = UInt8(MemoryLayout<sockaddr_dl>.size)
        link.sdl_family = UInt8(AF_LINK)
        link.sdl_nlen = UInt8(name.utf8.count)
        link.sdl_index = index
        withUnsafeMutableBytes(of:&link.sdl_data) { $0.copyBytes(from:name.utf8) }
        update(&info,&link)
        return withUnsafeBytes(of:info) { Array($0) } + withUnsafeBytes(of:link) { Array($0) }
    }
    func read(_ bytes: [UInt8]) -> [UInt32:C]? { bytes.withUnsafeBytes { V.counters($0) } }
    let sample = entry("utun21")
    let zero = C(received:0,sent:0), start = C(received:base,sent:10), end = C(received:base+2,sent:13)
    expect(read(entry("en0",1) + sample) == [4:start],"packet fields only")
    expect(read(entry("tun4")) == [4:start],"third party tunnel")
    expect(read(entry("utun2") { a,_ in a.ifm_flags = 0 }) == nil,"down")
    expect(read(entry("en0")) == nil && read([]) == nil,"no matching counters")
    expect(read(sample + sample) == nil,"duplicate")
    expect(read(entry("utun2",0)) == nil,"no index")
    expect(read(entry("utun2") { _,b in b.sdl_index = 99 }) == nil,"mismatched index")
    expect(read(entry("utun2") { _,b in b.sdl_len = 2 }) == nil,"short link")
    expect(read(entry("utun2") { _,b in b.sdl_nlen = 255 }) == nil,"bad name length")
    expect(read(entry("utun2") { _,b in b.sdl_family = 0 }) == nil,"bad family")
    expect(read(entry("utun2") { a,_ in a.ifm_addrs = 0 }) == nil,"missing link")
    expect(read(entry("utun2") { a,_ in a.ifm_version = 0 }) == nil,"bad version")
    expect(read(entry("utun2") { a,_ in a.ifm_msglen = 0 }) == nil,"zero record")
    expect(read([UInt8](repeating:0,count:1_048_577)) == nil,"memory cap")
    for n in 0..<sample.count { expect(read(Array(sample.prefix(n))) == nil,"truncated record") }
    let a: [UInt32:C] = [4:start, 9:zero], b: [UInt32:C] = [4:end, 9:end]
    let movement = V.activity(a,b,indices:[4])
    expect(movement.contains("3 sent") && movement.contains("2 received"),"ignore unrelated interfaces")
    expect(!movement.contains("VPN") && !movement.contains("utun"),"no attribution")
    expect(V.activity(a,b,indices:[4,9]).contains("16 sent"),"combined movement")
    expect(V.activity(a,a,indices:[4]).contains("No packet increase"),"zero difference")
    expect(V.activity(nil,b,indices:[4]).contains("Unknown"),"missing first")
    expect(V.activity(a,nil,indices:[4]).contains("Unknown"),"missing last")
    expect(V.activity(a,b,indices:[]).contains("Unknown"),"no routes")
    expect(V.activity(a,b,indices:[4,5]).contains("Unknown"),"partial data")
    expect(V.activity(a,[4:end],indices:[4]).contains("Unknown"),"changed interface set")
    expect(V.activity(b,a,indices:[4]).contains("Unknown"),"reset")
    expect(V.activity([4:start],[4:C(received:base,sent:10,changedAt:1)],indices:[4]).contains("Unknown"),"index reuse")
    for maxed in [C(received:.max,sent:0), C(received:0,sent:.max)] {
        expect(V.activity([4:zero,9:zero],[4:maxed,9:end],indices:[4,9]).contains("Unknown"),"overflow")
    }
    return checks
}
