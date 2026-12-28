import Darwin
import Foundation

// Only pure calculations and formatting. No process enumeration or live sampling.
typealias R = ResourceReview
var checks = 0
func test(_ value: Bool, _ why: String) {
    precondition(value, why)
    checks += 1
}

let c1 = R.CPU(user: 9, systemTicks: 1, idle: 5, nice: 0)
let c2 = R.CPU(user: 19, systemTicks: 3, idle: 85, nice: 8)
test(c2.busy(since: c1) == 20, "busy fraction over all cores")
test(c1.busy(since: c2) == nil && c1.busy(since: c1) == nil, "reset or static host ticks")
test(R.ram(total: 8 << 30, freePages: 131072, pageSize: 16384) == "6.0 of 8.0 GiB including cache", "16 KiB pages")
test(R.ram(total: 8 << 30, freePages: 524288, pageSize: 4096) == "6.0 of 8.0 GiB including cache", "4 KiB pages")
test(R.ram(total: 1, freePages: .max, pageSize: .max) == nil, "invalid VM counters")

func counter(_ time: UInt64, _ cpu: UInt64, name: String = "Sample", birth: UInt64 = 10,
             kernel: UInt64 = 4, energy: UInt64 = 0, memory: UInt64 = 2 << 20) -> R.Counter {
    R.Counter(name: name, start: birth, tick: time, user: cpu, kernel: kernel, footprint: memory, energyNJ: energy)
}
let old = R.Sample(readings: [11: counter(100, 4, energy: 1_000_000)], listed: 1)
let new = R.Sample(readings: [11: counter(200, 160, kernel: 48, energy: 3_500_000)], listed: 2, capped: true)
let rows = R.compare(old, new)
test(rows.count == 1 && rows.first?.cpu == 200, "include kernel time, multicore use may exceed 100%")
test(rows.first?.mib == 2 && rows.first?.energyMJ == 2.5, "MiB footprint and mJ delta")
for bad in [counter(200, 160, birth: 11), counter(200, 160, name: "Other"), counter(200, 2),
            counter(200, 160, kernel: 0), counter(100, 160)] {
    test(R.compare(old, .init(readings: [11: bad])).isEmpty, "PID reuse, name changes or counter reset")
}
test(R.compare(old, .init(readings: [12: counter(200, 160)])).isEmpty, "new PID")
test(R.compare(old, .init(readings: [11: counter(200, 160)])).first?.energyMJ == nil, "energy counter reset")
test(R.safeName("\u{202e}Demo\nx") == "?Demo?x" && R.safeName("   ") == "Process", "display text")
test(R.safeName(String(repeating: "a", count: 100)).count <= 32, "bounded display")

let text = R.format(old: old, new: new, busy: 20, memory: nil, seconds: 1.1)
test(text.contains("1.1 s") && text.contains("200.0%") && text.contains("2.5 mJ"), "units")
test(text.contains("1 of 2") && text.contains("partial") && text.contains("RAM   Unavailable"), "coverage")
let missing = R.format(old: old, new: R.Sample(), busy: nil, memory: nil, seconds: 1)
test(missing.contains("unavailable") && !missing.contains("0.0%") && !missing.contains("Sample (#"), "missing")
test(!R.format(old: old, new: new, busy: 20, memory: nil, seconds: 30).contains("Sample (#"), "sleep or stalled sample")
var a = R.Sample(listed: 5), b = R.Sample(listed: 5)
for i in 1...5 {
    a.readings[pid_t(i)] = counter(100, 4)
    b.readings[pid_t(i)] = counter(200, UInt64(4 + i), memory: UInt64(i << 20))
}
let bounded = R.format(old: a, new: b, busy: nil, memory: nil, seconds: 1)
test(bounded.contains("(#5)") && !bounded.contains("(#2)") && bounded.contains("no increase"), "top three and no fake energy")

var usage = rusage(), info = rusage_info_v6()
usage.ru_utime.tv_usec = 750000
usage.ru_stime.tv_sec = 1
usage.ru_maxrss = 3 << 20
info.ri_resident_size = 2 << 20
info.ri_energy_nj = 250000
let me = R.ownText(usage, info)
test(me.contains("1.75 s") && me.contains("2.0 MiB now") && me.contains("3.0 MiB peak") && me.contains("0.25 mJ"), "self only")
test(!R.ownText(nil, rusage_info_v6()).contains("0.00 mJ"), "unknown self energy")
print("resource checks", checks)

do {
    let stop = DispatchSemaphore(value:0)
    var reads = 0
    stop.signal()
    let closed = ResourceReview.samplePair(stop:stop) { reads += 1; return reads }
    precondition(closed == nil && reads == 0)
    let interrupted = ResourceReview.samplePair(stop:stop) { reads += 1; stop.signal(); return reads }
    precondition(interrupted == nil && reads == 1)
    let success = ResourceReview.samplePair(stop:stop) { reads += 1; return reads }
    precondition(success?.0 == 2 && success?.1 == 3)
    print("Resource cancellation: 3 checks passed.")
}
