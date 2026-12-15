import Foundation
import Darwin

// Synthetic Darwin records only. Never invoke report(), ownReport(), or any OS sampler.
typealias N = NetworkReview
var checks = 0
func test(_ value: Bool, _ why: String) {
    precondition(value, why)
    checks += 1
}

func endpoint(_ address: String, _ state: Int32 = TSI_S_ESTABLISHED, _ port: UInt16 = 443) -> socket_info {
    let v6 = address.contains(":")
    let family = v6 ? AF_INET6 : AF_INET
    var ip = in6_addr()
    if v6 {
        precondition(inet_pton(family, address, &ip) == 1)
    } else {
        var ipv4 = in_addr()
        precondition(inet_pton(family, address, &ipv4) == 1)
        ip.__u6_addr.__u6_addr32.3 = ipv4.s_addr
    }
    var result = socket_info()
    result.soi_family = family
    result.soi_kind = Int32(SOCKINFO_TCP)
    result.soi_protocol = IPPROTO_TCP
    var tcp = tcp_sockinfo()
    tcp.tcpsi_state = state
    tcp.tcpsi_ini.insi_lport = Int32(port.bigEndian)
    tcp.tcpsi_ini.insi_vflag = UInt8(v6 ? INI_IPV6 : INI_IPV4)
    if state == TSI_S_LISTEN { tcp.tcpsi_ini.insi_laddr.ina_6 = ip }
    else { tcp.tcpsi_ini.insi_faddr.ina_6 = ip }
    result.soi_proto.pri_tcp = tcp
    return result
}

var first = N.Row(pid: 1001, name: "Sample App")
var datagram = endpoint("192.0.2.1")
datagram.soi_protocol = IPPROTO_UDP
first.record(datagram)
first.record(endpoint("192.0.2.1", TSI_S_CLOSED))
test(!first.hasTCP, "UDP and closed TCP are outside scope")
first.record(endpoint("192.0.2.1"))
first.record(endpoint("192.0.2.1"))
first.record(endpoint("2001:db8::1"))
test(first.peers == ["192.0.2.1", "2001:db8::1"], "numeric peers deduplicated")
first.record(endpoint("192.0.2.2"))
first.record(endpoint("192.0.2.3"))
test(first.peers.count == 3 && first.lines().first?.contains("…") == true, "peer examples bounded")

for ip in ["127.0.0.1", "127.8.8.8", "::1", "::ffff:127.0.0.2"] {
    var local = N.Row(pid: 7, name: "Loop")
    local.record(endpoint(ip))
    local.record(endpoint(ip, TSI_S_LISTEN, 5000))
    test(local.loopback && local.peers.isEmpty && local.listeners == ["5000 (loopback address)"], "loopback \(ip)")
}
var other = N.Row(pid: 1002, name: "Another\nApp\u{202e}")
other.record(endpoint("::ffff:198.51.100.2"))
test(other.peers == ["198.51.100.2"], "mapped v4")
other.record(endpoint("::", TSI_S_LISTEN))
other.record(endpoint("192.0.2.6", TSI_S_LISTEN, 9100))
test(other.listeners == ["443 (wildcard address)", "9100 (specific local address)"], "listen scope and port order")
var absent = N.Row(pid: 1003, name: "None")
test(N.ownSummary(absent).contains("No established") && N.ownSummary(absent).contains("unknown"), "own no TCP")
absent.record(endpoint("::"))
test(absent.partial && !absent.hasTCP, "unknown endpoint cannot imply activity")
test(N.ownSummary(absent).contains("incomplete") && N.ownSummary(nil).contains("unavailable"), "own limited")
absent.record(endpoint("192.0.2.9"))
test(N.ownSummary(absent).contains("192.0.2.9") && N.ownSummary(absent).contains("incomplete"), "show positive result even on partial read")
test(N.safeName(String(repeating: "a", count: 100)).count == 32, "name cap")

let series = N.History()
let ticket = series.token()
func report(_ rows: [N.Row], checked: Int = 10, partial: Bool = false) -> String {
    series.describe(N.Sample(rows: rows, checked: checked, partial: partial), traffic: "Totals", token: ticket)
}
test(!report([first]).contains("New here"), "first sample")
test(!report([first]).contains("New here"), "same name seen")
let second = report([first, other], partial: true)
test(second.contains("Another?App? · PID 1002 · New here") && !second.contains("Sample App · PID 1001 · New here"), "new name and sanitization")
test(!second.contains("\u{202e}") && second.contains("skipped"), "no bidi or false completeness")
test(report([], checked: 0).contains("unavailable"), "outage")
test(!report([first]).contains("New here"), "no comparison after outage")
var waiting = N.Row(pid: 1004, name: "Listen Only")
waiting.record(endpoint("0.0.0.0", TSI_S_LISTEN))
test(!report([waiting]).contains("New here"), "listeners are not contacts")
test(report(Array(repeating: first, count: 10)).contains("Showing 8 of 10"), "bounded rows")
series.clear()
test(report([other]) == "Check cancelled.", "in-flight result invalidated")
test(!series.describe(N.Sample(rows: [other], checked: 1), traffic: "", token: series.token()).contains("New here"), "no retained history")

func route(_ name: String, index: UInt16, received: UInt64, sent: UInt64) -> [UInt8] {
    var info = if_msghdr2()
    info.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.size + MemoryLayout<sockaddr_dl>.size)
    info.ifm_version = UInt8(RTM_VERSION)
    info.ifm_type = UInt8(RTM_IFINFO2)
    info.ifm_addrs = RTA_IFP
    info.ifm_flags = IFF_UP
    info.ifm_index = index
    info.ifm_data.ifi_ibytes = received
    info.ifm_data.ifi_obytes = sent
    var link = sockaddr_dl()
    link.sdl_len = UInt8(MemoryLayout<sockaddr_dl>.size)
    link.sdl_family = UInt8(AF_LINK)
    link.sdl_nlen = UInt8(name.utf8.count)
    withUnsafeMutableBytes(of: &link.sdl_data) { $0.copyBytes(from: name.utf8) }
    return withUnsafeBytes(of: info) { Array($0) } + withUnsafeBytes(of: link) { Array($0) }
}
func read(_ bytes: [UInt8]) -> N.Interfaces? { bytes.withUnsafeBytes { N.counters($0) } }
let base: UInt64 = 1 << 35
let interface = route("en0", index: 4, received: base, sent: 5)
let loop = route("lo0", index: 1, received: 12, sent: 23)
let start = read(loop + interface)
let end = read(route("en0", index: 4, received: base + 20, sent: 15))
test(start == [4: N.Counters(received: base, sent: 5)], "only en* and 64 bit counters")
test(N.trafficSummary(start, end, seconds: 1).contains("10 bytes sent · 20 received"), "deltas")
test(N.trafficSummary(end, start, seconds: 1).contains("unavailable"), "counter reset")
test(N.trafficSummary(start, end, seconds: 50).contains("unavailable"), "suspend")
test(N.trafficSummary(start, [:], seconds: 1).contains("unavailable"), "changed interfaces")
test(N.trafficSummary(nil, nil, seconds: 1).contains("unavailable"), "missing")
test(read(loop) == nil && read(interface + interface) == nil, "empty or duplicate")
test(read([0, 0, UInt8(RTM_VERSION), 0]) == nil, "invalid length")
test((0..<interface.count).allSatisfy { read(Array(interface.prefix($0))) == nil }, "truncated input")
print("Network review synthetic checks", checks)
