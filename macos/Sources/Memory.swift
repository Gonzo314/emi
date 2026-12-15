import Foundation
import CryptoKit
import Darwin
import Security

// One optional comparison point. Never feed these results to the live tracker
// as observations or treat a familiar file as trusted.
protocol MemoryKeys {
    func load() throws -> SymmetricKey?
    func insert(_ key: SymmetricKey) throws
    func erase() throws
}

private enum MemoryError: Error { case key, storage, invalid }

// Local ad-hoc builds lack provisioned keychain access groups. Use the user's
// default file-based keychain only. macOS ignores the modern no-UI options for
// legacy items. Scope the legacy interaction flag to one serial transaction.
// Leaving synchronizable unset excludes iCloud items (see SecItem.h).
private struct LocalMemoryKeys: MemoryKeys {
    private func transact<T>(adding: Bool = false, _ action: ([String: Any]) throws -> T) throws -> T {
        var before = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&before) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else { throw MemoryError.key }
        defer { SecKeychainSetUserInteractionAllowed(before.boolValue) }
        var selected: SecKeychain?
        guard SecKeychainCopyDefault(&selected) == errSecSuccess, let selected else { throw MemoryError.key }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.emi.development.memory",
            kSecAttrAccount as String: "reference-v1"
        ]
        if adding { query[kSecUseKeychain as String] = selected }
        else { query[kSecMatchSearchList as String] = [selected] }
        return try action(query)
    }

    func load() throws -> SymmetricKey? {
        try transact { base in
            var query = base
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = result as? Data, data.count == 32 else { throw MemoryError.key }
            return SymmetricKey(data: data)
        }
    }

    func insert(_ key: SymmetricKey) throws {
        try transact(adding: true) { base in
            var query = base
            query[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw MemoryError.key }
        }
    }

    func erase() throws {
        try transact { query in
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw MemoryError.key }
        }
    }
}

private struct Reference: Codable {
    static let purpose = Data("EMI startup and proxy reference v1".utf8)
    let date: Date
    let tables: [[String: Data]]
    let proxy: Data

    private static func nameHash(_ name: String) -> String {
        Data(SHA256.hash(data: Data(name.utf8))).base64EncodedString()
    }

    private static func metadata(_ e: Entry) -> Data {
        let fields = "\(e.identity)/\(e.size)/\(e.mode)/\(e.changeSec)/\(e.changeNS)"
        return Data(SHA256.hash(data: Data(fields.utf8)))
    }

    private static func proxyHash(_ value: ProxyInfo) -> Data {
        Data(SHA256.hash(data: Data([value.active ? 1 : 0]) + value.digest))
    }

    init?(_ state: Snapshot) {
        guard state.tables.count == areas.count, let proxy = state.proxy,
              state.tables.allSatisfy({ ($0?.count ?? 1501) <= 1500 }) else { return nil }
        self.date = Date()
        self.tables = state.tables.compactMap { $0 }.map { table in
            table.reduce(into: [:]) { $0[Self.nameHash($1.key)] = Self.metadata($1.value) }
        }
        self.proxy = Self.proxyHash(proxy)
    }

    var time: String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func decrypt(_ data: Data, key: SymmetricKey) throws -> Reference {
        let box = try AES.GCM.SealedBox(combined: data)
        let plain = try AES.GCM.open(box, using: key, authenticating: purpose)
        let ref = try JSONDecoder().decode(Self.self, from: plain)
        guard ref.tables.count == areas.count, ref.tables.allSatisfy({ $0.count <= 1500 }),
              ref.proxy.count == 32 else { throw MemoryError.invalid }
        return ref
    }

    func encrypt(key: SymmetricKey) throws -> Data {
        let plain = try JSONEncoder().encode(self)
        guard let data = try AES.GCM.seal(plain, using: key, authenticating: Self.purpose).combined else {
            throw MemoryError.invalid
        }
        return data
    }

