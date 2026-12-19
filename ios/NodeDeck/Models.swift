import Foundation

// MARK: - 服务器配置

struct ServerConfig: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var region: String
    var baseURL: String
    var token: String
    var enabled: Bool

    var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func url(_ path: String) -> URL? {
        var s = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty, !token.isEmpty else { return nil }
        return URL(string: s + path)
    }

    var displayHost: String {
        guard let host = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host else {
            return baseURL.isEmpty ? "未配置" : baseURL
        }
        return host
    }
}

// MARK: - API 返回模型（与 agent 的 snake_case JSON 对应，解码器用 convertFromSnakeCase）

struct APIErrorPayload: Codable {
    let code: String
    let message: String
}

struct Envelope<T: Codable>: Codable {
    let ok: Bool
    let data: T?
    let error: APIErrorPayload?
}

struct NodeRef: Codable {
    let id: String?
    let name: String?
}

struct NodeCounts: Codable, Hashable {
    let total: Int
    let running: Int
    let stopped: Int
    let error: Int
    let degraded: Int
}

struct NodeOverview: Codable, Hashable {
    let id: String
    let name: String
    let region: String
    let hostname: String
    let ip: String
    let os: String
    let kernel: String
    let arch: String
    let uptimeSeconds: Int
    let load: [Double]
    let cpuPercent: Double
    let cpuCores: Int
    let memTotalMb: Double
    let memUsedMb: Double
    let memPercent: Double
    let swapTotalMb: Double
    let swapUsedMb: Double
    let diskTotalGb: Double
    let diskUsedGb: Double
    let diskPercent: Double
    let counts: NodeCounts
    let errors: [String]
    let agentVersion: String
}

struct ServiceInfo: Codable, Hashable, Identifiable {
    let id: String
    let kind: String
    let name: String
    let title: String
    let desc: String
    let status: String
    let detail: String
    let health: String?
    let cpu: Double?
    let memMb: Double?
    let memLimitMb: Double?
    let pid: Int?
    let uptimeSeconds: Int?
    let restarts: Int?
    let ports: [String]
    let image: String
    let protected: Bool
}

struct ServicesPayload: Codable {
    let services: [ServiceInfo]
    let errors: [String]
    let node: NodeRef?
}

struct LogsPayload: Codable {
    let id: String
    let lines: Int
    let text: String
}

struct ActionPayload: Codable {
    let action: String
    let service: ServiceInfo
    let output: String
}

struct HealthPayload: Codable {
    let service: String
    let version: String
}

// MARK: - 状态枚举与操作

enum SvcStatus: String {
    case running, stopped, error, degraded, unknown

    init(raw: String) {
        self = SvcStatus(rawValue: raw) ?? .unknown
    }
}

enum ServiceAction: String, CaseIterable, Identifiable {
    case start, stop, restart

    var id: String { rawValue }

    var label: String {
        switch self {
        case .start: return "启动"
        case .stop: return "停止"
        case .restart: return "重启"
        }
    }

    var icon: String {
        switch self {
        case .start: return "play.fill"
        case .stop: return "stop.fill"
        case .restart: return "arrow.clockwise"
        }
    }
}

extension ServiceInfo {
    var svcStatus: SvcStatus { SvcStatus(raw: status) }

    /// 该服务当前是否允许执行某个操作（受保护服务一律禁止）
    func canPerform(_ action: ServiceAction) -> Bool {
        if protected { return false }
        switch action {
        case .start:
            return svcStatus == .stopped || svcStatus == .error || svcStatus == .unknown
        case .stop:
            return svcStatus == .running || svcStatus == .degraded
        case .restart:
            return svcStatus != .stopped && svcStatus != .unknown
        }
    }

    /// 内存占比（0...100）；上限无效时返回 nil
    var memPercent: Double? {
        guard let mem = memMb, let limit = memLimitMb, limit > 1 else { return nil }
        return min(100, max(0, mem / limit * 100))
    }
}

// MARK: - 路由 / 标签 / 外观

enum Route: Hashable {
    case node(serverID: String)
    case service(serverID: String, serviceID: String)
}

enum AppTab: Hashable {
    case overview, sites, services, settings
}

enum AppearanceMode: String, CaseIterable, Identifiable, Codable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

// MARK: - 节点快照

struct NodeSnapshot: Equatable {
    var server: ServerConfig
    var overview: NodeOverview?
    var services: [ServiceInfo] = []
    var online: Bool = false
    var errorText: String?
    var latencyMs: Int?
    var updatedAt: Date?

    var isStale: Bool { !online && overview != nil }
    var isDemo: Bool = false
}
