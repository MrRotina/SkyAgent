import Foundation

struct Handshake {
    let window: UUID
    let number: Int
    let center: CGPoint
    init?(_ message: String) {
        let a = message.split(separator: " ", omittingEmptySubsequences: false)
        guard message.utf8.count <= 160, a.count == 4, let id = UUID(uuidString: String(a[0])),
              let n = Int(a[1]), n > 0, n <= Int(Int32.max),
              let x = Double(a[2]), let y = Double(a[3]), x.isFinite, y.isFinite else { return nil }
        window = id
        number = n
        center = CGPoint(x: x, y: y)
    }
}

/// Require a direct child and a kernel start timestamp even for Process launches
/// where Launch Services does not publish a launch date.
func childStart(_ pid: pid_t) -> Date? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size == MemoryLayout<kinfo_proc>.stride,
          info.kp_eproc.e_ppid == getpid(), info.kp_proc.p_pid == pid else { return nil }
    let start = info.kp_proc.p_un.__p_starttime
    guard start.tv_sec > 0 else { return nil }
    return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)

}
