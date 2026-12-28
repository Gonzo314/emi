import AppKit
import Darwin
import Security

// Before adding a release, verify its predecessor independently, then add its
// code directory hash here. A display name, path or bundle identifier alone
// must NEVER authorize a request to quit. Local builds have no Team ID.
enum LegacyEMI {
    struct Identity: Equatable {
        let id: String
        let build: Int
        let hash: String
        init(_ id: String, _ build: Int, _ hash: String) {
            self.id = id
            self.build = build
            self.hash = hash
        }
    }
    static let known = [
        Identity("local.emi.shield.tracker",1,"dbb9cec58f33f077ed654d239586f654da9dcafe"),
        Identity("local.emi.signature",2,"50a0ed5363c0becd34ead68f69097a7a0d0d8870"),
        Identity("local.emi.signature",3,"48797875d7f359f79a1623772cd381cadf7b9b7e"),
        Identity("local.emi.shield.trial",4,"1c3f0fb0c27b9f99472674421692e3b3d261aba0"),
        Identity("local.emi.development",6,"ceea811abb366a2844f382acb4a49b5a7d144cf7"),
        Identity("local.emi.development",7,"c9193aa8b51e50ba7283d8a5f6908d4bc398905f"),
        Identity("local.emi.development",8,"ff73109161aa604e26bdc42b339d6983dead0b8b"),
        Identity("local.emi.development.b9",9,"c8664b12f5de1bd77c895cebb8fc49bab2199118"),
        Identity("local.emi.development.b10",10,"4dc0dce75a8e197aff34ab33e478a917d548a5c5"),
        Identity("local.emi.development.b11",11,"7d3b74e3afabbde9f930c1155698620e0e7d5794"),
        Identity("local.emi.development.b12",12,"658383f98dc0126bd152e63372f42d29e8968095"),
        Identity("local.emi.development.b13",13,"ffa12d1a15e7f3d477e1e83c44578590c5da99cb"),
        Identity("local.emi.development.b14",14,"fc96b45d72617e01080e18c1899c77aeb3c50c8e"),
        Identity("local.emi.development.b15",15,"4bdb0c48b2988090cb78dba85350036c600476dd")
    ]
    static let identifiers = Set(known.map(\.id))

    static func canReplace(_ identity: Identity?, expected id: String, build: Int) -> Bool {
        guard let identity, identity.id == id, identity.build < build else { return false }
        return known.contains(identity)
    }

    static func identity(_ code: SecStaticCode) -> Identity? {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code,SecCSFlags(),&info) == errSecSuccess,
              let fields = info as? [String:Any],
              let hash = fields[kSecCodeInfoUnique as String] as? Data,
              let id = fields[kSecCodeInfoIdentifier as String] as? String,
              let plist = fields[kSecCodeInfoPList as String] as? [String:Any],
              plist["CFBundleIdentifier"] as? String == id,
              let version = plist["CFBundleVersion"] as? String, let build = Int(version) else { return nil }
        return Identity(id,build,hash.map { String(format:"%02x",$0) }.joined())
    }

    static func sameUser(_ pid: pid_t) -> Bool {
        guard pid > 0, pid != getpid(), getuid() != 0, getuid() == geteuid() else { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue:info))
        return proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size) == size &&
            info.pbi_pid == pid && info.pbi_uid == getuid() && info.pbi_ruid == getuid()
    }

    // Only called on a worker and only for prior bundle IDs in the current login.
    static func verified(_ pid: pid_t, expected id: String, build: Int) -> Bool {
        guard identifiers.contains(id), sameUser(pid) else { return false }
        var guest: SecCode?
        var binary: SecStaticCode?
        let attrs = [kSecGuestAttributePid as String: NSNumber(value:pid)] as CFDictionary
        let offline = SecCSFlags.noNetworkAccess
        guard SecCodeCopyGuestWithAttributes(nil,attrs,SecCSFlags(),&guest) == errSecSuccess,
              let guest, SecCodeCheckValidity(guest,offline,nil) == errSecSuccess,
              SecCodeCopyStaticCode(guest,SecCSFlags(),&binary) == errSecSuccess, let binary,
              canReplace(identity(binary),expected:id,build:build) else { return false }
        return sameUser(pid)
    }
}

// One empty, stable inode per account. Keep the descriptor open throughout
// the process lifetime. Never unlink the path on quit or on a failed attempt.
final class InstanceLock {
    enum Result { case held, busy, unavailable }
    private var descriptor: Int32 = -1
    private let file: String
    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")) {
        file = directory.appendingPathComponent(".local.emi.instance.lock").path
    }
    func acquire() -> Result {
        if descriptor >= 0 { return .held }
        let fd = open(file,O_RDWR | O_CREAT | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC,0o600)
        guard fd >= 0 else { return .unavailable }
        var s = stat()
        guard fstat(fd,&s) == 0, s.st_uid == geteuid(), s.st_mode & 0o170777 == 0o100600,
              s.st_nlink == 1, s.st_size == 0 else { close(fd); return .unavailable }
        guard flock(fd,LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(fd)
            return busy ? .busy : .unavailable
        }
        descriptor = fd
        return .held
    }
    deinit { if descriptor >= 0 { close(descriptor) } }
}

