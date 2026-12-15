import Foundation

/// A one-shot, conservative review. No requests, resolver, clipboard or history.
/// The only part of the input that may appear in a result is the ASCII host and explicit port.
struct LinkReview: Equatable {
    enum Level { case unclear, review, stop, ordinary }
    let level: Level
    let host: String
    let message: String
    var port: Int? = nil

    static func check(_ input: String) -> Self {
        func unknown(_ message:String = "This address is ambiguous. Use a known bookmark instead.") -> Self {
            Self(level:.unclear,host:"",message:message)
        }
        guard input.utf8.count <= 4096 else { return unknown("The link is too long to check reliably.") }
        let s = input.trimmingCharacters(in: CharacterSet(charactersIn:" "))
        guard !s.isEmpty else { return unknown("Enter a full web address, including its scheme.") }
        guard !s.unicodeScalars.contains(where: {
            $0.properties.generalCategory == .format ||
            $0.properties.generalCategory == .control ||
            $0.properties.isWhitespace || $0.value == 92
        }) else { return unknown("Hidden or ambiguous characters. Avoid opening this link.") }

        guard let divider = s.range(of:"://") else { return unknown("Enter a full HTTP or HTTPS web address.") }
        let scheme = s[..<divider.lowerBound].lowercased()
        let tls = scheme == "https"
        guard tls || scheme == "http" else {
            return unknown("Only full HTTP and HTTPS links are supported. Nothing was opened.")
        }
        let rest = s[divider.upperBound...]
        let authority = rest.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        let parts = authority.split(separator:"@",omittingEmptySubsequences:false)
        guard (1...2).contains(parts.count), let address = parts.last, !address.isEmpty,
              !address.contains("%"), !address.contains("["), !address.contains("]") else {
            return unknown()
        }
        let pair = address.split(separator:":", omittingEmptySubsequences:false)
        guard (1...2).contains(pair.count), !pair[0].isEmpty,
              let url = URL(string:s), let value = url.host, !value.isEmpty,
              url.scheme?.lowercased() == (tls ? "https" : "http") else { return unknown() }
        var nonstandard = false
        if pair.count == 2 {
            guard pair[1].utf8.allSatisfy({ (48...57).contains($0) }),
                  let n = Int(pair[1]), (1...65535).contains(n), n == url.port else { return unknown() }
            nonstandard = n != (tls ? 443 : 80)
        }
        let host = value.lowercased()
        let international = !pair[0].utf8.allSatisfy { $0 < 128 }
        guard (international || host == pair[0].lowercased()), host.utf8.count <= 253,
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }) else {
            return unknown()
        }
        let labels = host.split(separator:".",omittingEmptySubsequences:false)
        guard labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && $0.first != "-" && $0.last != "-" }),
              let last=labels.last else { return unknown() }
        let numeric = last.allSatisfy(\.isNumber) ||
            (last.hasPrefix("0x") && last.dropFirst(2).allSatisfy(\.isHexDigit))
        if numeric {
            guard labels.count == 4 && labels.allSatisfy({ label in
                guard let octet = UInt8(label) else { return false }
                return String(octet) == label
            }) else { return unknown() }
        }
        if parts.count == 2 {
            return Self(level:.stop, host:host, message:"Text before @ can disguise the destination. Use a known bookmark instead.", port: url.port)
        }
        var reasons = [String]()
        if !tls { reasons.append("Plain HTTP") }
        if numeric { reasons.append("numeric address") }
        if international || labels.contains(where: { $0.hasPrefix("xn--") }) {
            reasons.append("internationalized name")
        }
        if labels.count == 1 { reasons.append("single-label name") }
        if nonstandard, let port = url.port { reasons.insert("port \(port)",at:0) }
        if labels.count >= 5 { reasons.append("many subdomains") }
        if !reasons.isEmpty {
            return Self(level:.review,host:host,message:reasons.prefix(2).joined(separator:", ") + ". Verify the host independently before opening.",port:url.port)
        }
        return Self(level:.ordinary,host:host,message:"Compare this host with the one you expect. A normal-looking link can still be a scam.",port:url.port)
    }
}
