import Foundation
import Darwin

// Only synthetic routing messages. No sockets, interface lookups or live tables.
func routeFixtureTests() -> Int {
    var count = 0
    func expect(_ success: Bool, _ why: String) {
        precondition(success,why)
        count += 1
    }
    func fixture(_ index: UInt16 = 1, _ prefix: Int = 0, _ first: UInt8 = 0,
                 ipv6: Bool = false, flags: Int32 = RTF_UP, compact: Bool = true,
                 second: UInt8 = 0, mask: Bool = true) -> [UInt8] {
        let offset = ipv6 ? 8 : 4
        let width = ipv6 ? 16 : 4
        let size = ipv6 ? 28 : 16
        var address = [UInt8](repeating:0,count:size)
        address[0] = UInt8(size)
        address[1] = UInt8(ipv6 ? AF_INET6 : AF_INET)
        address[offset] = first
        address[offset+1] = second
        var netmask = [UInt8](repeating:0,count:size)
        if compact {
            netmask[0] = UInt8(prefix == 0 ? 0 : offset+(prefix+7)/8)
        } else {
            netmask[0] = UInt8(size)
            netmask[1] = address[1]
        }
        for i in 0..<width {
            netmask[offset+i] = UInt8.max << (8-min(8,max(0,prefix-i*8)))
        }
        let length = max(4,(Int(netmask[0])+3) & ~3)
        var h = rt_msghdr()
        h.rtm_type = UInt8(RTM_GET)
        h.rtm_version = UInt8(RTM_VERSION)
        h.rtm_index = index
        h.rtm_flags = flags
        h.rtm_addrs = RTA_DST | RTA_GATEWAY | (mask ? RTA_NETMASK : 0)
        // The gateway's length is deliberately not divisible by four.
        var payload = address + [7,UInt8(AF_LINK),0,0,0,0,0,0]
        if mask { payload += netmask.prefix(length) }
        h.rtm_msglen = UInt16(MemoryLayout<rt_msghdr>.size + payload.count)
        return withUnsafeBytes(of:h) { Array($0) } + payload
    }
    func snapshot(_ a: [UInt8]?, _ b: [UInt8]? = []) -> VPNRoutes.Snapshot {
        VPNRoutes.snapshot(v4:a,v6:b) { index in
            index == 99 ? nil : (index == 2 || index == 3)
        }
    }

    for name in ["utun0","tap19","tun1","ppp2","ipsec0","gif4","stf0","wg0"] {
        expect(VPNRoutes.isTunnel(name),"tunnel-like interface")
    }
    for name in ["en0","lo0","bridge0","tun","utun12a","notun5","tun-1","utun１","tunnel3","UTUN1","utun01234567890123",""] {
        expect(!VPNRoutes.isTunnel(name),"invalid or non-tunnel name")
    }

    let plain = fixture(), via = fixture(2), alt = fixture(3)
    let low = fixture(2,1), high = fixture(2,1,128)
    let pair = plain + low + high
    let reserved = fixture(1,32,192,flags:RTF_UP | RTF_HOST | RTF_GATEWAY,mask:false)
    let base6 = fixture(1,ipv6:true), via6 = fixture(2,ipv6:true,compact:false)
    let pair6 = base6 + fixture(2,1,ipv6:true) + fixture(2,1,128,ipv6:true)
    let both = snapshot(pair,pair6)
    expect(both.comparable && both.tunnelIndices == [2],"one tunnel for both families")
    expect(both.v4.contains("Two /1") && both.v6.contains("Two /1"),"both halves win over ordinary default")
    expect(both == snapshot(high+low+plain,pair6),"order independent")
    expect(snapshot(via,via6).v6 == "Tunnel default","full length zero mask")
    expect(snapshot(via).v4 == "Tunnel default","compact zero mask")
    for v6 in [false,true] {
        var compact = fixture(2,1,128,ipv6:v6)
        let family = MemoryLayout<rt_msghdr>.size + (v6 ? 28 : 16) + 8 + 1
        compact[family] = 255
        expect((v6 ? snapshot([],compact) : snapshot(compact)).comparable,"Darwin all-ones mask family")
        compact[family] = 120
        expect(!(v6 ? snapshot([],compact) : snapshot(compact)).comparable,"unrecognised mask")
    }
    expect(snapshot(via+reserved).v4.contains("separate host"),"a possible endpoint exception")
    expect(snapshot(pair+reserved).v4.contains("possibly the server"),"split default with a host exception")
    expect(snapshot(pair+fixture(1,24,192)).v4.contains("specific"),"separate subnet")
    expect(snapshot(plain).v4.contains("outside") && snapshot(plain).v6.contains("No general route"),"IPv6 absent")
    expect(snapshot([],via6).v4.contains("No general route"),"IPv4 absent")
    expect(snapshot(plain,base6).comparable,"ordinary routes")
    expect(snapshot(via,base6).v6.contains("outside"),"families stay independent")
    expect(snapshot(plain+low).v4.contains("partial"),"one half")
    expect(snapshot(low).v4.contains("partial"),"single half and no default")
    expect(snapshot(via+fixture(1,1,128)).v4.contains("partial"),"half outside tunnel")
    expect(snapshot(plain+fixture(2,16,10)).v4.contains("partial"),"split subnet")
    expect(snapshot([],base6+fixture(2,3,32,ipv6:true)).v6.contains("partial"),"IPv6 split subnet")
    expect(snapshot(low+fixture(3,1,128)).v4.contains("Split across"),"different tunnel per half")
    expect(snapshot(plain+via).tunnelIndices.isEmpty,"no counters attributed to a conflicting route")
    expect(!snapshot(plain+via).comparable,"competing defaults")
    expect(!snapshot(low+fixture(3,1)).comparable,"competing half routes")
    expect(!snapshot(nil,base6).comparable && snapshot(nil,base6).v6.contains("outside"),"IPv4 denied")
    expect(!snapshot(plain,nil).comparable && snapshot(plain,nil).v4.contains("outside"),"IPv6 denied")
    expect(snapshot(plain) != snapshot(fixture(4)) && snapshot(via) != snapshot(alt),"interface change")
    expect(snapshot(via+reserved) != snapshot(via+reserved+reserved),"specific route count change")
    expect(snapshot(fixture(1,16,10)).v4.contains("Specific routes only"),"no broad route")
    expect(snapshot(pair+fixture(2,24,10)).tunnelIndices == [2],"no duplicate interfaces")
    let outside = fixture(1,1) + fixture(1,1,128)
    expect(snapshot(via+outside).tunnelIndices.isEmpty,"hidden default cannot imply tunnel activity")
    expect(snapshot(alt+low+high).tunnelIndices == [2],"only the winning tunnel")
    expect(snapshot(via+outside,via6).tunnelIndices == [2],"families stay independent")
    expect(snapshot(via+outside+fixture(2,24,10)).tunnelIndices == [2],"specific route is still visible")
    expect(snapshot(via+fixture(1,1)).tunnelIndices == [2],"one half leaves the other active")
    expect(snapshot([],via6+fixture(1,1,ipv6:true)+fixture(1,1,128,ipv6:true)).tunnelIndices.isEmpty,"IPv6 override")
    let local6 = fixture(2,64,254,ipv6:true,second:128) + fixture(2,8,255,ipv6:true)
    expect(snapshot(plain,local6).tunnelIndices.isEmpty,"idle tunnel link-local and multicast")
    expect(snapshot(fixture(2,8,127)+fixture(2,16,169,second:254)).tunnelIndices.isEmpty,"loopback and link-local")
    for flag: Int32 in [RTF_IFSCOPE,RTF_REJECT,RTF_BLACKHOLE,RTF_MULTICAST,RTF_LOCAL,RTF_LLINFO,RTF_WASCLONED] {
        expect(snapshot(plain+fixture(2,flags:RTF_UP | flag)) == snapshot(plain),"ignore ineligible route")
    }
    expect(snapshot(fixture(2,flags:0)) == snapshot([]),"down")
    expect(!snapshot(fixture(99)).comparable && !snapshot(fixture(0)).comparable,"missing interface")
    expect(!snapshot(fixture(2,1,64)).comparable,"misaligned half")
    expect(!snapshot(fixture(2,mask:false)).comparable,"missing mask")
    expect(!snapshot(base6).comparable,"wrong family")
    var invalid = fixture(2,1,128)
    invalid[invalid.count-4] = 0x81
    expect(!snapshot(invalid).comparable,"non-contiguous mask")
    for i in [0,1,2,3,MemoryLayout<rt_msghdr>.size] {
        var malformed = via
        malformed[i] = 0xff
        expect(!snapshot(malformed).comparable,"bad message header or address size")
    }
    for length in 1..<pair.count where length != plain.count && length != plain.count+low.count {
        expect(!snapshot(Array(pair.prefix(length))).comparable,"truncated route")
    }
    expect(!snapshot([UInt8](repeating:0,count:1_048_577)).comparable,"oversized reply")
    var lookups = 0
    _ = VPNRoutes.snapshot(v4:pair,v6:pair6) { _ in lookups += 1; return true }
    expect(lookups == 2,"one transient lookup per interface")
    return count
}
