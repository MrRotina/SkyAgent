import AppKit
import Security

enum Identity {
    static func matches(_ url: URL, pid: pid_t? = nil) -> Bool {
        let flags = SecCSFlags(rawValue: 0)
        var requirement: SecRequirement?
        let rule = "identifier \"com.skyagent.pressfixture\" and cdhash H\"\(fixtureHash)\""
        guard SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
              let check = requirement else { return false }
        if let pid = pid {
            var guest: SecCode?
            let attributes = [kSecGuestAttributePid as String: pid]
            guard SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, flags, &guest) == errSecSuccess,
                  let code = guest else { return false }
            return SecCodeCheckValidity(code, flags, check) == errSecSuccess
        }
        var result: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &result) == errSecSuccess,
              let code = result else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), check) == errSecSuccess
    }
}
