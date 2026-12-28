import Foundation
import Security

// Verify just the launch target, never execute it. The caller bounds the file,
// restricts its path and checks for replacement around this off-main operation.
enum StartupSigner {
    struct Identity: Equatable {
        let publisher: String
        let team: String
        let identifier: String
        let product: String
    }

    // Apple's Developer ID Application certificate markers (TN3127). A store
    // signature alone does not establish a third-party developer's name.
    private static let developer = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    private static let platform = "anchor apple and !(certificate leaf[field.1.2.840.113635.100.6.1.9] exists)"
    private static let offline: SecCSFlags = [.noNetworkAccess, SecCSFlags(rawValue:
        kSecCSDoNotValidateResources | kSecCSSingleThreaded | kSecCSStrictValidate)]
    private static let allSlices = offline.union(SecCSFlags(rawValue:kSecCSCheckAllArchitectures))

    private static func satisfies(_ code: SecStaticCode, _ rule: String, _ flags: SecCSFlags) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    // Only the full identifier and team can be keys. Never interpolate unchecked
    // metadata into a requirement. Product is a short display hint from signed code.
    static func productName(_ identifier: String) -> String? {
        guard (1...192).contains(identifier.utf8.count),
              identifier.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95 }),
              !identifier.hasPrefix("."), !identifier.hasSuffix("."), !identifier.contains("..") else { return nil }
        let parts = identifier.split(separator:".")
        guard let last = parts.last else { return nil }
        let generic = ["helper","updater","service","agent","daemon","launcher"]
        let name = parts.count >= 4 && generic.contains(last.lowercased()) ?
            parts.suffix(2).joined(separator:" ") : String(last)
        var title = ""
        for ch in name {
            if ch.isUppercase && title.last?.isLowercase == true { title.append(" ") }
            title.append(ch)
        }
        return title.count > 52 ? String(title.prefix(51)) + "…" : title
    }

    static func developerName(_ commonName: String, team: String) -> String? {
        guard team.utf8.count == 10, team.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) }),
              commonName.utf8.count <= 320 else { return nil }
        let prefix = "Developer ID Application: "
        let suffix = " (\(team))"
        guard commonName.hasPrefix(prefix), commonName.hasSuffix(suffix) else { return nil }
        let name = String(commonName.dropFirst(prefix.count).dropLast(suffix.count)).precomposedStringWithCanonicalMapping
        guard (1...90).contains(name.unicodeScalars.count), !name.hasPrefix(" "), !name.hasSuffix(" "),
              name.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }),
              name.unicodeScalars.allSatisfy({ !$0.properties.isDefaultIgnorableCodePoint
                  && (CharacterSet.alphanumerics.contains($0) || " .,-&'’()+/".unicodeScalars.contains($0)) }) else { return nil }
        return name
    }

    static func verify(executable: String) -> Identity? {
        guard executable.hasPrefix("/"), !executable.utf8.contains(0) else { return nil }
        let url = URL(fileURLWithPath:executable, isDirectory:false)
        var object: SecStaticCode?
        var basic: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &object) == errSecSuccess, let code = object,
              SecCodeCopySigningInformation(code, [], &basic) == errSecSuccess,
              let info = basic as? [String:Any],
              let main = info[kSecCodeInfoMainExecutable as String] as? URL,
              main.path.utf8.elementsEqual(executable.utf8),
              let identifier = info[kSecCodeInfoIdentifier as String] as? String,
              let product = productName(identifier) else { return nil }

        let binding = " and identifier \"\(identifier)\""
        if let value = info[kSecCodeInfoPlatformIdentifier as String] as? NSNumber, value.intValue != 0,
           satisfies(code, platform + binding, allSlices) {
            return Identity(publisher:"Apple", team:"APPLE", identifier:identifier, product:product)
        }

        // Get the signer chain only after offline validation. Bind the same
        // certified team and signing identifier across all Mach-O slices.
        var signing: CFDictionary?
        guard satisfies(code, developer + binding, offline),
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue:kSecCSSigningInformation), &signing) == errSecSuccess,
              let signed = signing as? [String:Any],
              let team = signed[kSecCodeInfoTeamIdentifier as String] as? String,
              let leaf = (signed[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first else { return nil }
        var cn: CFString?
        guard SecCertificateCopyCommonName(leaf, &cn) == errSecSuccess, let cn,
              let publisher = developerName(cn as String, team:team),
              satisfies(code, developer + binding + " and certificate leaf[subject.OU] = \"\(team)\"", allSlices)
        else { return nil }
        return Identity(publisher:publisher, team:team, identifier:identifier, product:product)
    }
}
