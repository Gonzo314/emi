

import Foundation
import SystemConfiguration
import CryptoKit
import Darwin

struct Entry: Equatable {
    let identity: UInt64
    let size: Int64
    let mode: UInt16
    let changeSec: Int
    let changeNS: Int
}
typealias Listing = [String: Entry]

struct Location {
    let label: String
    let path: String
}
let areas = [
    Location(label: "User launch agents", path: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents").path),
    Location(label: "System launch agents", path: "/Library/LaunchAgents"),
    Location(label: "System daemons", path: "/Library/LaunchDaemons")
]

// The periodic scan stays metadata-only. Never follow a link at the directory or entry.
func listEntries(_ folder: String) -> Listing? {

    let fd = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    guard let dir = fdopendir(fd) else { close(fd); return nil }
    defer { closedir(dir) }
    var out: Listing = [:]
    var inspected = 0
    while true {
        errno = 0
        guard let item = readdir(dir) else { return errno == 0 ? out : nil }
        inspected += 1
        // Bound work even when a folder is full of unrelated entries.
        guard inspected <= 4096 else { return nil }
        let length = Int(item.pointee.d_namlen)
        let name = withUnsafePointer(to: &item.pointee.d_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: length + 1) { String(validatingUTF8: $0) }
        }
        guard let name else { return nil }
        guard name.lowercased().hasSuffix(".plist") else { continue }
        guard out.count < 1500, out[name] == nil else { return nil }
        var meta = stat()
        guard fstatat(fd, name, &meta, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        out[name] = Entry(identity: meta.st_ino, size: meta.st_size, mode: meta.st_mode,
                          changeSec: meta.st_ctimespec.tv_sec, changeNS: meta.st_ctimespec.tv_nsec)
    }
    return out
}

struct ProxyInfo: Equatable {
    let active: Bool
    let digest: Data
}
private let disabledProxy = ProxyInfo(active:false,digest:Data(SHA256.hash(data:Data("{}".utf8))))
// Only hash active global endpoints and PAC settings. No addresses are displayed.
func proxyInfo(_ dict: [String: Any]?) -> ProxyInfo? {
    guard let dict else { return nil }

    var selected: [String: Any] = [:]
    for (flag, params) in [("HTTPEnable", ["HTTPProxy", "HTTPPort"]),("HTTPSEnable", ["HTTPSProxy", "HTTPSPort"]),
        ("FTPEnable", ["FTPProxy","FTPPort"]), ("SOCKSEnable", ["SOCKSProxy", "SOCKSPort"]),
        ("ProxyAutoConfigEnable", ["ProxyAutoConfigURLString", "ProxyAutoConfigJavaScript"]), ("ProxyAutoDiscoveryEnable", [])] {
        guard let value = dict[flag] else { continue }
        guard let enabled = value as? NSNumber else { return nil }
        if enabled.boolValue {
            selected[flag] = true
            for key in params {
                guard let field = dict[key] else { continue }
                if key.hasSuffix("Port") {
                    guard let n = field as? NSNumber, (1...65535).contains(n.intValue) else { return nil }
                } else {
                    guard let text = field as? String, text.utf8.count <= 65_536 else { return nil }
                }
                selected[key] = field
            }
        }
    }
    if selected.isEmpty { return disabledProxy }
    guard JSONSerialization.isValidJSONObject(selected), let data = try? JSONSerialization.data(withJSONObject: selected, options: [.sortedKeys]) else { return nil }
    return ProxyInfo(active: !selected.isEmpty, digest: Data(SHA256.hash(data: data)))
}

struct Snapshot {
    let tables: [Listing?]
    let proxy: ProxyInfo?
    var readable: Int { tables.compactMap{$0}.count + (proxy == nil ? 0 : 1) }
}
func sample() -> Snapshot {
    Snapshot(tables: areas.map { listEntries($0.path) }, proxy: proxyInfo(SCDynamicStoreCopyProxies(nil) as? [String: Any]))
}

func displayName(_ name: String) -> String {
    let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")
    // Keep word breaks in startup file names. Do not allow arbitrary whitespace,
    // indentation or invisible characters to change the shape of the journal.
    let words = name.utf8.contains(32) && name.lowercased().hasSuffix(".plist")
    let scalars = name.unicodeScalars
    let safe = scalars.indices.map { index -> String in
        let s = scalars[index]
        if words, s == " ", index != scalars.startIndex, scalars.index(after:index) != scalars.endIndex,
           allowed.contains(scalars[scalars.index(before:index)]),
           allowed.contains(scalars[scalars.index(after:index)]) { return " " }
        return allowed.contains(s) ? String(s) : "?"
    }.joined()
    return safe.count > 84 ? String(safe.prefix(38)) + "…" + String(safe.suffix(38)) : safe
}
// A transient hand-off, not part of the journal or saved reference.
struct StartupCandidate: Equatable {
    let area: Int
    let name: String
    let entry: Entry
    let added: Bool
    var inspectable: Bool {
        entry.mode & 0o170000 == 0o100000 && entry.mode & 0o022 == 0 &&
            (1...65_536).contains(entry.size) && !name.contains("/") && name.lowercased().hasSuffix(".plist")
    }
}
struct Change {
    let label: String
    let details: String
    var count: Int = 1
    // A name match is display context only. Never use it to suppress an alert.
    enum Hint {
        case googleUpdater
    }
    var hint: Hint?
    var familiarProxy = false
    var startup: StartupCandidate?
}
struct Tracker {
    private static let googleWakeFile = "com.google.GoogleUpdater.wake.plist"
    private var valid = [Listing?](repeating: nil, count: areas.count)
    private var proxy: ProxyInfo?
    // Keep only recent active configuration fingerprints for this session.
    // Familiarity is context only, never a reason to suppress a change.
    private var recentProxies = [Data]()
    private var last: Snapshot?
    mutating func take(_ state: Snapshot) -> [Change] {
        var result: [Change] = []
        for i in areas.indices {
            let category = areas[i].label
            let now = state.tables[i]
            if let before = last, (before.tables[i] == nil) != (now == nil) {
                result.append(Change(label: category, details: now == nil ? "Unavailable" : "Available again"))
            }
            guard let now else { continue }
            if let prior = valid[i], prior != now {
                let keys = Set(now.keys).union(prior.keys).filter { prior[$0] != now[$0] }.sorted()
                // Keep the existing 12 ordinary rows even during a large update.
                // Match the original name before display sanitization. Never follow links.
                var ordinary = 0
                var explained: Change?
                for key in keys {
                    let candidate = now[key].map {
                        StartupCandidate(area:i, name:key, entry:$0, added:prior[key] == nil)
                    }
                    if i == 0, key.utf8.elementsEqual(Self.googleWakeFile.utf8),
                       let old = prior[key], let new = now[key],
                       old.mode & 0o170000 == 0o100000, new.mode & 0o170000 == 0o100000 {
                        explained = Change(label: category, details: "Modified  " + displayName(key), hint: .googleUpdater, startup:candidate)
                        continue
                    }
                    ordinary += 1
                    guard ordinary <= 12 else { continue }
                    let action = prior[key] == nil ? "Added" : now[key] == nil ? "Removed" : "Modified"
                    result.append(Change(label: category, details: action + "  " + displayName(key), startup:candidate))
                }
                if ordinary > 12 {
                    result.append(Change(label: category, details: "Plus \(ordinary - 12) more changes", count: ordinary - 12))
                }
                if let explained { result.append(explained) }
            }
            valid[i] = now
        }
        if let before = last, (before.proxy == nil) != (state.proxy == nil) {
            result.append(Change(label: "Global proxy", details: state.proxy == nil ? "Unavailable" : "Available again"))
        }
        if let now = state.proxy {
            if let previous = proxy, previous != now {
                result.append(Change(label: "Global proxy", details: !now.active ? "Disabled" : previous.active ? "Settings changed" : "Enabled",
                                     familiarProxy: now.active && recentProxies.contains(now.digest)))
            }
            if now.active && proxy != now {
                recentProxies.removeAll { $0 == now.digest }
                recentProxies.append(now.digest)
                if recentProxies.count > 8 { recentProxies.removeFirst() }
            }
            proxy = now
        }
        last = state
        return result
    }
}

