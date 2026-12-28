import AppKit
import CoreGraphics

@MainActor
func benchmark(_ model: CaptureViewModel) async {
    func log(_ message: String) { print(message); fflush(stdout) }
    func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
    guard CGPreflightScreenCaptureAccess() else { log("BLOCKED preflight"); exit(2) }
    var children = [Process]()
    func fail(_ stage: String) async -> Never {
        log("FAIL " + stage)
        await model.shutdown()
        for p in children where p.isRunning { p.terminate() }
        exit(1)
    }
    for _ in 0..<2 {
        let p = Process()
        p.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("SyntheticPattern")
        do { try p.run() } catch { await fail("generator") }
        children.append(p)
    }
    await pause(1800)
    model.refresh()
    for _ in 0..<100 where model.refreshing { await pause(100) }
    var ids = [String]()
    for p in children {
        let matches = model.sources.filter { $0.id.hasPrefix("window:\(p.processIdentifier):") }
        guard matches.count == 1 else { await fail("source count \(matches.count)") }
        ids.append(matches[0].id)
    }
    func start(_ index: Int, _ fps: Int) async {
        guard children[index].isRunning else { await fail("generator exited") }
        model.select(ids[index])
        guard model.selectedID == ids[index] else { await fail("selection") }
        model.fps = fps
        model.maximumWidth = 1280
        #if CLEANUP_FAULT
        model.maximumWidth = 640
        #endif
        model.start()
        for _ in 0..<100 where model.frame == nil { await pause(100) }
        guard model.canStop, model.frame != nil else { await fail("start") }
    }
    func stopped() async {
        guard model.frame == nil else { await fail("stale") }
        for _ in 0..<100 where !model.canConfigure { await pause(100) }
        guard model.state == .idle else { await fail("cleanup") }
        let frozen = model.metrics
        await pause(500)
        guard model.metrics == frozen, model.frame == nil, frozen.framesPerSecond == 0 else { await fail("freeze") }
    }
    if ProcessInfo.processInfo.environment["RSS_ONLY"] == "1" {
        await start(0, 30)
        log("sampling")
        await pause(610000)
        guard model.canStop, model.metrics.framesPerSecond > 0 else { await fail("stream") }
        log("received=\(model.metrics.receivedFrames) overwrites=\(model.metrics.overwrites)")
        model.stop()
        await stopped()
        log("idle")
        await pause(35000)
        for p in children where p.isRunning { p.terminate() }
        exit(0)
    }
    await start(0, 5)
    #if CLEANUP_FAULT
    await pause(800)
    guard model.metrics.width == 640 else { await fail("width") }
    model.stop()
    await pause(2000)
    guard case .failed(let message) = model.state, message.contains("injected-stop"),
          message.contains("injected-detach"), model.frame == nil, model.canStart else { await fail("fault handling") }
    for p in children where p.isRunning { p.terminate() }
    log("PASS 640px cleanup fault")
    exit(0)
    #else
    model.select(ids[1])
    await stopped()
    await start(1, 10)
    children[1].terminate()
    await pause(4000)
    guard case .failed = model.state, model.frame == nil else { await fail("disappearance") }
    log("PASS switch and disappearance")
    for _ in 0..<5 {
        await start(0, 15)
        model.stop()
        await stopped()
    }
    log("PASS restart x5")
    for fps in [15, 30] {
        await start(0, fps)
        let t = ProcessInfo.processInfo.systemUptime
        let cpu = clock()
        for i in 1...(fps == 15 ? 3 : 60) {
            await pause(10000)
            guard model.canStop else { await fail("stream") }
            let m = model.metrics
            let seconds = ProcessInfo.processInfo.systemUptime - t
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let percent = Double(clock() - cpu) * 100 / Double(CLOCKS_PER_SEC) / seconds
            log("\(fps) sample=\(i) \(m.width)x\(m.height) n=\(m.receivedFrames) fps=\(Double(m.receivedFrames)/seconds) overwrite=\(m.overwrites) conversion=\(m.conversionFailures) p50=\(model.latency.p50) p95=\(model.latency.p95) cpu=\(percent) peakRSS=\(usage.ru_maxrss)")
        }
        model.stop()
        await stopped()
    }
    let final = model.metrics
    await pause(30000)
    guard model.metrics == final, model.frame == nil else { await fail("idle") }
    children[0].terminate()
    log("PASS")
    exit(0)
    #endif
}
