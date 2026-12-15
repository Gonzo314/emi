import Foundation
import CoreAudio
import Darwin

// Only read Core Audio process properties. Never open a device, stream or tap.
enum PrivacyReview {
    static func report() -> String {
        if #available(macOS 14.2, *) {
            return describe(clients())
        }
        return describe(nil)
    }

    static func describe(_ identifiers: [String?]?) -> String {
        var overview = "Audio input activity unavailable."
        if let identifiers {
            let unique = Set(identifiers.compactMap { $0 }.map { displayName($0) }).sorted()
            let omitted = unique.count - min(12, unique.count)
            overview = unique.isEmpty ? "No active input identified in this sample." : unique.prefix(12).joined(separator:"\n")
            if omitted > 0 { overview += "\nAnd \(omitted) more." }
            if identifiers.contains(where: { $0 == nil }) { overview += "\nSome processes could not be checked." }
        }
        return [
            "Audio input right now\n" + overview,
            "Visible processes in your account only. An audio input may be virtual. It does not prove recording or show which permissions are granted. EMI does not listen.",
            "Who has access?\nOpen Privacy & Security in System Settings. Choose a category and look for the apps switched on. A listed app may have asked for access and been denied.",
            "Camera and Microphone\nDo you recognise the apps allowed to use them?",
            "Screen & System Audio Recording\nReview screen sharing and recording apps.",
            "Location Services, Contacts and Photos\nCheck whether each app needs that information.",
            "Full Disk Access, Accessibility and Input Monitoring\nCheck which apps can read files, control your Mac or observe input. Ask before changing work or accessibility tools.",
            "EMI cannot see the complete permission lists. It does not read the protected database or change your choices."
        ].joined(separator:"\n\n")
    }

    @available(macOS 14.2, *)
    private static func clients() -> [String?]? {
        guard getuid() != 0, getuid() == geteuid() else { return nil }
        func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector:selector, mScope:kAudioObjectPropertyScopeGlobal, mElement:kAudioObjectPropertyElementMain)
        }
        func integer(_ id: AudioObjectID, _ key: AudioObjectPropertySelector) -> UInt32? {
            var address = property(key)
            var word: UInt32 = 0, bytes: UInt32 = 4
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &bytes, &word) == noErr, bytes == 4 else { return nil }
            return word
        }
        let root = AudioObjectID(kAudioObjectSystemObject)
        var address = property(kAudioHardwarePropertyProcessObjectList)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(root, &address, 0, nil, &bytes) == noErr,
              bytes > 0, bytes <= 4096, bytes % 4 == 0 else { return nil }
        var ids = [AudioObjectID](repeating:0, count:Int(bytes)/4)
        let result = ids.withUnsafeMutableBytes { raw in
            AudioObjectGetPropertyData(root, &address, 0, nil, &bytes, raw.baseAddress!)
        }
        guard result == noErr, bytes > 0, bytes % 4 == 0, Int(bytes)/4 <= ids.count else { return nil }
        var active = [String?]()
        for id in ids.prefix(Int(bytes)/4) {
            guard let pid = integer(id,kAudioProcessPropertyPID), pid > 0, pid <= Int32.max else { active.append(nil); continue }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout.size(ofValue:info))
            guard proc_pidinfo(Int32(pid),PROC_PIDTBSDINFO,0,&info,size) == size else { active.append(nil); continue }
            guard info.pbi_pid == pid, info.pbi_uid == geteuid(), info.pbi_ruid == getuid() else { continue }
            guard let running = integer(id,kAudioProcessPropertyIsRunningInput) else { active.append(nil); continue }
            guard running == 1 else { continue }
            var key = property(kAudioProcessPropertyBundleID)
            var value: Unmanaged<CFString>?
            var length = UInt32(MemoryLayout.size(ofValue:value))
            let status = AudioObjectGetPropertyData(id, &key, 0, nil, &length, &value)
            guard status == noErr, length == MemoryLayout.size(ofValue:value),
                  let name = value?.takeRetainedValue() as String?, !name.isEmpty else {
                active.append("Process-" + String(pid)); continue
            }
            active.append(String(name.unicodeScalars.prefix(256)))
        }
        return active
    }
}
