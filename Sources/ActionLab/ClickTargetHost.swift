import AppKit
import Security

/// Only an explicitly paired benchmark bundle can supply the signed host.
@MainActor public final class ClickTargetHost {
    public enum Failure: Error { case pair, permission, missingAX, missingPost, invalidPreflight, target, timeout, unavailable, exhausted }

    // Scope is the entire operator host, including replacement windows and
    // concurrent preparations. Never replenish after failure, stop or lost ACK.
    private static var reserved = false
    private static weak var reservedChild: Process?
    public static var nativeAttemptAvailable: Bool {
        ClickTargetPolicy.nativeEnabled && !reserved
    }

    static func consumeNativeAttempt(for child: Process) -> Bool {
        guard ClickTargetPolicy.nativeEnabled, reserved, reservedChild === child,
              child.isRunning else { return false }
        reservedChild = nil
        return true
    }
    private let fixture: URL
    private let controller: URL
    private let fixtureHash: String
    private let controllerHash: String
    private var child: Process?
    private var used = false
    private var cancelled = false
    private var input: Pipe?
    private var output: Pipe?

    public init?() {
        let root = Bundle.main.bundleURL
        guard Bundle.main.bundleIdentifier == "com.skyagent.local",
              root.lastPathComponent == "SkyAgent.app", root.deletingLastPathComponent().lastPathComponent == "Benchmark",
              root.resolvingSymlinksInPath() == root,
              let file = Bundle.main.url(forResource: "ControllerPair", withExtension: "txt"),
              file.resolvingSymlinksInPath() == file,
              let pins = try? String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n"),
              pins.count == 3, pins[2].isEmpty,
              pins.prefix(2).allSatisfy({ $0.utf8.count == 40 && $0.allSatisfy({ $0.isHexDigit }) })
        else { return nil }
        fixture = root.appendingPathComponent("Contents/MacOS/ClickTarget")
        controller = root.deletingLastPathComponent().appendingPathComponent("SkyAgentPressController.app")
        fixtureHash = pins[0]
        controllerHash = pins[1]
    }

    private func verify(_ url: URL, identifier: String, digest: String? = nil) -> Bool {
        guard url.resolvingSymlinksInPath() == url else { return false }
        let rule = "identifier \"\(identifier)\"" + (digest.map { " and cdhash H\"\($0)\"" } ?? "")
        var requirement: SecRequirement?
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: 0)
        guard SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
              let requirement = requirement,
              SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code = code
        else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private func checkPair() throws {
        try Task.checkCancellation()
        guard !cancelled, verify(Bundle.main.bundleURL, identifier: "com.skyagent.local"),
              verify(fixture, identifier: "ClickTarget", digest: fixtureHash),
              verify(controller, identifier: "com.skyagent.presscontroller", digest: controllerHash)
        else { throw Failure.pair }
    }

    // Independent LaunchServices process. No permission request or host-trust fallback.
    private func preflight() async throws -> ClickTargetReview.PermissionReceipt {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let status = folder.appendingPathComponent("status")
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }
        guard files.createFile(atPath: status.path, contents: Data(), attributes: [.posixPermissions: 0o600])
        else { throw Failure.unavailable }
        guard let challenge = ClickTargetPreflight(ticket: UUID(), digest: controllerHash) else { throw Failure.pair }
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        check.arguments = ["-n", "-W", "--stdout", status.path, controller.path, "--args", "--preflight", challenge.ticket.uuidString]
        let start = ProcessInfo.processInfo.systemUptime
        try check.run()
        defer { if check.isRunning { check.terminate() } }
        while check.isRunning {
            guard !cancelled, ProcessInfo.processInfo.systemUptime - start < 6 else { throw Failure.timeout }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        try checkPair()
        guard check.terminationReason == .exit else { throw Failure.invalidPreflight }
        let handle = try FileHandle(forReadingFrom: status)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: 129) ?? Data()
        switch challenge.evaluate(bytes, status: check.terminationStatus,
                                  elapsed: ProcessInfo.processInfo.systemUptime - start) {
        case .allowed: return .init(hash: challenge.digest, checked: start)
        case .missingAX: throw Failure.missingAX
        case .missingPost: throw Failure.missingPost
        case .missingBoth: throw Failure.permission
        case .invalid: throw Failure.invalidPreflight
        }
    }

    public func prepare(native: Bool = false) async throws -> ClickTargetReview.Attachment {
        guard !used, !cancelled, !native || ClickTargetPolicy.nativeEnabled else { throw Failure.unavailable }
        if native && !Self.nativeAttemptAvailable { throw Failure.exhausted }
        used = true
        do {
            try checkPair()
            let receipt = try await preflight()
            let process = Process(), request = Pipe(), response = Pipe()
            // Recheck after suspension. Bind to the actual Process, never a reusable PID.
            try Task.checkCancellation()
            guard !cancelled else { throw Failure.unavailable }
            if native {
                guard Self.nativeAttemptAvailable else { throw Failure.exhausted }
                Self.reserved = true
                Self.reservedChild = process
            }
            child = process
            input = request
            output = response
            process.executableURL = fixture
            process.arguments = [native ? "--pid-once" : "--pid-simulate"]
            process.standardInput = request
            process.standardOutput = response
            let fd = response.fileHandleForReading.fileDescriptor
            let flags = fcntl(fd, F_GETFL)
            guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { throw Failure.target }
            try process.run()
            var bytes = Data()
            let expiry = ProcessInfo.processInfo.systemUptime + 2
            while !cancelled, process.isRunning, bytes.count < 96, ProcessInfo.processInfo.systemUptime < expiry {
                try Task.checkCancellation()
                var byte: UInt8 = 0
                let count = read(fd, &byte, 1)
                if count < 0 && (errno == EAGAIN || errno == EINTR) {
                    try await Task.sleep(nanoseconds: 5_000_000)
                    continue
                }
                guard count == 1 else { throw Failure.target }
                if byte == 10 {
                    let fields = String(decoding: bytes, as: UTF8.self).components(separatedBy: " ")
                    guard let attachment = ClickTargetReview.Attachment(child: process, ready: fields,
                              fixtureHash: fixtureHash, controllerHash: controllerHash, native: native,
                              preflight: { [weak self] in self?.cancelled == false ? receipt : nil }),
                          attachment.available() else { throw Failure.target }
                    return attachment
                }
                bytes.append(byte)
            }
            throw Failure.timeout
        } catch { cancel(); throw error }
    }

    public func cancel() {
        cancelled = true
        if let process = child, Self.reservedChild === process { Self.reservedChild = nil }
        try? input?.fileHandleForWriting.close()
        try? output?.fileHandleForReading.close()
        input = nil
        output = nil
        // The dedicated child exits on EOF or its own hard deadline.
    }
}
