import Foundation
import CryptoKit
import Darwin

// Only synthetic data and a disposable test directory. Never touch the real Keychain.
final class MockKeys: MemoryKeys {
    enum Failure: Error { case unavailable }
    var key: SymmetricKey?
    var calls = 0
    var locked = false
    func load() throws -> SymmetricKey? {
        calls += 1
        guard !locked else { throw Failure.unavailable }
        return key
    }
    func insert(_ value: SymmetricKey) throws {
        calls += 1
        guard !locked, key == nil else { throw Failure.unavailable }
        key = value
    }
    func erase() throws {
        calls += 1
        guard !locked else { throw Failure.unavailable }
        key = nil
    }
}

var checks = 0
func test(_ pass: Bool, _ why: String) {
    precondition(pass, why)
    checks += 1
}

let fm = FileManager.default
let support = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
    .appendingPathComponent("trial-memory-" + UUID().uuidString)
try fm.createDirectory(at: support, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: support) }
let folder = support.appendingPathComponent("EMI Memory")
let file = folder.appendingPathComponent("reference.enc")
let other = support.appendingPathComponent("unrelated")
let keys = MockKeys()
let first = MacMemory(support: support, keys: keys)
let a = Entry(identity: 5, size: 12, mode: 0o100600, changeSec: 1, changeNS: 1)
let b = Entry(identity: 5, size: 12, mode: 0o100600, changeSec: 1, changeNS: 2)
let off = proxyInfo([:])
let on = proxyInfo(["HTTPEnable": 1, "HTTPProxy": "proxy.test.invalid", "HTTPPort": 8080])
let common: Listing = ["synthetic.private.plist": a, "update.plist": a]
let base = Snapshot(tables: [common, [:], [:]], proxy: on)
let partial = Snapshot(tables: [nil, [:], [:]], proxy: on)
let unseen = Snapshot(tables: [nil, nil, nil], proxy: nil)
let diff = Snapshot(tables: [["new\n\u{202e}.plist": a, "update.plist": b], [:], nil], proxy: off)

test(!first.exists && !first.compare(base).changed, "no reference by default")
test(!first.comparison(base).available, "absent reference is not a match")
test(first.save(partial).contains("Not saved"), "no partial saves")
test(first.save(Snapshot(tables: [], proxy: off)).contains("Not saved"), "missing table array")
test(try fm.contentsOfDirectory(atPath: support.path).isEmpty && keys.calls == 0, "no pre-opt-in data or key access")
keys.locked = true
test(first.save(base).contains("Not saved") && !first.exists && keys.key == nil, "inaccessible keychain")
keys.locked = false
test(first.save(base).contains("Reference saved") && first.exists, "new reference")
let initial = try Data(contentsOf: file)
test(try fm.contentsOfDirectory(atPath: folder.path) == ["reference.enc"], "single encrypted file")
for (url, permission) in [(folder, 0o700), (file, 0o600)] {
    let attributes = try fm.attributesOfItem(atPath: url.path)
    test((attributes[.posixPermissions] as? NSNumber)?.intValue == permission, "restricted permissions")
}
let box = try AES.GCM.SealedBox(combined: initial)
let plaintext = try AES.GCM.open(box, using: keys.key!, authenticating: Data("EMI startup and proxy reference v1".utf8))
for secret in ["synthetic.private.plist", "proxy.test.invalid", "update.plist"] {
    test(initial.range(of: Data(secret.utf8)) == nil && plaintext.range(of: Data(secret.utf8)) == nil,
         "no raw names, even inside sealed content")
}
let next = MacMemory(support: support, keys: keys)
let same = next.compare(base)
test(!same.changed && same.summary.contains("Compared with") && same.summary.contains("No differences"), "restart")
let result = next.compare(diff)
test(result.changed && result.summary.contains("1 added (new??.plist)") &&
    result.summary.contains("1 changed (update.plist)") && result.summary.contains("1 removed"),
    "added, sanitized, metadata changed, removed count")
