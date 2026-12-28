import Foundation
import Darwin

// A routing-table observation, not a packet trace or a claim about a VPN.
// The raw kernel reply and interface names never leave a single read.
enum VPNRoutes {
    fileprivate enum Kind: Hashable { case ignore, base, lower, upper, specific, host }
    fileprivate struct Path: Hashable {
        let index: UInt32
        let kind: Kind
        let tunnel: Bool
    }
    struct Snapshot: Equatable {
        let v4: String
        let v6: String
        let tunnelIndices: Set<UInt32>
        let comparable: Bool
        // Compare interface and route shapes, not addresses or gateway identities.
        fileprivate var shape = [[Path:Int]]()
        init(v4: String, v6: String, tunnelIndices: Set<UInt32>, comparable: Bool) {
            self.v4 = v4
            self.v6 = v6
            self.tunnelIndices = tunnelIndices
            self.comparable = comparable
        }
    }
    static let unavailable = Snapshot(v4:"Unknown",v6:"Unknown",tunnelIndices:[],comparable:false)

    static func isTunnel(_ name: String) -> Bool {
        guard name.utf8.count < IF_NAMESIZE else { return false }
        let base = name.utf8.prefix { (97...122).contains($0) }
        let digits = name.utf8.dropFirst(base.count)
        guard !digits.isEmpty, digits.allSatisfy({ (48...57).contains($0) }) else { return false }
        return ["utun","tun","tap","ppp","ipsec","gif","stf","wg"].contains(String(decoding:base,as:UTF8.self))
    }

    private static let byteLimit = 1_048_576
    private static func dump(_ family: Int32) -> [UInt8]? {
        var query: [Int32] = [CTL_NET,PF_ROUTE,0,family,NET_RT_DUMP,0]
        var n = 0
        guard sysctl(&query,6,nil,&n,nil,0) == 0, (0...byteLimit).contains(n) else { return nil }
        if n == 0 { return [] }
        var bytes = [UInt8](repeating:0,count:n)
        guard sysctl(&query,6,&bytes,&n,nil,0) == 0, (0...bytes.count).contains(n) else { return nil }
        bytes.removeLast(bytes.count-n)
        return bytes
    }
    static func read() -> Snapshot {
        snapshot(v4:dump(AF_INET),v6:dump(AF_INET6)) { index in
            var name = [CChar](repeating:0,count:Int(IF_NAMESIZE))
            guard if_indextoname(index,&name) != nil else { return nil }
            return isTunnel(String(cString:name))
        }
    }

    static func snapshot(v4: [UInt8]?, v6: [UInt8]?, classify: (UInt32) -> Bool?) -> Snapshot {
        var cache = [UInt32:Bool]()
        func family(_ bytes: [UInt8]?, _ af: Int32) -> [Path:Int]? {
            guard let bytes, bytes.count <= byteLimit else { return nil }
            return bytes.withUnsafeBytes { buf in
                var offset = 0
                var paths = [Path:Int]()
                let size = MemoryLayout<rt_msghdr>.size
                let skip = RTF_IFSCOPE | RTF_REJECT | RTF_BLACKHOLE | RTF_CONDEMNED | RTF_DEAD |
                           RTF_LOCAL | RTF_BROADCAST | RTF_MULTICAST | RTF_LLINFO | RTF_WASCLONED
                while offset < buf.count {
                    guard buf.count-offset >= size else { return nil }
                    let h = buf.loadUnaligned(fromByteOffset:offset,as:rt_msghdr.self)
                    let end = offset + Int(h.rtm_msglen)
                    guard end <= buf.count, end-offset >= size, h.rtm_type == RTM_GET,
                          h.rtm_version == RTM_VERSION, h.rtm_errno == 0 else { return nil }
                    defer { offset = end }
                    guard h.rtm_flags & RTF_UP != 0, h.rtm_flags & skip == 0 else { continue }
                    guard let kind = route(buf,offset+size,end,h,af) else { return nil }
                    if kind == .ignore { continue }
                    let index = UInt32(h.rtm_index)
                    if cache[index] == nil {
                        guard index != 0, cache.count < 128, let tunnel = classify(index) else { return nil }
                        cache[index] = tunnel
                    }
                    guard let tunnel = cache[index] else { return nil }
                    paths[Path(index:index,kind:kind,tunnel:tunnel),default:0] += 1
                }
                return paths
            }
        }
        let a = family(v4,AF_INET), b = family(v6,AF_INET6)
        let left = describe(a), right = describe(b)
        // Resolve precedence separately for each family. Two /1 routes
        // supersede its default, but not a more specific or host route.
        var indices = Set<UInt32>()
        func collect(_ paths: [Path:Int]?) {
            guard let paths else { return }
            let shadowed = paths.keys.contains { $0.kind == .lower } &&
                           paths.keys.contains { $0.kind == .upper }
            for path in paths.keys where path.tunnel && (!shadowed || path.kind != .base) {
                indices.insert(path.index)
            }
        }
        if left.1 { collect(a) }
        if right.1 { collect(b) }
        var out = Snapshot(v4:left.0,v6:right.0,tunnelIndices:indices,
                           comparable:left.1 && right.1)
        out.shape = [a ?? [:],b ?? [:]]
        return out
    }

