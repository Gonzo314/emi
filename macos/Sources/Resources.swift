import Darwin
import Foundation

// Only report() enumerates processes. Call it once on a worker for an explicit review.
// No timer, command lines, paths, window titles, saved profiles or history.
enum ResourceReview {
    struct CPU {
        let user, systemTicks, idle, nice: UInt32

        func busy(since old: CPU) -> Double? {
            guard user >= old.user, systemTicks >= old.systemTicks,
                  idle >= old.idle, nice >= old.nice else { return nil }
            let work = Double(user - old.user) + Double(systemTicks - old.systemTicks) + Double(nice - old.nice)
            let total = work + Double(idle - old.idle)
            return total > 0 ? work * 100 / total : nil
        }
    }

    struct Counter {
        let name: String
        let start, tick, user, kernel, footprint, energyNJ: UInt64
    }

    struct Sample {
        var readings = [pid_t: Counter]()
        var listed = 0
        var capped = false
    }

    struct Reading {
        let label: String
        let cpu, mib: Double
        let energyMJ: Double?
    }

    static func safeName(_ input: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._ ")
        let clean = input.unicodeScalars.prefix(32).map { allowed.contains($0) ? String($0) : "?" }.joined()
        let name = clean.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Process" : name
    }

    static func compare(_ old: Sample, _ new: Sample) -> [Reading] {
        new.readings.compactMap { pid, end in
            // Drop changed identities, interrupted measurements and reset CPU counters.
            guard let start = old.readings[pid], end.start > 0, end.start == start.start,
                  end.name == start.name, end.tick > start.tick,
                  end.user >= start.user, end.kernel >= start.kernel else { return nil }
            // XNU fills both time counters in Mach ticks, the same units as mach_absolute_time().
            let work = Double(end.user - start.user) + Double(end.kernel - start.kernel)
            let cpu = 100 * work / Double(end.tick - start.tick)
            // A zero may also mean no supported energy counter. Never present it as free activity.
            let mj = end.energyNJ > start.energyNJ ? Double(end.energyNJ - start.energyNJ) / 1e6 : nil
            return Reading(label: "\(safeName(end.name)) (#\(pid))", cpu: cpu,
                           mib: Double(end.footprint) / 1_048_576, energyMJ: mj)
        }
    }

    static func ram(total: UInt64, freePages: UInt32, pageSize: UInt64) -> String? {
        guard total > 0, pageSize > 0, UInt64(freePages) <= total / pageSize else { return nil }
        let used = total - UInt64(freePages) * pageSize
        return String(format: "%.1f of %.1f GiB including cache", Double(used) / 1_073_741_824,
                      Double(total) / 1_073_741_824)
    }

    static func format(old: Sample, new: Sample, busy: Double?, memory: String?, seconds: Double) -> String {
        let goodInterval = (0.5...3.0).contains(seconds)
        let title = goodInterval ? String(format: "This Mac  ·  %.1f s sample", seconds) : "Sample interrupted"
        let percentage = goodInterval ? busy.map { String(format: "%.1f%%", $0) } : nil
        var lines = [title, "CPU across all cores   \(percentage ?? "Unavailable")",
                     "RAM   \(memory ?? "Unavailable")"]
        guard goodInterval else { return (lines + ["Try again while your Mac is awake."]).joined(separator: "\n") }
        let entries = compare(old, new)
        lines += ["", "Your processes  ·  including background helpers"]
        if entries.isEmpty {
            lines.append("No matching process samples. CPU, memory and energy rankings unavailable.")
        } else {
            func leaders(_ heading: String, _ key: (Reading) -> Double?, _ unit: String, _ empty: String) {
                let pairs: [(String, Double)] = entries.compactMap { entry in
                    guard let value = key(entry), value > 0 else { return nil }
                    return (entry.label, value)
                }
                let top = pairs.sorted { a,b in a.1 == b.1 ? a.0 < b.0 : a.1 > b.1 }.prefix(3)
                lines += ["", heading]
                if top.isEmpty { lines.append(empty) }
                for (name, value) in top {
                    let number = value < 0.1 ? "<0.1" : String(format: "%.1f", value)
                    lines.append("\(number)\(unit)   \(name)")
                }
            }
            lines.append("Matched \(entries.count) of \(new.listed) listed at the end. Others may be missing.")
            if old.capped || new.capped { lines.append("Process limit reached. Results are partial.") }
            leaders("Most CPU  ·  100% is one core", { $0.cpu }, "%", "No increase measured.")
            leaders("Largest memory footprint", { $0.mib }, " MiB", "Unavailable.")
            leaders("Most CPU energy  ·  estimated", { $0.energyMJ }, " mJ", "Unavailable or no increase measured.")
        }
        lines += ["", "Short bursts can be normal. Try again after a busy task finishes.",
                  "Helpers count separately. Window state, GPU use and total battery drain are not measured."]
        return lines.joined(separator: "\n")
    }

