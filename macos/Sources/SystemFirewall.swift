import Foundation
import Darwin

// The one audited, argument-free application adapter. Invoke Apple's fixed,
// read-only command only on the manual worker. No shell, inherited environment,
// writable working directory, rule list, prompts, arbitrary paths or options.
enum SystemFirewall {
    private static let slot = DispatchSemaphore(value:1)

    static func read() -> FirewallReview.Reading {
        guard slot.wait(timeout:.now()) == .success else { return .timeout }
        let task = Process()
        let pipe = Pipe()
        let finished = DispatchSemaphore(value:0)
        task.executableURL = URL(fileURLWithPath:"/usr/libexec/ApplicationFirewall/socketfilterfw")
        task.arguments = ["--getglobalstate"]
        task.currentDirectoryURL = URL(fileURLWithPath:"/",isDirectory:true)
        task.environment = ["PATH":"/usr/bin:/bin","LANG":"C","LC_ALL":"C"]
        task.standardInput = FileHandle.nullDevice
        // Unexpected diagnostics on either stream invalidate the entire reply.
        task.standardOutput = pipe
        task.standardError = pipe
        task.terminationHandler = { _ in
            finished.signal()
            slot.signal()
        }
        let deadline = DispatchTime.now() + .milliseconds(1500)
        do { try task.run() } catch {
            slot.signal()
            return .denied
        }
        guard finished.wait(timeout:deadline) == .success else {
            // Only our own transient query. A delayed exit holds the slot.
            if task.isRunning { task.terminate() }
            return .timeout
        }
        let input = pipe.fileHandleForReading
        defer { try? input.close() }
        let fd = input.fileDescriptor
        guard fcntl(fd,F_SETFL,O_NONBLOCK) == 0 else { return .unavailable }
        var bytes = [UInt8](repeating:0,count:257)
        let count = bytes.withUnsafeMutableBytes { Darwin.read(fd,$0.baseAddress,$0.count) }
        var tail: UInt8 = 0
        guard count > 0, count <= 256, Darwin.read(fd,&tail,1) == 0 else { return .malformed }
        return .parse(Data(bytes.prefix(count)),exit:task.terminationStatus,clean:task.terminationReason == .exit)
    }
}
