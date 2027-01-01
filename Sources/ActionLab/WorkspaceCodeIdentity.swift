import Foundation
import Security
import CryptoKit
import XPC

/// Code identity pins must be configured independently of the peer message.
/// This model is not a permission, action grant, or endpoint launcher.
enum WorkspaceCodeRole: UInt8 { case host = 1, endpoint = 2 }

struct WorkspaceCodeIdentityPin {
    let role: WorkspaceCodeRole
    let identifier: String
    let team: String?
    let codeHash: Data
    let designatedRequirement: Data
    fileprivate let requirement: SecRequirement
    fileprivate let fixtureOnly: Bool

    private static func plain(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 160 && name.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46
        }
    }

    private static func validTeam(_ team: String) -> Bool {
        team.utf8.count == 10 && team.utf8.allSatisfy { (65...90).contains($0) || (48...57).contains($0) }
    }

    static func signed(role: WorkspaceCodeRole, identifier: String, team: String, codeHash: Data,
                       designated: String) -> WorkspaceCodeIdentityPin? {
        guard validTeam(team), identifier.split(separator: ".", omittingEmptySubsequences: false).count >= 2,
              !identifier.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty })
        else { return nil }
        return WorkspaceCodeIdentityPin(role: role, identifier: identifier, team: team, codeHash: codeHash,
                                        designated: designated, fixtureOnly: false)
    }

    // The fixture-only path is absent in application builds. Ad-hoc signatures
    // can test the read-only API but cannot be admitted as trusted role pins.
    #if WORKSPACE_CODE_FIXTURE
    static func fixture(role: WorkspaceCodeRole, identifier: String, codeHash: Data,
                        designated: String) -> WorkspaceCodeIdentityPin? {
        WorkspaceCodeIdentityPin(role: role, identifier: identifier, team: nil, codeHash: codeHash,
                                 designated: designated, fixtureOnly: true)
    }
    #endif

    private init?(role: WorkspaceCodeRole, identifier: String, team: String?, codeHash: Data,
                  designated: String, fixtureOnly: Bool) {
        guard Self.plain(identifier), codeHash.count == 20, codeHash.contains(where: { $0 != 0 }),
              !designated.isEmpty, designated.utf8.count <= 4096,
              !designated.utf8.contains(0), (fixtureOnly ? team == nil : team.map(Self.validTeam) == true)
        else { return nil }
        let flags = SecCSFlags(rawValue: 0)
        var designation: SecRequirement?, designationData: CFData?, requirement: SecRequirement?
        guard SecRequirementCreateWithString(designated as CFString, flags, &designation) == errSecSuccess,
              let designation = designation,
              SecRequirementCopyData(designation, flags, &designationData) == errSecSuccess,
              let binary = designationData as Data? else { return nil }
        let hex = codeHash.map { String(format: "%02x", $0) }.joined()
        // Independently configured requirement AND identifier/hash; a trusted
        // production role additionally needs the Apple signing chain and team.
        var rule = "(\(designated)) and identifier \"\(identifier)\" and cdhash H\"\(hex)\""
        if let team = team {
            rule += " and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        }
        guard SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
              let requirement = requirement else { return nil }
        self.role = role
        self.identifier = identifier
        self.team = team
        self.codeHash = codeHash
        self.designatedRequirement = binary
        self.requirement = requirement
        self.fixtureOnly = fixtureOnly
    }

    /// Digest of the pinned code identity tuple, not a file hash or a live
    /// assertion. It can bind a later signature transcript to this policy.
    var identityFingerprint: Data {
        var raw = Data("SkyAgent.WorkspaceCodeIdentity.v1".utf8)
        raw.append(role.rawValue)
        for value in [Data(identifier.utf8), Data((team ?? "").utf8), codeHash, designatedRequirement] {
            var count = UInt32(value.count).bigEndian
            withUnsafeBytes(of: &count) { raw.append(contentsOf: $0) }
            raw.append(value)
        }
        return Data(SHA256.hash(data: raw))
    }
}

/// Host/controller must be distinct configured identities, rather than
/// changing only a role tag around one executable. Fixture pins are excluded.
struct WorkspaceCodeIdentityPair {
    let host, endpoint: WorkspaceCodeIdentityPin

    init?(host: WorkspaceCodeIdentityPin, endpoint: WorkspaceCodeIdentityPin) {
        guard host.role == .host, endpoint.role == .endpoint,
              !host.fixtureOnly, !endpoint.fixtureOnly,
              host.team != nil, endpoint.team != nil,
              host.identifier != endpoint.identifier, host.codeHash != endpoint.codeHash
        else { return nil }
        self.host = host
        self.endpoint = endpoint
    }
}

