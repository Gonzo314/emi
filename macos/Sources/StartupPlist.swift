import Foundation

// Extract one unambiguous direct launch, not an interpretation of launchd.
// Unsupported shapes keep their original alert. No arguments escape this call.
enum StartupPlist {
    static func executable(in data: Data) -> String? {
        guard !data.isEmpty, data.count <= 65_536 else { return nil }
        let bytes: Data, keys: Int, expected: PropertyListSerialization.PropertyListFormat
        if data.starts(with: "bplist00".utf8) {
            guard let count = binaryKeys(Array(data)) else { return nil }
            (bytes, keys, expected) = (data, count, .binary)
        } else {
            guard let xml = xmlBody(data) else { return nil }
            (bytes, keys, expected) = (xml.data, xml.keys, .xml)
        }
        var format = expected
        guard let job = try? PropertyListSerialization.propertyList(from: bytes, format: &format) as? [String: Any],
              format == expected, keyCount(job) == keys,
              job.keys.allSatisfy({ !indirect.contains($0.lowercased()) && !$0.lowercased().hasPrefix("dyld_") }) else { return nil }
        let args = job["ProgramArguments"] as? [String]
        if job["ProgramArguments"] != nil {
            guard let args, (1...24).contains(args.count), args.dropFirst().allSatisfy(option) else { return nil }
        }
        let program = job["Program"] as? String
        guard job["Program"] == nil || program != nil,
              let path = program ?? args?.first, path.hasPrefix("/"), path.utf8.count <= 1023,
              args?.first?.utf8.elementsEqual(path.utf8) != false,
              path.unicodeScalars.allSatisfy({ !unsafe.contains($0) && !$0.properties.isDefaultIgnorableCodePoint })
        else { return nil }
        let parts = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 }),
              let name = parts.last?.lowercased(), !indirectTools.contains(name),
              !["python","ruby","perl","php","node"].contains(where: { name.hasPrefix($0) }),
              !scripts.contains(where: { name.hasSuffix($0) }) else { return nil }
        return path
    }

    private static let indirect: Set<String> = [
        "environmentvariables","userenvironmentvariables","rootdirectory","workingdirectory",
        "enableglobbing","bundleprogram","path"
    ]
    private static let indirectTools: Set<String> = [
        "env","open","osascript","sh","bash","zsh","ksh","csh","tcsh","dash","fish","xargs","command",
        "launchctl","xcrun","swift","java","deno","bun","tclsh","lua","awk","expect","automator","shortcuts",
        "curl","wget","ssh","nc","sudo","doas","arch","login","xattr","defaults","codesign"
    ]
    private static let scripts = [".sh",".bash",".zsh",".py",".js",".scpt",".command",".rb",".pl",".jar",".workflow"]
    private static let unsafe = CharacterSet.controlCharacters.union(.newlines)
        .union(CharacterSet(charactersIn: "*?[]{}$~|;&`<>\\:"))
    private static func option(_ arg: String) -> Bool {
        guard arg.utf8.count <= 512, arg.hasPrefix("-"), !arg.hasPrefix("---") else { return false }
        let pair = arg.dropFirst(arg.hasPrefix("--") ? 2 : 1).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard let key = pair.first, key.count >= 2,
              key.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 })
        else { return false }
        let name = key.lowercased()
        if name == "vmodule" {
            // Module logging patterns are data. EnableGlobbing is rejected above.
            guard pair.count == 2 else { return false }
            return pair[1].split(separator: ",", omittingEmptySubsequences: false).allSatisfy { rule in
                let parts = rule.split(separator: "=", omittingEmptySubsequences: false)
                guard parts.count == 2, !parts[0].isEmpty, !parts[0].hasPrefix("/"), !parts[0].contains(".."),
                      !parts[1].isEmpty, parts[1].utf8.allSatisfy({ (48...57).contains($0) }) else { return false }
                return parts[0].utf8.allSatisfy {
                    (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || "*/_.-".utf8.contains($0)
                }
            }
        }
        let indirectFlags = ["exec","eval","plugin","load","script","command","extension","dyld","env","require",
                             "inject","config","path","proxy","shell","import","source","debug","remote","module"]
        guard !indirectFlags.contains(where: { name.contains($0) }) else { return false }
        if pair.count == 1 { return true }
        let value = pair[1]
        return value == "true" || value == "false" || (!value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) })
    }

    // Count encoded dictionary pairs too. Foundation can otherwise collapse a
    // repeated Program key and present a single, apparently unambiguous result.
    private static func keyCount(_ value: Any) -> Int {
        if let d = value as? [String: Any] { return d.values.reduce(d.count) { $0 + keyCount($1) } }
        if let a = value as? [Any] { return a.reduce(0) { $0 + keyCount($1) } }
        return 0
    }

    private static func xmlBody(_ data: Data) -> (data: Data, keys: Int)? {
        guard !data.contains(0), let text = String(data: data, encoding: .utf8) else { return nil }
        var body = text[...]
        func trim() { body = body.drop(while: { $0.isWhitespace || $0 == "\u{feff}" }) }
        trim()
        if body.hasPrefix("<?xml "), let end = body.range(of: "?>") {
            let header = body[..<end.lowerBound].lowercased()
            guard header.utf8.count <= 256, !header.dropFirst().contains("<"),
                  !header.contains("encoding") || header.contains("utf-8") else { return nil }
            body = body[end.upperBound...]
            trim()
        }
        // Strip the optional external plist DTD without resolving it. Reject
        // internal subsets, entity declarations and all other directives.
        if body.hasPrefix("<!DOCTYPE plist PUBLIC "), let end = body.firstIndex(of: ">") {
            let dtd = body[..<end]
            guard dtd.utf8.count <= 256, !dtd.contains("["), !dtd.dropFirst().contains("<") else { return nil }
            body = body[body.index(after: end)...]
            trim()
        }
        guard body.hasPrefix("<plist"), body.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("</plist>"),
              !body.dropFirst().contains("<plist"), !body.contains("<!"), !body.contains("<?") else { return nil }
        var keys = 0, containers = 0, tags = 0
        for tag in body.split(separator: "<", maxSplits: 1025) {
            tags += 1
            if tag.hasPrefix("key") { keys += 1 }
            if tag.hasPrefix("dict") || tag.hasPrefix("array") { containers += 1 }
            guard tags <= 1024, containers <= 24, keys <= 128 else { return nil }
        }
        return (Data(body.utf8), keys)
    }

    // Before Foundation decodes a binary plist, bound its container graph.
    // Scalars may be reused, but shared or cyclic containers are unsupported.
    private static func binaryKeys(_ b: [UInt8]) -> Int? {
        let trailer = b.count - 32
        guard trailer > 8 else { return nil }
        func number(_ at: Int, _ width: Int) -> Int? {
            guard [1,2,4,8].contains(width), at >= 0, at + width <= b.count else { return nil }
            var value = 0
            for i in at..<(at+width) {
                value = value * 256 + Int(b[i])
                if value > 65_536 { return nil }
            }
            return value
        }
        let offsetSize = Int(b[trailer+6]), refSize = Int(b[trailer+7])
        guard let n = number(trailer+8,8), (1...512).contains(n),
              let root = number(trailer+16,8), root < n,
              let table = number(trailer+24,8), table > 8, table + n * offsetSize == trailer else { return nil }
        var containers = Set<Int>(), referenced = Set<Int>([root]), references = [Int](), keys = 0
        for i in 0..<n {
            guard let pos = number(table + i * offsetSize,offsetSize), (8..<table).contains(pos) else { return nil }
            let type = b[pos] >> 4
            if [1,2,3,4,5,6].contains(type) || b[pos] == 8 || b[pos] == 9 { continue }
            guard type == 10 || type == 13, containers.count < 24 else { return nil }
            containers.insert(i)
            var cursor = pos + 1, count = Int(b[pos] & 15)
            if count == 15 {
                guard cursor < table, (16...19).contains(b[cursor]) else { return nil }
                let width = 1 << Int(b[cursor] & 15)
                guard let length = number(cursor + 1,width) else { return nil }
                count = length
                cursor += 1 + width
            }
            if type == 13 { keys += count; count *= 2 }
            guard keys <= 128, references.count + count <= 512, cursor + count * refSize <= table else { return nil }
            for _ in 0..<count {
                guard let index = number(cursor,refSize), index < n else { return nil }
                references.append(index)
                cursor += refSize
            }
        }
        for index in references where containers.contains(index) {
            guard referenced.insert(index).inserted else { return nil }
        }
        return keys
    }
}
