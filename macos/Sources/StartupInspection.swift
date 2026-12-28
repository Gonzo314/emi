import Foundation
import Darwin

// Used only on the serial inspection queue. This limits the sum of input
// sizes, not the number of bytes the system signature service will read.
final class SignatureBudget {
    private var charges: [(time: TimeInterval, size: Int64)] = []
    func reserve(_ size: Int64, at now: TimeInterval) -> Bool {
        charges.removeAll { now - $0.time >= 60 }
        guard size > 0, charges.reduce(size,{ $0 + $1.size }) <= 64 * 1024 * 1024 else { return false }
        charges.append((now,size))
        return true
    }
}

// An evidence check, not an execution policy. No target is ever launched.
// Files are small, local, regular and checked before and after each read.
struct StartupInspection {
    struct Root {
        let path: String
        let label: String
        var personal = false
    }
    static let roots: [Root] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [Root(path:"/Applications",label:"Applications"),
                Root(path:"/Library/Application Support",label:"System Library"),
                Root(path:"/Library/PrivilegedHelperTools",label:"System helpers"),
                Root(path:"/Library/Frameworks",label:"System frameworks"),
                Root(path:"/System/Library",label:"System Library"),
                Root(path:"/usr/local",label:"Local software"),
                Root(path:"/usr/libexec",label:"System helpers"),
                Root(path:"/opt",label:"Local software"),
                Root(path:home + "/Applications",label:"Your Applications",personal:true),
                Root(path:home + "/Library/Application Support",label:"Your Library",personal:true)]
    }()
    var folders = areas
    var locations = Self.roots
    var receipts = "/private/var/db/receipts"
    var signer: (String) -> StartupSigner.Identity? = StartupSigner.verify
    private let budget = SignatureBudget()

    private struct File {
        let path: String
        let meta: stat
        var entry: Entry { Entry(identity:meta.st_ino,size:meta.st_size,mode:meta.st_mode,
                               changeSec:meta.st_ctimespec.tv_sec, changeNS:meta.st_ctimespec.tv_nsec) }
        func matches(_ s: stat) -> Bool {
            s.st_dev == meta.st_dev && s.st_uid == meta.st_uid && s.st_nlink == 1 &&
            File(path:path,meta:s).entry == entry
        }
        func read(_ limit: Int) -> Data? {
            let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
            guard fd >= 0 else { return nil }
            defer { close(fd) }
            var st = stat()
            guard fstat(fd,&st) == 0, matches(st) else { return nil }
            let n = min(Int(st.st_size),limit)
            var bytes = Data(count:n)
            let got = bytes.withUnsafeMutableBytes { Darwin.read(fd,$0.baseAddress,n) }
            guard got == n, fstat(fd,&st) == 0, matches(st) else { return nil }
            return bytes
        }
    }

    private static func local(_ fd: Int32) -> Bool {
        var fs = statfs()
        return fstatfs(fd,&fs) == 0 && fs.f_flags & UInt32(MNT_LOCAL) != 0
    }

    // Traverse beneath a fixed local root. A single same-directory version
    // alias such as Current -> 3.2.1 is resolved explicitly, never by open().
    private func file(_ root: String, _ relative: String, user: Bool, target: Bool = false,
                      limit: Int64) -> File? {
        let parts = relative.components(separatedBy:"/")
        guard (1...24).contains(parts.count), parts.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 && !$0.utf8.contains(0)
        }) else { return nil }
        var dir = open(root,O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        func owner(_ st: stat) -> Bool {
            st.st_uid == 0 || (user && st.st_uid == getuid())
        }
        func suitable(_ fd: Int32) -> Bool {
            var st = stat()
            return fstat(fd,&st) == 0 && owner(st) && st.st_mode & 0o002 == 0 &&
                (st.st_mode & 0o020 == 0 || (st.st_uid == 0 && st.st_gid == 80)) &&
                st.st_flags & UInt32(SF_DATALESS) == 0 && Self.local(fd)
        }
        guard suitable(dir) else { return nil }
        var path = root
        var alias = false
        for (i,component) in parts.enumerated() {
            var name = component
            var st = stat()
            guard fstatat(dir,name,&st,AT_SYMLINK_NOFOLLOW) == 0, owner(st) else { return nil }
            if i == parts.count-1 {
                guard st.st_mode & 0o170000 == 0o100000, st.st_mode & 0o6022 == 0,
                      st.st_flags & UInt32(SF_DATALESS) == 0, st.st_nlink == 1,
                      st.st_size > 0, st.st_size <= limit,
                      !target || st.st_mode & 0o111 != 0 else { return nil }
                return File(path:path + "/" + name,meta:st)
            }
            if st.st_mode & 0o170000 == 0o120000 {
                guard target, name == "Current", !alias else { return nil }
                var buffer = [CChar](repeating:0,count:1025)
                let n = readlinkat(dir,name,&buffer,1024)
                guard n > 0 && n < 1024, let link = String(validatingUTF8:buffer) else { return nil }
                let prefix = path + "/"
                let sibling = link.utf8.starts(with:prefix.utf8) ? String(link.dropFirst(prefix.count)) : link
                guard !sibling.isEmpty, !sibling.hasPrefix("."), sibling.utf8.count <= 255,
                      sibling.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                          (97...122).contains($0) || [45,46,95].contains($0) }) else { return nil }
                name = sibling
                alias = true
            }
            let child = openat(dir,name,O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard child >= 0 else { return nil }
            close(dir)
            dir = child
            guard suitable(dir) else { return nil }
            path += "/" + name
        }
        return nil
    }

    // Do not enumerate receipts or read install history. A receipt with exactly
    // this signing identifier is optional. Time proximity is not causation.
    static func nearbyPackage(_ data: Data, id: String, at observed: Date) -> Bool {
        guard data.count <= 65_536, data.starts(with:"bplist00".utf8),
              let info = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              let package = info["PackageIdentifier"] as? String, package == id,
              let installed = info["InstallDate"] as? Date else { return false }
        return abs(observed.timeIntervalSince(installed)) <= 600
    }
    private func timing(_ id: String, file target: File, at observed: Date) -> StartupFacts.Timing {
        if id.contains("."), StartupSigner.productName(id) != nil,
           let receipt = file(receipts,id + ".plist",user:false,limit:65_536),
           let data = receipt.read(65_536), Self.nearbyPackage(data,id:id,at:observed) {
            return .package
        }
        let birth = TimeInterval(target.meta.st_birthtimespec.tv_sec)
        return birth > 0 && abs(observed.timeIntervalSince1970 - birth) <= 600 ? .file : .unknown
    }

    func inspect(_ job: StartupJob) -> StartupResult {
        let c = job.candidate
        guard folders.indices.contains(c.area), c.inspectable else { return .unsupported }
        func source() -> File? { file(folders[c.area].path,c.name,user:c.area == 0,limit:65_536) }
        guard let input = source(), input.entry == c.entry,
              let data = input.read(65_536) else { return .changed }
        guard let executable = StartupPlist.executable(in:data) else { return .unsupported }
        guard let root = locations.first(where: { executable.utf8.starts(with:($0.path + "/").utf8) }),
              !root.personal || c.area == 0 else { return .path }
        let rest = String(executable.dropFirst(root.path.count+1))
        func target() -> File? {
            file(root.path,rest,user:c.area == 0,target:true,limit:64*1024*1024)
        }
        guard let code = target(), let header = code.read(4), header.count == 4 else { return .path }
        let magic = header.withUnsafeBytes { $0.loadUnaligned(as:UInt32.self) }
        guard [MH_MAGIC_64, MH_CIGAM_64, FAT_MAGIC, FAT_CIGAM, FAT_MAGIC_64, FAT_CIGAM_64].contains(magic)
        else { return .unverified }
        guard budget.reserve(code.meta.st_size,at:ProcessInfo.processInfo.systemUptime) else { return .busy }
        guard let identity = signer(code.path) else { return .unverified }
        let when = timing(identity.identifier,file:code,at:job.observed)
        guard let current = target(), code.path == current.path, code.matches(current.meta),
              let latest = source(), input.matches(latest.meta) else { return .changed }
        return .signed(StartupFacts(team:identity.team, identifier:identity.identifier, product:identity.product,
                                    publisher:identity.publisher, location:root.label, timing:when))
    }
}
