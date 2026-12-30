import Foundation
import CoreGraphics
import SkyAgentCapture
import SkyAgentSessionKit

/// Only a child created by this app can provide a bridge source. Never select by title alone.
private enum SyntheticFailure: LocalizedError {
    case permissionDenied, sourceUnavailable
    var errorDescription: String? {
        switch self {
        case .permissionDenied: return "未检测到录屏权限，未启动合成采集。"
        case .sourceUnavailable: return "无法确认专用合成来源，已停止。"
        }
    }
}

@MainActor
final class SyntheticSource {
    private var child: Process?
    private(set) var id: String?
    var active: Bool { child?.isRunning == true }

    private(set) var workspace = false

    func launch(workspace: Bool = false) throws {
        guard CGPreflightScreenCaptureAccess() else { throw SyntheticFailure.permissionDenied }
        guard child == nil, let directory = Bundle.main.executableURL?.deletingLastPathComponent()
        else { throw SyntheticFailure.sourceUnavailable }
        let process = Process()
        process.executableURL = directory.appendingPathComponent("SyntheticPattern")
        process.arguments = [workspace ? "--workspace" : "--bridge"]
        try process.run()
        self.workspace = workspace
        child = process
    }

    func bind(_ sources: [CaptureSource]) -> CaptureSource? {
        guard let child = child, child.isRunning else { return nil }
        let matches = sources.filter { $0.id.hasPrefix("window:\(child.processIdentifier):") }
        guard matches.count == 1, let source = matches.first,
              source.name.hasSuffix(" · SkyAgent Synthetic") else { return nil }
        id = source.id
        return source
    }

    // Query only the exact window of this still-running child. Do not enumerate
    // desktop windows or retain titles. Bounds are an invalidation signal only.
    func workbenchWindow() -> WorkspaceReading.Window? {
        guard workspace, let child = child, child.isRunning, let id = id,
              let tail = id.split(separator: ":").last, let number = UInt32(tail), number > 0,
              id == "window:\(child.processIdentifier):\(number)",
              let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String:Any]],
              list.count == 1, let info = list.first,
              info[kCGWindowNumber as String] as? UInt32 == number,
              info[kCGWindowOwnerPID as String] as? Int32 == child.processIdentifier,
              info[kCGWindowIsOnscreen as String] as? Bool == true,
              let raw = info[kCGWindowBounds as String] as? [String:Any],
              let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary), child.isRunning
        else { return nil }
        return WorkspaceReading.Window(pid: child.processIdentifier, number: number, bounds: bounds)
    }

    func stop() {
        if let child = child, child.isRunning { child.terminate() }
        workspace = false
        child = nil
        id = nil
    }
}