    // Darwin's SDK declares libproc interfaces private and subject to change.
    // Keep an unavailable state on unsupported systems. No privileged fallback.
    private static func usage(_ pid: pid_t) -> rusage_info_v6? {
        var counters = rusage_info_v6()
        let result = withUnsafeMutableBytes(of: &counters) { bytes in
            proc_pid_rusage(pid, RUSAGE_INFO_V6, bytes.baseAddress!.assumingMemoryBound(to: rusage_info_t?.self))
        }
        return result == 0 ? counters : nil
    }

    private static func ownedName(_ pid: pid_t) -> String? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: bsd))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size,
              bsd.pbi_pid == pid, bsd.pbi_uid == geteuid(), bsd.pbi_ruid == getuid() else { return nil }
        func name<T>(_ tuple: inout T) -> String {
            withUnsafeBytes(of: &tuple) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
        }
        let registered = name(&bsd.pbi_name)
        return registered.isEmpty ? name(&bsd.pbi_comm) : registered
    }

    private static func processes() -> Sample {
        var sample = Sample()
        guard getuid() != 0, getuid() == geteuid() else { return sample }
        var pids = [pid_t](repeating: 0, count: 1024)
        let bytes = pids.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_UID_ONLY), geteuid(), $0.baseAddress, Int32($0.count))
        }
        guard bytes > 0, Int(bytes) <= pids.count * MemoryLayout<pid_t>.stride,
              Int(bytes) % MemoryLayout<pid_t>.stride == 0 else { return sample }
        let count = Int(bytes) / MemoryLayout<pid_t>.stride
        sample.capped = count >= pids.count
        for pid in pids.prefix(count) where pid > 0 {
            sample.listed += 1
            guard let label = ownedName(pid),
                  let c = usage(pid), c.ri_proc_exit_abstime == 0 else { continue }
            sample.readings[pid] = Counter(name: label, start: c.ri_proc_start_abstime, tick: mach_absolute_time(),
                user: c.ri_user_time, kernel: c.ri_system_time, footprint: c.ri_phys_footprint, energyNJ: c.ri_energy_nj)
        }
        return sample
    }

    private static func cpu(_ host: host_t) -> CPU? {
        var info = host_cpu_load_info()
        let words = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let result = withUnsafeMutablePointer(to: &info) { value in
            value.withMemoryRebound(to: integer_t.self, capacity: words) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count == words else { return nil }
        let t = info.cpu_ticks
        return CPU(user: t.0, systemTicks: t.1, idle: t.2, nice: t.3)
    }

    private static func memory(_ host: host_t) -> String? {
        var info = vm_statistics64()
        let words = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let result = withUnsafeMutablePointer(to: &info) { value in
            value.withMemoryRebound(to: integer_t.self, capacity: words) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count > 0 else { return nil }
        return ram(total: ProcessInfo.processInfo.physicalMemory, freePages: info.free_count, pageSize: UInt64(vm_page_size))
    }

    // A closed panel signals the wait immediately. No polling or extra timer.
    static func samplePair<T>(stop: DispatchSemaphore, read: () -> T) -> (T,T)? {
        guard stop.wait(timeout:.now()) == .timedOut else { return nil }
        let first = read()
        guard stop.wait(timeout:.now() + .seconds(1)) == .timedOut else { return nil }
        return (first,read())
    }

    static func report(stop: DispatchSemaphore) -> String? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let clock = ContinuousClock()
        let start = clock.now
        let before = cpu(host)
        guard let (first,last) = samplePair(stop:stop,read:processes) else { return nil }
        let after = cpu(host)
        let elapsed = start.duration(to: clock.now).components
        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        return format(old: first, new: last, busy: before.flatMap { after?.busy(since: $0) },
                      memory: memory(host), seconds: seconds)
    }

    // No process list here. This only inspects the calling process.
    static func ownReport() -> String {
        let info = usage(getpid())
        var selfUsage = rusage()
        let available = getrusage(RUSAGE_SELF, &selfUsage) == 0
        return ownText(available ? selfUsage : nil, info)
    }

    static func ownText(_ selfUsage: rusage?, _ info: rusage_info_v6?) -> String {
        var cpu = "unavailable"
        var peak = "unavailable"
        if let selfUsage {
            let u = selfUsage.ru_utime, s = selfUsage.ru_stime
            let seconds = Double(u.tv_sec + s.tv_sec) + 1e-6 * Double(Int(u.tv_usec) + Int(s.tv_usec))
            cpu = String(format: "%.2f s", seconds)
            if selfUsage.ru_maxrss > 0 { peak = String(format: "%.1f MiB", Double(selfUsage.ru_maxrss) / 1_048_576) }
        }
        let resident = info.flatMap { $0.ri_resident_size > 0 ? String(format: "%.1f MiB", Double($0.ri_resident_size) / 1_048_576) : nil }
        let energy = info.flatMap { c -> String? in
            guard c.ri_energy_nj > 0 else { return nil }
            return c.ri_energy_nj < 10_000 ? "<0.01 mJ" : String(format: "%.2f mJ", Double(c.ri_energy_nj) / 1e6)
        }
        return "CPU time since launch   \(cpu)\nRAM   \(resident ?? "unavailable") now · \(peak) peak\nCPU energy since launch   \(energy ?? "unavailable") (estimate)"
    }
}