test(!result.summary.contains("synthetic.private") && !result.summary.contains("proxy.test.invalid") &&
    result.summary.contains("Global proxy settings changed") && result.summary.contains("Not compared · System daemons"),
    "no private old names or endpoints, no false certainty on partial coverage")
test(!next.compare(partial).changed && next.compare(partial).summary.contains("Not compared · User launch agents"), "no false removal")
test(!next.compare(unseen).changed && next.compare(unseen).summary.contains("No sources available"), "all unavailable")
test(next.comparison(unseen).available && next.comparison(diff).available, "reference available even when a current source is missing")
test(first.save(partial).contains("Not saved"), "partial replacement rejected")
test(try Data(contentsOf: file) == initial, "read-only checks and failed saves leave the reference intact")
let moved = Snapshot(tables: [[:], common, [:]], proxy: on)
test(next.compare(moved).changed && next.compare(moved).summary.contains("2 removed"), "folders distinguished")
test(next.save(base).contains("Reference saved"), "replace")
let second = try Data(contentsOf: file)
test(second != initial && !first.compare(base).changed, "fresh nonce and same logical reference")
let actual = keys.key!
keys.key = nil
test(!next.comparison(base).available, "missing key marks comparison unavailable")
test(first.save(moved).contains("Nothing was replaced"), "no regeneration for missing key")
keys.key = SymmetricKey(size: .bits256)
test(!first.compare(base).changed && first.save(moved).contains("Not saved"), "wrong key")
keys.key = actual
keys.locked = true
test(!next.comparison(base).available, "inaccessible key marks comparison unavailable")
test(first.save(moved).contains("Not saved") && first.forget().contains("couldn’t"), "key unavailable")
test(try Data(contentsOf: file) == second, "no overwrite on key failures")
keys.locked = false
var damaged = second
damaged[damaged.count - 1] ^= 1
try damaged.write(to: file)
test(!next.comparison(base).available, "corruption marks comparison unavailable")
test(next.compare(base).summary.contains("couldn’t open") && next.save(base).contains("Not saved"), "authentication failure")
test(try Data(contentsOf: file) == damaged, "no overwrite of corrupt reference")
test(next.forget().contains("removed") && keys.key == nil && !next.exists, "forget both after corruption")
test(next.forget().contains("removed"), "repeat forget is safe")
let large: Listing = Dictionary(uniqueKeysWithValues: (1...1500).map { ("mock-\($0).plist", a) })
let maximum = Snapshot(tables: [large, large, large], proxy: off)
test(first.save(maximum).contains("Reference saved") && !first.compare(maximum).changed, "all 4500 entries")
let summary = first.compare(Snapshot(tables: [common, large, large], proxy: on)).summary
test(summary.contains("1500 removed") && summary.count < 600, "bounded output")
try fm.removeItem(at: file)
test(first.save(base).contains("Not saved") && keys.key != nil && !first.exists, "orphan key never silently replaced")
test(first.forget().contains("removed") && keys.key == nil, "erase orphan key")
try Data("unrelated".utf8).write(to: other)
try fm.createSymbolicLink(at: file, withDestinationURL: other)
let calls = keys.calls
test(first.exists && first.save(base).contains("Not saved") && first.forget().contains("couldn’t"), "refuse file symlinks")
try fm.removeItem(at: file)
try fm.linkItem(at: other, to: file)
test(first.save(base).contains("Not saved") && first.forget().contains("couldn’t"), "refuse hard links")
try fm.removeItem(at: file)
try fm.removeItem(at: folder)
try fm.createSymbolicLink(at: folder, withDestinationURL: support)
test(first.save(base).contains("Not saved") && first.forget().contains("couldn’t"), "refuse directory symlinks")
test(try Data(contentsOf: other) == Data("unrelated".utf8) && calls == keys.calls, "unsafe paths untouched")
print("memory tests", checks)