/// A read-only observation from the Security framework. Static success does
/// not identify the sender of a live message. Fixture results remain test-only.
struct WorkspaceCodeIdentityMeasurement {
    enum Scope { case staticFile, xpcSender, fixtureStatic, fixtureSender }
    let scope: Scope
    let role: WorkspaceCodeRole
    let fingerprint: Data
    /// Local monotonic completion tick; never a peer-provided timestamp.
    let measuredAt: TimeInterval
    fileprivate init(scope: Scope, pin: WorkspaceCodeIdentityPin) {
        self.scope = scope
        self.role = pin.role
        self.fingerprint = pin.identityFingerprint
        self.measuredAt = ProcessInfo.processInfo.systemUptime
    }
}

enum WorkspaceCodeIdentityVerifier {
    private static let flags = SecCSFlags(rawValue: 0)
    private static let strict = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate))
    private static let signing = SecCSFlags(rawValue: UInt32(kSecCSSigningInformation | kSecCSRequirementInformation))

    private static func matches(_ code: SecStaticCode, pin: WorkspaceCodeIdentityPin) -> Bool {
        // Validate before extracting metadata. No weakened validation flags.
        guard SecStaticCodeCheckValidity(code, strict, pin.requirement) == errSecSuccess else { return false }
        var info: CFDictionary?
        var designated: SecRequirement?, data: CFData?
        guard SecCodeCopySigningInformation(code, signing, &info) == errSecSuccess,
              let details = info as? [String: Any],
              details[kSecCodeInfoIdentifier as String] as? String == pin.identifier,
              details[kSecCodeInfoUnique as String] as? Data == pin.codeHash,
              let signedFlags = details[kSecCodeInfoFlags as String] as? NSNumber,
              details[kSecCodeInfoTeamIdentifier as String] as? String == pin.team,
              SecCodeCopyDesignatedRequirement(code, flags, &designated) == errSecSuccess,
              let designated = designated,
              SecRequirementCopyData(designated, flags, &data) == errSecSuccess,
              data as Data? == pin.designatedRequirement
        else { return false }
        let adhoc = signedFlags.uint32Value & SecCodeSignatureFlags.adhoc.rawValue != 0
        return adhoc == pin.fixtureOnly
    }

    /// Exact configured file/bundle only; no search, traversal or symlink
    /// fallback. This verifies the disk signature, not a running process.
    static func verifyStatic(_ url: URL, pin: WorkspaceCodeIdentityPin) -> WorkspaceCodeIdentityMeasurement? {
        guard url.isFileURL, url.standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL else { return nil }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess,
              let code = code, matches(code, pin: pin)
        else { return nil }
        return WorkspaceCodeIdentityMeasurement(scope: pin.fixtureOnly ? .fixtureStatic : .staticFile,
                                                pin: pin)
    }

    #if WORKSPACE_CODE_FIXTURE
    /// Cross-process fixture only. A connected private Darwin Unix socket's
    /// kernel peer audit token is retrieved from the fd, not from the wire.
    /// This is not an XPC-message attestation or production fallback. The
    /// test must create dedicated connections and never transfer their fds.
    static func verifyFixtureSocketPeer(_ fd: Int32, pin: WorkspaceCodeIdentityPin) -> WorkspaceCodeIdentityMeasurement? {
        guard pin.fixtureOnly else { return nil }
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0,
              length == MemoryLayout<audit_token_t>.size else { return nil }
        let audit = withUnsafeBytes(of: &token) { Data($0) }
        var guest: SecCode?, disk: SecStaticCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit as String: audit] as CFDictionary,
                  flags, &guest) == errSecSuccess, let guest = guest,
              SecCodeCheckValidity(guest, flags, pin.requirement) == errSecSuccess,
              SecCodeCopyStaticCode(guest, flags, &disk) == errSecSuccess, let disk = disk,
              matches(disk, pin: pin),
              SecCodeCheckValidity(guest, flags, pin.requirement) == errSecSuccess
        else { return nil }
        return WorkspaceCodeIdentityMeasurement(scope: .fixtureSender, pin: pin)
    }
    #endif

    /// The original dictionary received via XPC is required. Security derives
    /// the sender from the message-associated kernel audit token. Contents,
    /// advertised PID, paths and peer-provided token bytes are never used.
    /// There is no PID fallback, signing, input event or permission operation.
    static func verifyReceivedMessage(_ message: xpc_object_t, pin: WorkspaceCodeIdentityPin) -> WorkspaceCodeIdentityMeasurement? {
        var guest: SecCode?, disk: SecStaticCode?
        guard SecCodeCreateWithXPCMessage(message, flags, &guest) == errSecSuccess, let guest = guest,
              SecCodeCheckValidity(guest, flags, pin.requirement) == errSecSuccess,
              SecCodeCopyStaticCode(guest, flags, &disk) == errSecSuccess, let disk = disk,
              matches(disk, pin: pin),
              SecCodeCheckValidity(guest, flags, pin.requirement) == errSecSuccess
        else { return nil }
        return WorkspaceCodeIdentityMeasurement(scope: pin.fixtureOnly ? .fixtureSender : .xpcSender,
                                                pin: pin)
    }
}