    func diff(_ state: Snapshot) -> (String, Bool) {
        var lines = ["Compared with \(time)"]
        var gaps = [String]()
        var changed = false
        for i in areas.indices {
            let label = areas[i].label
            guard state.tables.indices.contains(i), let listing = state.tables[i], listing.count <= 1500 else {
                gaps.append(label)
                continue
            }
            var remaining = tables[i]
            var added = [String](), modified = [String]()
            for (name, entry) in listing {
                guard let old = remaining.removeValue(forKey: Self.nameHash(name)) else {
                    added.append(displayName(name))
                    continue
                }
                if old != Self.metadata(entry) { modified.append(displayName(name)) }
            }
            var updates = [String]()
            for (action, names) in [("added", added), ("changed", modified)] where !names.isEmpty {
                let examples = names.sorted().prefix(2).joined(separator: ", ")
                let more = names.count > 2 ? ", …" : ""
                updates.append("\(names.count) \(action) (\(examples)\(more))")
            }
            if !remaining.isEmpty { updates.append("\(remaining.count) removed") }
            if !updates.isEmpty {
                lines.append(label + " · " + updates.joined(separator: " · "))
                changed = true
            }
        }
        if let current = state.proxy {
            if proxy != Self.proxyHash(current) {
                lines.append("Global proxy settings changed.")
                changed = true
            }
        } else { gaps.append("Global proxy") }
        if !gaps.isEmpty { lines.append("Not compared · " + gaps.joined(separator: ", ")) }
        if changed {
            lines.append("Check recent installs, updates or VPN changes. EMI can’t tell who made these changes or when.")
        } else if gaps.count == areas.count + 1 {
            lines.append("No sources available. Try again later.")
        } else {
            lines.append("No differences in the sources checked. Changes between checks can be missed.")
        }
        return (lines.joined(separator: "\n"), changed)
    }
}

// Operate on fixed names relative to a private, already opened directory.
// No symlink traversal, hard-linked references or reads from special files.
private final class ReferenceFolder {
    private let fd: Int32
    private let file = "reference.enc"
    private static let limit = 1_048_576

