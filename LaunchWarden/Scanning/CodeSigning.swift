import Foundation
import Security

enum CodeSigning {
    static func inspect(path: String, validateResources: Bool = true) -> SigningInfo? {
        let checkFlags: SecCSFlags = validateResources ? [] : SecCSFlags(rawValue: UInt32(kSecCSDoNotValidateResources) | UInt32(kSecCSDoNotValidateExecutable))
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let unsigned = SigningInfo(isSigned: false, isValid: false, isApple: false)

        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(filePath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return unsigned }

        var infoRef: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &infoRef)
        let info = (infoRef as? [String: Any]) ?? [:]
        guard info[kSecCodeInfoIdentifier as String] != nil else { return unsigned }

        let isValid = SecStaticCodeCheckValidity(code, checkFlags, nil) == errSecSuccess

        var isApple = false
        var requirement: SecRequirement?
        if SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess,
           let requirement {
            isApple = SecStaticCodeCheckValidity(code, checkFlags, requirement) == errSecSuccess
        }

        var signer: String?
        if let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certs.first {
            var commonName: CFString?
            if SecCertificateCopyCommonName(leaf, &commonName) == errSecSuccess {
                signer = commonName as String?
            }
        }

        return SigningInfo(isSigned: true, isValid: isValid, isApple: isApple,
                           teamID: info[kSecCodeInfoTeamIdentifier as String] as? String,
                           signer: signer)
    }
}
