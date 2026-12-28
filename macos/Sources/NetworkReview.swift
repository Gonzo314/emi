import Foundation
import Darwin
import CryptoKit

// A manual local sample. Never opens a connection, looks up a host, or reads payloads.
enum NetworkReview {
    private static let worker = DispatchQueue(label: "emi.network.sample", qos: .utility)
    private static let history = History()

    static func report() -> String {
        let token = history.token()
        return worker.sync {
            guard token == history.token() else { return "Check cancelled." }
            let start = DispatchTime.now()
            let first = interfaceCounters()
            let sample = localSample()
            let elapsed = seconds(since: start)
            if first != nil, elapsed < 1 { Thread.sleep(forTimeInterval: 1 - elapsed) }
            guard token == history.token() else { return "Check cancelled." }
            let last = first == nil ? nil : interfaceCounters()
            let traffic = trafficSummary(first, last, seconds: seconds(since: start))
            return history.describe(sample, traffic: traffic, token: token)
        }
    }

    static func clearHistory() { history.clear() }

    // Independent of the optional cross-process check. Only look at our own descriptor table.
    static func ownReport() -> String {
        var allowance = 128
        let item = inspect(getpid(), user: getuid(), remaining: &allowance)
        return ownSummary(item)
    }

    private static func seconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    }

    struct Row {
        let pid: pid_t
        let name: String
        var peers = Set<String>()
        var loopback = false
        var listeners = Set<String>()
        var partial = false
        var hasTCP: Bool { loopback || !peers.isEmpty || !listeners.isEmpty }

        mutating func record(_ info: socket_info) {
            guard info.soi_family == AF_INET || info.soi_family == AF_INET6,
                  info.soi_protocol == IPPROTO_TCP else { return }
            guard info.soi_kind == SOCKINFO_TCP else { partial = true; return }
            let tcp = info.soi_proto.pri_tcp
            let address = tcp.tcpsi_ini
            let v4 = info.soi_family == AF_INET || address.insi_vflag == INI_IPV4
            let listening = tcp.tcpsi_state == TSI_S_LISTEN
            guard listening || tcp.tcpsi_state == TSI_S_ESTABLISHED else { return }
            var ip = listening ? address.insi_laddr.ina_6 : address.insi_faddr.ina_6
            var bytes = withUnsafeBytes(of: &ip) { Array($0) }
            let mapped = bytes.prefix(12) == [0,0,0,0,0,0,0,0,0,0,255,255]
            if v4 || mapped { bytes = Array(bytes.suffix(4)) }
            let local = bytes.count == 4 ? bytes[0] == 127 : bytes.dropLast().allSatisfy { $0 == 0 } && bytes.last == 1
            let unspecified = bytes.allSatisfy { $0 == 0 }
            if listening {
                let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: address.insi_lport))
                guard port != 0 else { partial = true; return }
                let scope = local ? "loopback address" : unspecified ? "wildcard address" : "specific local address"
                if listeners.count < 3 { listeners.insert("\(port) (\(scope))") }
            } else if unspecified {
                partial = true
            } else if local {
                loopback = true
            } else if peers.count < 3 {
                var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                guard inet_ntop(bytes.count == 4 ? AF_INET : AF_INET6, &bytes, &text, socklen_t(text.count)) != nil
                else { partial = true; return }
                peers.insert(String(cString: text))
            }
        }

        func lines() -> [String] {
            func examples(_ values: Set<String>) -> String {
                values.sorted().prefix(2).joined(separator: ", ") + (values.count > 2 ? ", …" : "")
            }
            var lines: [String] = []
            if !peers.isEmpty { lines.append("Connected · " + examples(peers)) }
            if loopback { lines.append("Connected · on this Mac (loopback)") }
            if !listeners.isEmpty { lines.append("Listening · " + examples(listeners)) }
            return lines
        }
    }

    static func ownSummary(_ item: Row?) -> String {
        guard let item else { return "EMI’s TCP check and sent byte count are unavailable." }
        var lines = item.lines()
        if item.partial { lines.append("EMI’s TCP check was incomplete.") }
        if lines.isEmpty { lines.append("No established or listening TCP sockets seen for EMI.") }
        lines.append("One snapshot only. UDP, past traffic and EMI’s sent bytes are unknown.")
        return lines.joined(separator: "\n")
    }

    struct Sample {
        var rows: [Row] = []
        var checked = 0
        var partial = false
    }

    // Compare *names seen with a non-loopback peer*, never IPs or executable identities.
    // Rotating the in-memory key also invalidates work already queued when the user clears.
    final class History {
        private let lock = NSLock()
        private var generation = UUID()
        private var key = SymmetricKey(size: .bits256)
        private var last: Set<Data>?

        func token() -> UUID {
            lock.lock(); defer { lock.unlock() }
            return generation
        }
        func clear() {
            lock.lock(); defer { lock.unlock() }
            generation = UUID()
            key = SymmetricKey(size: .bits256)
            last = nil
        }

        func describe(_ sample: Sample, traffic: String, token: UUID) -> String {
            guard let sampleKey = lock.withLock({ generation == token ? key : nil }) else {
                return "Check cancelled."
            }
            let names = Set(sample.rows.filter { !$0.peers.isEmpty }.map(\.name))
            let tags = names.map { ($0, Data(HMAC<SHA256>.authenticationCode(for: Data($0.utf8), using: sampleKey))) }
            let snapshot = Set(tags.map { $0.1 })
            // Neither computing the tags nor formatting the report blocks Clear.
            let previous: Set<Data>? = lock.withLock {
                guard generation == token else { return nil }
                defer { last = sample.checked > 0 ? snapshot : nil }
                return last
            }
            guard self.token() == token else { return "Check cancelled." }
            guard sample.checked > 0 else {
                return "Process details unavailable. macOS may limit access.\n\n" + traffic
            }
            let fresh = Set(tags.compactMap { previous?.contains($0.1) == false ? $0.0 : nil })
            func rank(_ row: Row) -> Int {
                if !row.peers.isEmpty { return fresh.contains(row.name) ? 0 : 1 }
                return row.listeners.isEmpty ? 3 : 2
            }
            let visible = sample.rows.sorted { (rank($0), $0.pid) < (rank($1), $1.pid) }
            var top = "TCP snapshot · \(sample.checked) processes checked for your account."
            if sample.partial { top += " Some entries were unavailable or skipped." }
            if visible.isEmpty { top += " No established connections or listeners seen." }
            if visible.count > 8 { top += " Showing 8 of \(visible.count) matches." }
            var sections = [top]
            if !fresh.isEmpty {
                sections.append("New here = name not seen with a non-loopback peer in your last check. Either check may miss activity.")
            }
            for row in visible.prefix(8) {
                let tag = rank(row) == 0 ? " · New here" : ""
                let title = "\(safeName(row.name)) · PID \(row.pid)\(tag)"
                sections.append(([title] + row.lines()).joined(separator: "\n"))
            }
            sections.append(traffic)
            sections.append("Connections can be idle or local. Listening means waiting for connections. Internet access is unconfirmed.")
            sections.append("UDP, short sessions and hidden processes can be missed. Names may be shortened or copied. Check unfamiliar names in Activity Monitor → Network.")
            return sections.joined(separator: "\n\n")
        }
    }

    static func safeName(_ input: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._ ()")
        let label = input.unicodeScalars.prefix(32).map { allowed.contains($0) ? String($0) : "?" }.joined()
        return label.trimmingCharacters(in: .whitespaces).isEmpty ? "Unnamed process" : label
    }

    // Local prototype only. The installed Darwin SDK exports these functions but libproc.h
    // marks them private and subject to change. Reject unfamiliar layouts and access failures.
    private static func localSample() -> Sample {
        let user = getuid()
        guard user != 0, user == geteuid() else { return Sample() }
        var pids = [pid_t](repeating: 0, count: 1024)
        let capacity = Int32(pids.count * MemoryLayout<pid_t>.stride)
        let length = proc_listpids(UInt32(PROC_UID_ONLY), user, &pids, capacity)
        let stride = MemoryLayout<pid_t>.stride
        guard length > 0, length <= capacity, Int(length) % stride == 0 else { return Sample() }
        var result = Sample(partial: length == capacity)
        var remaining = 4096
        for pid in pids.prefix(Int(length) / stride) where pid > 0 {
            guard remaining > 0 else { result.partial = true; break }
            guard let row = inspect(pid, user: user, remaining: &remaining) else {
                result.partial = true; continue
            }
            result.checked += 1
            if row.partial { result.partial = true }
            if row.hasTCP { result.rows.append(row) }
        }
        return result
    }

    private struct Owner: Equatable {
        let started, micros: UInt64
        let name: String
    }
    private static func owner(_ pid: pid_t, user: uid_t) -> Owner? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_pid == pid, info.pbi_ruid == user, info.pbi_uid == user else { return nil }
        func label<T>(_ field: T) -> String {
            withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        let name = label(info.pbi_name)
        return Owner(started: info.pbi_start_tvsec, micros: info.pbi_start_tvusec,
                     name: name.isEmpty ? label(info.pbi_comm) : name)
    }

    private static func inspect(_ pid: pid_t, user: uid_t, remaining: inout Int) -> Row? {
        guard let initial = owner(pid, user: user) else { return nil }
        var items = [proc_fdinfo](repeating: proc_fdinfo(), count: 1024)
        let stride = MemoryLayout<proc_fdinfo>.stride
        let capacity = Int32(items.count * stride)
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &items, capacity)
        guard bytes > 0, bytes <= capacity, Int(bytes) % stride == 0 else { return nil }
        var row = Row(pid: pid, name: initial.name, partial: bytes == capacity)
        for fd in items.prefix(Int(bytes) / stride) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
            guard remaining > 0 else { row.partial = true; break }
            remaining -= 1
            var details = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &details, size) == size
            else { row.partial = true; continue }
            row.record(details.psi)
        }
        // A PID may have been recycled or changed credentials during the sample.
        return initial == owner(pid, user: user) ? row : nil
    }

    struct Counters: Equatable {
        let received, sent: UInt64
    }
    typealias Interfaces = [UInt16: Counters]

    private static func interfaceCounters() -> Interfaces? {
        var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var count = 0
        guard sysctl(&query, 6, nil, &count, nil, 0) == 0, count > 0, count <= 1_048_576 else { return nil }
        var data = [UInt8](repeating: 0, count: count)
        guard sysctl(&query, 6, &data, &count, nil, 0) == 0, count <= data.count else { return nil }
        return data.withUnsafeBytes { counters(UnsafeRawBufferPointer(rebasing: $0.prefix(count))) }
    }

    // Only the en* interface indexes and 64-bit counters survive parsing this local route table.
    static func counters(_ buffer: UnsafeRawBufferPointer) -> Interfaces? {
        var result = Interfaces()
        var offset = 0
        let headerSize = MemoryLayout<if_msghdr2>.size
        guard let nameOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data),
              let lengthOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_nlen) else { return nil }
        while offset < buffer.count {
            guard buffer.count - offset >= 4 else { return nil }
            let length = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length >= 4, length <= buffer.count - offset, buffer[offset + 2] == RTM_VERSION else { return nil }
            defer { offset += length }
            guard buffer[offset + 3] == RTM_IFINFO2 else { continue }
            guard length >= headerSize else { return nil }
            let message = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            guard message.ifm_flags & IFF_UP != 0 else { continue }
            // Interface info starts with a link address. No MAC or IP addresses are used.
            guard message.ifm_addrs & (2 * RTA_IFP - 1) == RTA_IFP, length >= headerSize + nameOffset else { return nil }
            let entry = offset + headerSize
            let size = Int(buffer[entry])
            let n = Int(buffer[entry + lengthOffset])
            guard buffer[entry + 1] == AF_LINK, size <= length - headerSize, nameOffset + n <= size else { return nil }
            let start = entry + nameOffset
            let name = buffer[start..<(start+n)]
            guard n >= 3, name.starts(with: "en".utf8), name.dropFirst(2).allSatisfy({ (48...57).contains($0) }) else { continue }
            guard result[message.ifm_index] == nil else { return nil }
            result[message.ifm_index] = Counters(received: message.ifm_data.ifi_ibytes, sent: message.ifm_data.ifi_obytes)
        }
        return result.isEmpty ? nil : result
    }

    static func trafficSummary(_ first: Interfaces?, _ last: Interfaces?, seconds: Double) -> String {
        let failure = "Mac traffic totals unavailable. Per-process byte counts are unknown."
        guard let first, let last, !first.isEmpty, first.keys == last.keys,
              (0.5...5).contains(seconds) else { return failure }
        var received: UInt64 = 0, sent: UInt64 = 0
        for (index, a) in first {
            guard let b = last[index], a.received <= b.received, a.sent <= b.sent else { return failure }
            let incoming = received.addingReportingOverflow(b.received - a.received)
            let outgoing = sent.addingReportingOverflow(b.sent - a.sent)
            guard !incoming.overflow, !outgoing.overflow else { return failure }
            received = incoming.partialValue
            sent = outgoing.partialValue
        }
        let interval = String(format: "%.1f", seconds)
        return "Mac · Wi-Fi and Ethernet (en*) over \(interval) s\n\(sent) bytes sent · \(received) received\nMay include local traffic. Per-process byte counts are unknown."
    }
}
