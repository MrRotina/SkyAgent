import Foundation
#if canImport(SkyAgentActions)
import SkyAgentActions
#endif

/// Ordinary Home has no trusted native endpoint adapter. A configured tool
/// shape or a successful dedicated fixture test cannot establish a live
/// connection. This status is informational and never requests permissions.
enum HomeControlReadiness: Equatable {
    case noConfiguredTools
    case noVerifiedEndpoint(configuredTools: Int)

    static var current: Self { Self(configuredTools: ReviewedTool.workspaceSystem) }

    init(configuredTools: Set<ReviewedTool>) {
        self = configuredTools.isEmpty ? .noConfiguredTools : .noVerifiedEndpoint(configuredTools: configuredTools.count)
    }

    var title: String { "真实键鼠未连接" }
    var detail: String {
        switch self {
        case .noConfiguredTools:
            return "普通任务可观察和规划；模拟仅改变内存画板。当前未开放真实系统输入。"
        case .noVerifiedEndpoint:
            return "已配置操作类型，但普通任务尚未连接可信控制端。模拟仅改变内存画板。"
        }
    }

    var diagnostic: String {
        switch self {
        case .noConfiguredTools:
            return "真实输入操作类型 0 · 未连接可信控制端。不是对录屏或辅助功能权限的检测结果。"
        case .noVerifiedEndpoint(let count):
            return "真实输入操作类型 \(count) · 未连接可信控制端。操作类型不代表授权或连接成功。"
        }
    }
}