    init?(_ support: URL, create: Bool = false) throws {
        let root = open(support.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard root >= 0 else { throw MemoryError.storage }
        defer { close(root) }
        let folder = "EMI Memory"
        if create, mkdirat(root, folder, 0o700) != 0, errno != EEXIST { throw MemoryError.storage }
        let dir = openat(root, folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if dir < 0 && errno == ENOENT && !create { return nil }
        guard dir >= 0 else { throw MemoryError.storage }
        var info = stat()
        guard fstat(dir, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700 else {
            close(dir)
            throw MemoryError.storage
        }
        fd = dir
    }
    deinit { close(fd) }

    func info() throws -> stat? {
        var item = stat()
        if fstatat(fd, file, &item, AT_SYMLINK_NOFOLLOW) != 0 {
            if errno == ENOENT { return nil }
            throw MemoryError.storage
        }
        guard item.st_mode & 0o170000 == 0o100000, item.st_uid == geteuid(),
              item.st_nlink == 1, item.st_mode & 0o777 == 0o600 else { throw MemoryError.storage }
        return item
    }

    private func unchanged(_ current: stat, _ previous: stat) -> Bool {
        current.st_dev == previous.st_dev && current.st_ino == previous.st_ino &&
        current.st_size == previous.st_size && current.st_nlink == 1 &&
        current.st_ctimespec.tv_sec == previous.st_ctimespec.tv_sec &&
        current.st_ctimespec.tv_nsec == previous.st_ctimespec.tv_nsec
    }

    func read(_ item: stat) throws -> Data {
        guard item.st_size > 0, item.st_size <= Self.limit else { throw MemoryError.invalid }
        let source = openat(fd, file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { throw MemoryError.storage }
        defer { close(source) }
        var opened = stat()
        guard fstat(source, &opened) == 0, unchanged(opened, item) else { throw MemoryError.storage }
        var data = Data(count: Int(opened.st_size))
        let count = data.withUnsafeMutableBytes { Darwin.read(source, $0.baseAddress, $0.count) }
        guard count == data.count else { throw MemoryError.storage }
        return data
    }

    func replace(_ data: Data, previous: stat?) throws {
        guard data.count <= Self.limit else { throw MemoryError.invalid }
        let temp = "." + UUID().uuidString
        let target = openat(fd, temp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard target >= 0 else { throw MemoryError.storage }
        defer { close(target) }
        var committed = false
        defer { if !committed { unlinkat(fd, temp, 0) } }
        let count = data.withUnsafeBytes { Darwin.write(target, $0.baseAddress, $0.count) }
        guard count == data.count, fsync(target) == 0 else { throw MemoryError.storage }
        if let previous {
            guard let current = try info(), unchanged(current, previous) else { throw MemoryError.storage }
        }
        guard renameatx_np(fd, temp, fd, file, previous == nil ? UInt32(RENAME_EXCL) : 0) == 0
        else { throw MemoryError.storage }
        committed = true
    }

    func remove() throws {
        if try info() != nil, unlinkat(fd, file, 0) != 0 { throw MemoryError.storage }
    }
}

final class MacMemory {
    private static let lock = NSLock()
    private let support: URL
    private let keys: MemoryKeys

    convenience init() {
        self.init(support: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support"), keys: LocalMemoryKeys())
    }

    init(support: URL, keys: MemoryKeys) {
        self.support = support
        self.keys = keys
    }

    // Treat an inaccessible file as present to avoid offering a fresh save.
    var exists: Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        do { return try ReferenceFolder(support)?.info() != nil }
        catch { return true }
    }

    private let unavailable = "EMI couldn’t open the reference. Check your login keychain or try again with the build that saved it. Nothing was replaced."

    func compare(_ snapshot: Snapshot) -> (summary: String, changed: Bool) {
        let result = comparison(snapshot)
        return (result.summary, result.changed)
    }

    // Availability here describes the reference only. The report lists any
    // unreadable current sources separately and never infers removals there.
    func comparison(_ snapshot: Snapshot) -> (summary: String, changed: Bool, available: Bool) {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        do {
            guard let folder = try ReferenceFolder(support), let item = try folder.info() else {
                return ("No saved reference. Save one to compare startup files and proxy settings after a restart.", false, false)
            }
            guard let key = try keys.load() else { return (unavailable, false, false) }
            let (summary, changed) = try Reference.decrypt(folder.read(item), key: key).diff(snapshot)
            return (summary, changed, true)
        } catch { return (unavailable, false, false) }
    }

    func save(_ snapshot: Snapshot) -> String {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        guard let reference = Reference(snapshot) else {
            return "Not saved. EMI needs all four sources. Try again when they’re available."
        }
        var created = false
        do {
            guard let folder = try ReferenceFolder(support, create: true) else { throw MemoryError.storage }
            let previous = try folder.info()
            let key: SymmetricKey
            if let previous {
                guard let old = try keys.load() else { return unavailable }
                _ = try Reference.decrypt(folder.read(previous), key: old)
                key = old
            } else {
                key = SymmetricKey(size: .bits256)
                try keys.insert(key)
                created = true
            }
            try folder.replace(reference.encrypt(key: key), previous: previous)
            return "Reference saved · \(reference.time)\nEMI will compare against this point until you replace or forget it."
        } catch {
            if created {
                do { try keys.erase() }
                catch { return "Save failed. A Keychain item remains. Use Forget to try removing it." }
            }
            return "Not saved. Check storage and Keychain access. Use Forget only if you want to discard the previous reference."
        }
    }

    func forget() -> String {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        do {
            let folder = try ReferenceFolder(support)
            _ = try folder?.info()
            try keys.erase()
            do { try folder?.remove() }
            catch { return "Key removed. EMI couldn’t remove the encrypted file. Try Forget again." }
            return "Reference removed. No matching key in the current default Keychain. Session history is separate."
        } catch { return "EMI couldn’t forget the reference. Check storage and Keychain access and try again." }
    }
}
