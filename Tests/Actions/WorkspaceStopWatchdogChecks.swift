import Foundation

/// Test-only inert resource. The release observer reads independently held
/// fixture state; no accessibility/input/OS delivery APIs.
final class StopFixture: WorkspaceWatchdogFixture, @unchecked Sendable {
    private let lock = NSLock()
    private var owner: UUID?
    private var attempts = 0
    private var releases = 0
    let unknownAttempt: Bool
    let unknownRelease: Bool
    init(unknownAttempt: Bool = false, unknownRelease: Bool = false) {
        self.unknownAttempt = unknownAttempt; self.unknownRelease = unknownRelease
    }
    func attempt(_ request: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        attempts += 1; owner = request
        return !unknownAttempt
    }
    func release(_ request: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        releases += 1
        guard owner == request, !unknownRelease else { return false }
        owner = nil
        return owner == nil
    }
    func state() -> (Bool, Int, Int) {
        lock.lock(); defer { lock.unlock() }
        return (owner != nil, attempts, releases)
    }
}
enum CheckFailure: Error { case failed(String) }
func check(_ ok: Bool, _ label: String) throws {
    guard ok else { throw CheckFailure.failed(label) }
}
func waitHeld(_ fixture: StopFixture) async throws {
    let deadline = ContinuousClock().now.advanced(by: .seconds(2))
    while !fixture.state().0 {
        guard ContinuousClock().now < deadline else { throw CheckFailure.failed("fixture did not become held") }
        try await Task.sleep(for: .milliseconds(2))
    }
}
func checkReleased(_ f: StopFixture) throws {
    let s = f.state()
    try check(!s.0 && s.1 == 1 && s.2 == 1, "single independently observed release")
}