// One instance can be between launch and exit without ever starting a watcher.
// Only a lock holder with no pending older instance may show the menu item.
enum Handoff {
    enum Step: Equatable { case start, leave, wait, checkOlder, warn }
    static func step(_ lock: InstanceLock.Result, prior: Bool, replacingOwner: Bool,
                     timeout: Bool, waitingForExit: Bool, quietStart: Bool = false) -> Step {
        // Login must not displace a live session, lose its journal or show a dialog.
        if quietStart && (lock != .held || prior || waitingForExit) { return .leave }
        if lock == .unavailable { return .warn }
        if waitingForExit { return timeout ? .warn : .wait }
        if lock == .busy && !replacingOwner { return timeout ? .leave : .wait }
        if prior { return timeout ? .warn : .checkOlder }
        return lock == .held ? .start : .leave
    }
}

final class InstanceCoordinator {
    private let lock = InstanceLock()
    private var observation: NSKeyValueObservation?
    private var begin: (() -> Void)?
    private var running = false
    private var checking = false
    private var scheduled = false
    private var ended = false
    private var waiting = [NSRunningApplication]()
    private var skipped = [NSRunningApplication]()
    private var deadline: TimeInterval = 0
    private let build = Int(Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "") ?? 0

    private var quiet = true
    func launch(quiet: Bool, _ start: @escaping () -> Void) {
        self.quiet = quiet
        begin = start
        guard build > 0 else { stopWithExplanation(); return }
        // didLaunchApplicationNotification omits menu-bar agents. KVO covers
        // them too. Never retain or log the list of unrelated apps.
        observation = NSWorkspace.shared.observe(\.runningApplications,options:[.new]) { [weak self] _, change in
            guard change.kind != .removal else { return }
            if let apps = change.newValue, !apps.contains(where: {
                LegacyEMI.identifiers.contains($0.bundleIdentifier ?? "")
            }) { return }
            DispatchQueue.main.async { self?.schedule() }
        }
        advance()
    }
    private func schedule(after delay: TimeInterval = 0.1) {
        guard !scheduled, !ended else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
            self?.scheduled = false
            self?.advance()
        }
    }
    private func advance() {
        guard !checking, !ended else { return }
        waiting.removeAll { $0.isTerminated }
        skipped.removeAll { $0.isTerminated }
        let prior = LegacyEMI.identifiers.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier:$0) }
            .filter { app in
                app.processIdentifier != getpid() && !app.isTerminated &&
                !skipped.contains(where:{ $0.isEqual(app) })
            }
        if running && waiting.isEmpty && prior.isEmpty { deadline = 0; return }
        let now = ProcessInfo.processInfo.systemUptime
        if deadline == 0 { deadline = now + 5 }
        let held = lock.acquire()
        // From build 9 onward an older, cooperating holder may itself have
        // the lock. Never ask a sibling of the same or a newer build to quit.
        let owner = prior.contains { ($0.bundleIdentifier ?? "").hasPrefix("local.emi.development.b") }
        switch Handoff.step(held,prior:!prior.isEmpty,replacingOwner:owner,timeout:now>=deadline,
                            waitingForExit:!waiting.isEmpty,quietStart:quiet && !running) {
        case .leave:
            ended = true
            NSApp.terminate(nil)
        case .warn:
            if running { skipped.append(contentsOf:prior) }
            stopWithExplanation()
        case .wait:
            schedule()
        case .start:
            deadline = 0
            guard !running else { return }
            running = true
            let action = begin
            begin = nil
            action?()
        case .checkOlder:
            guard prior.allSatisfy(\.isFinishedLaunching) else { schedule(); return }
            verify(prior)
        }
    }
    private func verify(_ prior: [NSRunningApplication]) {
        checking = true
        let work = prior.map { ($0.processIdentifier,$0.bundleIdentifier ?? "") }
        DispatchQueue.global(qos:.userInitiated).async { [weak self,build] in
            let valid = work.map { LegacyEMI.verified($0.0,expected:$0.1,build:build) }
            DispatchQueue.main.async {
                guard let self, !self.ended else { return }
                self.checking = false
                var peers = [NSRunningApplication]()
                for (i,app) in prior.enumerated() where !app.isTerminated {
                    let (pid,id) = work[i]
                    guard valid[i], let current = NSRunningApplication(processIdentifier:pid),
                          current.isEqual(app), current.bundleIdentifier == id, LegacyEMI.sameUser(pid) else {
                        if self.running { self.skipped.append(app); continue }
                        self.stopWithExplanation()
                        return
                    }
                    peers.append(app)
                }
                for app in peers where !app.isTerminated {
                    // This is a normal Quit request. Never signal, force or target a PID by name.
                    _ = app.terminate()
                    self.waiting.append(app)
                }
                self.schedule()
            }
        }
    }
    private func stopWithExplanation() {
        waiting.removeAll()
        deadline = 0
        if !running { ended = true; observation = nil }
        if quiet || !NSApp.isActive {
            if !running { NSApp.terminate(nil) }
            return
        }
        let alert = NSAlert()
        alert.messageText = running ? "Another copy may still be open" : "EMI couldn’t start a single session"
        alert.informativeText = "Check the version in the ••• menu. Quit the previous copy normally, then open the version you want. EMI won’t force another app to quit."
        alert.addButton(withTitle:"OK")
        alert.runModal()
        if !running { NSApp.terminate(nil) }
    }
}
