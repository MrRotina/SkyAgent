import Foundation
import CryptoKit

// One explicit local snapshot. Never serialize the session, receipts or approvals.
struct CheckpointStore {
    enum Failure: Error { case invalid, unavailable }
    struct Snapshot {
        let goal: Goal
        let rounds: Int
        let completed: Int
        let disconnected: Bool
    }
    let directory: URL
    var file: URL { directory.appendingPathComponent("offline-v1.bin") }
    static var local: Self {
        Self(directory: URL.applicationSupportDirectory.appendingPathComponent("SkyAgent/OfflineTasks", isDirectory: true))
    }
    private let fm = FileManager.default
    private func kind(_ url: URL) throws -> FileAttributeType? {
        do {
            guard let type = try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType else { throw Failure.invalid }
            return type
        } catch CocoaError.fileReadNoSuchFile { return nil }
        catch CocoaError.fileNoSuchFile { return nil }
    }
    private func checkDirectory() throws {
        if let type = try kind(directory), type != .typeDirectory { throw Failure.invalid }
    }
    private func validate(_ value: Snapshot) throws {
        guard value.goal != .mark, (1...10).contains(value.rounds), (0..<(value.rounds * 2 + 1)).contains(value.completed) else {
            throw Failure.invalid
        }
    }
    func save(_ value: Snapshot) throws {
        try validate(value)
        try checkDirectory()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try checkDirectory()
        if let type = try kind(file), type != .typeRegular { throw Failure.invalid }
        var folder = directory
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try folder.setResourceValues(settings)
        let bytes = Data([1, value.goal == .inspect ? 0 : 1, UInt8(value.rounds),
                          UInt8(value.completed), value.disconnected ? 1 : 0])
        try (bytes + Data(SHA256.hash(data: bytes))).write(to: file, options: .atomic)
    }
    func load() throws -> Snapshot? {
        try checkDirectory()
        guard let type = try kind(file) else { return nil }
        guard type == .typeRegular else { throw Failure.invalid }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard try input.seekToEnd() == 37 else { throw Failure.invalid }
        try input.seek(toOffset: 0)
        guard let bytes = try input.read(upToCount: 38), bytes.count == 37,
              bytes[0] == 1, bytes[1] <= 1, bytes[4] <= 1,
              Data(SHA256.hash(data: bytes.prefix(5))) == bytes.suffix(32) else { throw Failure.invalid }
        let value = Snapshot(goal: bytes[1] == 0 ? .inspect : .compare, rounds: Int(bytes[2]),
                             completed: Int(bytes[3]), disconnected: bytes[4] == 1)
        try validate(value)
        return value
    }
    func erase() throws {
        try checkDirectory()
        guard let type = try kind(file) else { return }
        guard type == .typeRegular else { throw Failure.invalid }
        try fm.removeItem(at: file)
    }
}
