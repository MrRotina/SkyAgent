import Foundation

@main @MainActor enum HomeShort {
    static func main() async {
        let ordinary = HomeControlReadiness.current
        precondition(ReviewedTool.workspaceSystem.isEmpty && ordinary == .noConfiguredTools)
        precondition(ordinary.title == "真实键鼠未连接" && ordinary.detail.contains("内存画板"))
        precondition(ordinary.diagnostic.contains("不是对录屏或辅助功能权限的检测结果"))
        let configured = HomeControlReadiness(configuredTools: [.click, .scroll])
        precondition(configured == .noVerifiedEndpoint(configuredTools: 2))
        precondition(configured.title == ordinary.title && configured.diagnostic.contains("真实输入操作类型 2") && configured.diagnostic.contains("不代表授权或连接成功"))
        print("PASS Home readiness remains disconnected even for configured shapes; no permission claim")
        var now = 10.0
        for (goal, count, point) in [("visual click red", 1, "79, 79"), ("visual scroll blue 3", 2, "239, 79")] {
            var home = TaskHome()
            home.input = goal
            home.submit()
            precondition(home.request?.visual == true)
            let model = HomeProposal(home.request!.text, clock: { now })
            let old = model.review!.token!
            model.revoke(paused: true)
            model.rebuild()
            let item = model.review!
            precondition(model.steps.count == count && model.steps[0].contains(point))
            model.approve(old)
            precondition(item.phase == .review && item.receipts.isEmpty)
            for i in 1...count {
                let token = item.token!
                precondition(!item.advance(token))
                model.approve(token)
                while item.draining { await Task.yield() }
                item.refresh()
                precondition(item.receipts.count == i && item.released)
                now += 0.6
            }
            precondition(item.phase == .complete && item.token == nil)
            print("PASS home", goal, item.receipts.count)
        }
        let model = HomeProposal("visual scroll red 2", clock: { now })
        let item = model.review!
        now += 11
        model.approve(item.token!)
        precondition(item.phase == .stopped && item.receipts.isEmpty)
        precondition(HomeProposal("visual scroll blue 9").review == nil)
        precondition(HomeProposal("visual blue 3 B").steps.count == 4)
        print("PASS expiry, invalid count and four-step routing")
    }
}
