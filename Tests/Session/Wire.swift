import Darwin
import Foundation

// An inherited duplex socket between two copies of this test executable.
// No address, listener, user input, model or production endpoint.
struct Wire {
    let fd: Int32

    func sendFrame(_ body: String) throws {
        let bytes = Array(body.utf8)
        guard (1...128).contains(bytes.count) else { throw SessionFailure.invalid }
        let frame = [UInt8(bytes.count)] + bytes
        let n = frame.withUnsafeBytes { send(fd, $0.baseAddress!, frame.count, MSG_DONTWAIT) }
        guard n == frame.count else { throw SessionFailure.offline }
    }

    func receive(until deadline: UInt64) async throws -> String {
        var bytes = [UInt8]()
        while DispatchTime.now().uptimeNanoseconds < deadline {
            try Task.checkCancellation()
            var byte: UInt8 = 0
            let n = recv(fd, &byte, 1, MSG_DONTWAIT)
            if n == 1 {
                if bytes.isEmpty && !(1...128).contains(byte) { throw SessionFailure.invalid }
                bytes.append(byte)
                if bytes.count == Int(bytes[0]) + 1 {
                    guard let body = String(bytes: bytes.dropFirst(), encoding: .ascii) else {
                        throw SessionFailure.invalid
                    }
                    return body
                }
            } else if n < 0 && (errno == EAGAIN || errno == EINTR) {
                try await Task.sleep(nanoseconds: 500_000)
            } else { throw SessionFailure.offline }
        }
        throw SessionFailure.offline
    }
}

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

func launchChild(_ arguments: [String]) throws -> (Wire, Process) {
    var fds: [Int32] = [-1, -1]
    precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = arguments
    child.environment = [:]
    let input = FileHandle(fileDescriptor: fds[1], closeOnDealloc: true)
    child.standardInput = input
    defer { input.closeFile() }
    do { try child.run() } catch { close(fds[0]); throw error }
    return (Wire(fd: fds[0]), child)
}
