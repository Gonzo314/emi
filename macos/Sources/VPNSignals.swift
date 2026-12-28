import Foundation
import Darwin
import SystemConfiguration

// One-shot observations. No service IDs, interface names or addresses leave the collectors.
enum VPNSignals {
    private static let unavailable = "Unknown · System profiles unavailable."
    private static let maxInterfaces = 128
    private static let maxProfiles = 16
    private static let maxBytes = 1_048_576

    static func services(keepGoing: () -> Bool) -> String {
        // Read only Interface records. No authentication settings, service configuration
        // changes, subscriptions or connection requests. Some clients are invisible here.
        let key = SCDynamicStoreKeyCreateNetworkServiceEntity(nil, kSCDynamicStoreDomainSetup,
                                                              kSCCompAnyRegex, kSCEntNetInterface)
        let patterns = ["^" + (key as String) + "$"] as CFArray
        guard let data = SCDynamicStoreCopyMultiple(nil, nil, patterns),
              CFDictionaryGetCount(data) <= maxInterfaces,
              let rows = data as? [String:[String:Any]] else { return unavailable }
        return profiles(rows,keepGoing:keepGoing) { id in
            guard let connection = SCNetworkConnectionCreateWithServiceID(nil, id as CFString, nil, nil)
            else { return .invalid }
            return SCNetworkConnectionGetStatus(connection)
        }
    }

    static func profiles(_ rows: [String:[String:Any]],
                         keepGoing: () -> Bool = { true }, read: (String) -> SCNetworkConnectionStatus) -> String {
        guard !rows.isEmpty, rows.count <= maxInterfaces else { return unavailable }
        var candidates = [String]()
        for (key, fields) in rows {
            guard key.utf8.count <= 256, fields.count <= 64,
                  let type = fields[kSCPropNetInterfaceType as String] as? String,
                  (1...64).contains(type.utf8.count) else { return unavailable }
            // "VPN" is a candidate value in the public interface dictionary.
            // A type alone never establishes that a service is connected.
            let l2tp = type == kSCValNetInterfaceTypePPP as String &&
                (fields[kSCPropNetInterfaceSubType as String] as? String) == kSCValNetInterfaceSubTypeL2TP as String
            guard type == "VPN" || type == kSCValNetInterfaceTypeIPSec as String || l2tp else { continue }
            let parts = key.split(separator:"/", omittingEmptySubsequences:false)
            guard parts.count == 5, parts[0] == "Setup:", parts[1] == "Network",
                  parts[2] == "Service", parts[4] == "Interface", (1...128).contains(parts[3].utf8.count),
                  parts[3].utf8.allSatisfy({ (33...126).contains($0) }), candidates.count < maxProfiles
            else { return unavailable }
            candidates.append(String(parts[3]))
        }
        var connected = false, changing = false, incomplete = false
        for id in candidates {
            guard keepGoing() else { return unavailable }
            switch read(id) {
            case .connected: connected = true
            case .disconnected: break
            case .connecting, .disconnecting: changing = true
            default: incomplete = true
            }
        }
        let suffix = incomplete ? " Some statuses unavailable." : ""
        if connected { return "A visible profile reports connected." + suffix }
        if changing { return "A visible profile is changing state." + suffix }
        if incomplete { return unavailable }
        return candidates.isEmpty ? "No system VPN profile visible." : "Visible profiles report disconnected."
    }

    struct Counters: Equatable {
        let received, sent: UInt64
        let changedAt: Int64
        init(received: UInt64, sent: UInt64, changedAt: Int64 = 0) {
            self.received = received
            self.sent = sent
            self.changedAt = changedAt
        }
    }

    static func counters() -> [UInt32:Counters]? {
        var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var count = 0
        guard sysctl(&query, 6, nil, &count, nil, 0) == 0, (1...maxBytes).contains(count) else { return nil }
        var data = [UInt8](repeating: 0, count: count)
        guard sysctl(&query, 6, &data, &count, nil, 0) == 0, count > 0, count <= data.count else { return nil }
        return data.withUnsafeBytes { counters(UnsafeRawBufferPointer(rebasing:$0.prefix(count))) }
    }

    static func counters(_ bytes: UnsafeRawBufferPointer) -> [UInt32:Counters]? {
        let headerSize = MemoryLayout<if_msghdr2>.size
        guard bytes.count <= maxBytes,
              let nameOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data),
              let lengthOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_nlen),
              let indexOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_index) else { return nil }
        var result = [UInt32:Counters](), seen = Set<UInt16>()
        var offset = 0
        while offset < bytes.count {
            guard bytes.count - offset >= 4 else { return nil }
            let length = Int(bytes.loadUnaligned(fromByteOffset:offset, as:UInt16.self))
            guard length >= 4, length <= bytes.count - offset, bytes[offset + 2] == RTM_VERSION else { return nil }
            defer { offset += length }
            guard bytes[offset + 3] == RTM_IFINFO2 else { continue }
            guard length >= headerSize else { return nil }
            let msg = bytes.loadUnaligned(fromByteOffset:offset, as:if_msghdr2.self)
            guard msg.ifm_index != 0, seen.count < maxInterfaces, seen.insert(msg.ifm_index).inserted else { return nil }
            guard msg.ifm_flags & IFF_UP != 0 else { continue }
            guard msg.ifm_addrs & (2 * RTA_IFP - 1) == RTA_IFP,
                  length >= headerSize + nameOffset else { return nil }
            let link = offset + headerSize
            let size = Int(bytes[link]), n = Int(bytes[link + lengthOffset])
            guard bytes[link+1] == AF_LINK, size <= length - headerSize,
                  bytes.loadUnaligned(fromByteOffset:link + indexOffset, as:UInt16.self) == msg.ifm_index,
                  n > 0, n < IFNAMSIZ, nameOffset + n <= size else { return nil }
            let start = link + nameOffset
            guard let name = String(bytes:bytes[start..<(start+n)], encoding:.ascii) else { return nil }
            guard VPNRoutes.isTunnel(name) else { continue }
            let stats = msg.ifm_data
            let change = Int64(stats.ifi_lastchange.tv_sec) * 1_000_000 + Int64(stats.ifi_lastchange.tv_usec)
            result[UInt32(msg.ifm_index)] = Counters(received:stats.ifi_ipackets, sent:stats.ifi_opackets,
                                                      changedAt:change)
        }
        return result.isEmpty ? nil : result
    }

    static func activity(_ first: [UInt32:Counters]?, _ last: [UInt32:Counters]?,
                         indices: Set<UInt32>) -> String {
        guard !indices.isEmpty else { return "Unknown · No matching tunnel route." }
        guard let first, let last, indices.count <= maxInterfaces, !indices.contains(0),
              first.keys == last.keys else { return "Unknown · Counters missing or interfaces changed." }
        var received: UInt64 = 0, sent: UInt64 = 0
        for index in indices {
            guard let a = first[index], let b = last[index], a.changedAt == b.changedAt,
                  b.received >= a.received, b.sent >= a.sent else {
                return "Unknown · Counters missing, reset or changed."
            }
            let incoming = received.addingReportingOverflow(b.received - a.received)
            let outgoing = sent.addingReportingOverflow(b.sent - a.sent)
            guard !incoming.overflow, !outgoing.overflow else { return "Unknown · Counter overflow." }
            received = incoming.partialValue
            sent = outgoing.partialValue
        }
        if received == 0 && sent == 0 { return "No packet increase during this sample." }
        return "\(sent) sent · \(received) received on matching interfaces."
    }
}