    // Darwin rounds each variable-length sockaddr to 32 bits, including a
    // four-byte slot for a zero-length default mask. Compact masks omit zeros.
    private static func route(_ bytes: UnsafeRawBufferPointer, _ start: Int, _ end: Int,
                              _ h: rt_msghdr, _ af: Int32) -> Kind? {
        let ipv4 = af == AF_INET
        let offset = ipv4 ? 4 : 8, width = ipv4 ? 4 : 16
        var cursor = start, dest = 0, mask = 0, maskLen = 0
        guard h.rtm_addrs & RTA_DST != 0, h.rtm_addrs & ~0xff == 0 else { return nil }
        for slot in 0..<8 where h.rtm_addrs & (1 << slot) != 0 {
            guard cursor < end else { return nil }
            let len = Int(bytes[cursor])
            let span = max(4,(len + 3) & ~3)
            guard cursor + span <= end else { return nil }
            if slot == RTAX_DST {
                guard len >= offset+width, bytes[cursor+1] == af else { return nil }
                dest = cursor+offset
            } else if slot == RTAX_NETMASK {
                // A compact Darwin netmask can set the family byte to 0xff.
                // The destination above, not the mask, determines the family.
                guard len == 0 || (len >= 2 && (bytes[cursor+1] == 0 ||
                      bytes[cursor+1] == 255 || bytes[cursor+1] == af)) else { return nil }
                mask = cursor+offset
                maskLen = max(0,len-offset)
            }
            cursor += span
        }
        guard cursor == end, dest != 0 else { return nil }
        let host = h.rtm_flags & RTF_HOST != 0
        guard host || mask != 0 else { return nil }
        var prefix = 0
        for i in 0..<width {
            let m: UInt8 = host ? 255 : (i < maskLen ? bytes[mask+i] : 0)
            let bits = m.nonzeroBitCount
            guard (m == 0 || prefix == 8*i), m == (UInt8.max << (8-bits)),
                  bytes[dest+i] & ~m == 0 else { return nil }
            prefix += bits
        }
        let first = bytes[dest], second = bytes[dest+1]
        if prefix == 0 { return .base }
        if prefix == 1 { return first == 0 ? .lower : .upper }
        // Exclude loopback, link-local and multicast destinations. In particular,
        // an idle utun with only fe80:: and ff00:: routes is not a split tunnel.
        if ipv4 {
            if (prefix >= 8 && first == 127) || (prefix >= 16 && first == 169 && second == 254) ||
               (prefix >= 4 && first >= 224) { return .ignore }
        } else if (prefix >= 10 && first == 254 && second & 0xc0 == 0x80) ||
                  (prefix >= 8 && first == 255) ||
                  (prefix == 128 && bytes[dest..<(dest+15)].allSatisfy({ $0 == 0 }) && bytes[dest+15] <= 1) {
            return .ignore
        }
        return prefix == width*8 ? .host : .specific
    }

    private static func describe(_ entries: [Path:Int]?) -> (String,Bool) {
        guard let entries else { return ("Unknown · route data unavailable",false) }
        let paths = entries.keys
        let bases = paths.filter { $0.kind == .base }
        let lower = paths.filter { $0.kind == .lower }
        let upper = paths.filter { $0.kind == .upper }
        guard [bases,lower,upper].allSatisfy({ $0.count <= 1 }) else {
            return ("Unknown · conflicting routes",false)
        }
        let low = lower.first ?? bases.first
        let high = upper.first ?? bases.first
        if let low, let high, low.tunnel && high.tunnel {
            guard low.index == high.index else { return ("Split across tunnel interfaces",true) }
            let label = !lower.isEmpty && !upper.isEmpty ? "Two /1 routes via one tunnel" : "Tunnel default"
            if paths.contains(where: { !$0.tunnel && $0.kind == .host }) {
                return (label + " · separate host route, possibly the server",true)
            }
            if paths.contains(where: { $0.index != low.index && $0.kind == .specific }) {
                return (label + " · other specific routes",true)
            }
            return (label,true)
        }
        if paths.contains(where: { $0.tunnel && $0.kind != .base }) || low?.tunnel == true || high?.tunnel == true {
            return ("Some routes via a tunnel · partial coverage",true)
        }
        if low != nil && high != nil {
            return (lower.isEmpty && upper.isEmpty ? "Default outside detected tunnels" : "Broad routes outside detected tunnels",true)
        }
        return (paths.isEmpty ? "No general route visible" : "Specific routes only · no default seen",true)
    }
}