@main struct WorkspaceStopWatchdogChecks {
    static func main() async throws {
        if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--endpoint-fixture" {
            try await endpointFixture()
            return
        }
        try await actualTimeout()
        try await stopBeforeRun()
        try await cancellation()
        try await unknownAndNoReplay()
        try await race()
        try endpointProcess(mode: .stop)
        try endpointProcess(mode: .disconnected)
        try endpointProcess(mode: .timeout)
        print("workspace stop watchdog checks passed")
    }

    static func actualTimeout() async throws {
        let request = UUID(), fixture = StopFixture()
        let guarder = WorkspaceStopWatchdog(request: request)
        let clock = ContinuousClock(), start = clock.now
        let job = Task { await guarder.run(request: request, occupancy: .milliseconds(100), fixture: fixture) }
        try await waitHeld(fixture)
        let wrong = await guarder.stop(request: UUID())
        try check(wrong == nil && fixture.state().0, "wrong request cannot stop")
        let duplicate = await guarder.run(request: request, occupancy: .seconds(3), fixture: fixture)
        try check(duplicate.disposition == .refused, "no request extension")
        let result = await job.value
        let elapsed = start.duration(to: clock.now)
        try check(elapsed >= .milliseconds(95) && elapsed < .seconds(2), "actual monotonic timeout")
        try check(result.reason == .timeout && result.disposition == .released, "timeout outcome")
        try checkReleased(fixture)
        let again = await guarder.stop(request: request)
        try check(again == result, "idempotent stop")
        try checkReleased(fixture)
    }

    static func stopBeforeRun() async throws {
        let id = UUID(), fixture = StopFixture()
        let watchdog = WorkspaceStopWatchdog(request:id)
        let wrong = await watchdog.stop(request:UUID())
        try check(wrong == nil,"unbound stop ignored")
        let stopped = await watchdog.stop(request:id,reason:.disconnected)
        try check(stopped?.attempted == false && stopped?.disposition == .refused,"pre-start stop seals request")
        let late = await watchdog.run(request:id,occupancy:.seconds(1),fixture:fixture)
        try check(!late.attempted && fixture.state().1 == 0 && fixture.state().2 == 0,"late request cannot continue")
    }

    static func cancellation() async throws {
        let request = UUID(), fixture = StopFixture()
        let guarder = WorkspaceStopWatchdog(request: request)
        let job = Task { await guarder.run(request: request, occupancy: .seconds(3), fixture: fixture) }
        try await waitHeld(fixture)
        let clock = ContinuousClock(), start = clock.now
        job.cancel()
        let result = await job.value
        try check(result.reason == .cancelled && result.disposition == .released && start.duration(to: clock.now) < .seconds(2), "cancel actively releases")
        try checkReleased(fixture)
    }

    static func unknownAndNoReplay() async throws {
        let request = UUID()
        let guarder = WorkspaceStopWatchdog(request: request)
        let fixture = StopFixture(unknownAttempt: true)
        let result = await guarder.run(request: request, occupancy: .seconds(1), fixture: fixture)
        try check(result.reason == .attemptUnknown && result.disposition == .released, "unknown attempt must release, never retry")
        try checkReleased(fixture)
        let bad = await guarder.run(request: UUID(), occupancy: .seconds(1), fixture: fixture)
        try check(bad.disposition == .refused && !bad.attempted, "terminal endpoint refuses fresh request")
        let id = UUID(), held = StopFixture(unknownRelease: true)
        let unknown = WorkspaceStopWatchdog(request: id)
        let task = Task { await unknown.run(request: id, occupancy: .milliseconds(30), fixture: held) }
        let uncertain = await task.value
        try check(uncertain.disposition == .releaseUnknown && held.state().0, "uncertain release remains explicit")
        let again = await unknown.stop(request: id)
        try check(again == uncertain && held.state().2 == 1, "no blind repeated release")
        let refused = await unknown.run(request: id, occupancy: .seconds(1), fixture: held)
        try check(refused.disposition == .refused && held.state().1 == 1, "no replay after uncertain release")
    }

    static func race() async throws {
        for _ in 0..<12 {
            let request = UUID(), fixture = StopFixture()
            let watchdog = WorkspaceStopWatchdog(request: request)
            let job = Task { await watchdog.run(request: request, occupancy: .milliseconds(50), fixture: fixture) }
            try await waitHeld(fixture)
            await withTaskGroup(of: Void.self) { group in
                for i in 0..<8 {
                    group.addTask {
                        if i.isMultiple(of: 2) { try? await Task.sleep(for: .milliseconds(50)) }
                        _ = await watchdog.stop(request: request, reason: i.isMultiple(of: 2) ? .disconnected : .stop)
                    }
                }
                group.addTask { job.cancel() }
            }
            let result = await job.value
            try check(result.disposition == .released, "raced terminal result")
            try checkReleased(fixture)
        }
    }

    /// Same executable in separate process, with private stdin/stdout pipes.
    /// The endpoint itself owns fixture/timer; controller can stop or close
    /// its pipe. Nothing is installed or made accessible globally.
    static func endpointFixture() async throws {
        let request = UUID(), fixture = StopFixture()
        let watcher = WorkspaceStopWatchdog(request: request)
        let job = Task { await watcher.run(request: request, occupancy: .seconds(3), fixture: fixture) }
        try await waitHeld(fixture)
        FileHandle.standardOutput.write(Data("HELD\n".utf8))
        let reader = Task.detached {
            // Pipe reader is not the actor that owns timeout/release.
            let line = readLine()
            let reason: WorkspaceStopWatchdog.Reason = line == "STOP" ? .stop : .disconnected
            _ = await watcher.stop(request: request, reason: reason)
        }
        let result = await job.value
        try checkReleased(fixture)
        FileHandle.standardOutput.write(Data("RELEASED \(result.reason.rawValue) count=1\n".utf8))
        reader.cancel()
    }

    static func endpointProcess(mode: WorkspaceStopWatchdog.Reason) throws {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        process.arguments = ["--endpoint-fixture"]
        process.standardInput = input; process.standardOutput = output
        try process.run()
        // This exact child process is the only target of emergency cleanup.
        let emergency = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: emergency)
        defer {
            emergency.cancel()
            if process.isRunning { process.terminate(); process.waitUntilExit() }
        }
        func line() throws -> String {
            var bytes = Data()
            while let b = try output.fileHandleForReading.read(upToCount: 1), !b.isEmpty {
                if b == Data([10]) { return String(decoding: bytes, as: UTF8.self) }
                bytes.append(b)
                try check(bytes.count < 128, "bounded fixture response")
            }
            throw CheckFailure.failed("unexpected EOF")
        }
        try check(try line() == "HELD", "independent endpoint occupancy")
        let clock = ContinuousClock(), start = clock.now
        if mode == .stop { input.fileHandleForWriting.write(Data("STOP\n".utf8)) }
        if mode != .timeout { try input.fileHandleForWriting.close() }
        let response = try line()
        try check(response == "RELEASED \(mode.rawValue) count=1", "independent endpoint release signal \(response)")
        let elapsed = start.duration(to: clock.now)
        if mode == .timeout {
            try check(elapsed >= .seconds(2) && elapsed < .seconds(5),"endpoint timer releases even while pipe open")
            try input.fileHandleForWriting.close()
        } else {
            try check(elapsed < .seconds(2), "endpoint release before watchdog deadline")
        }
        process.waitUntilExit()
        try check(process.terminationStatus == 0, "endpoint fixture clean exit")
    }
}
