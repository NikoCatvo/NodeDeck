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
    /// Agent v1.1+ 随服务列表下发的本站点清单（旧版 Agent 无此字段 → nil，App 回退内置清单）
    let sites: [SiteConfigDTO]?
}

/// Agent `agent.json` 中 `sites` 字段的原始结构，全部可选以兼容缺省字段
struct SiteConfigDTO: Codable, Hashable {
    let id: String?
    let title: String?
    let domain: String?
    let url: String?
    let icon: String?
    let note: String?
    let primary: String?
    let extra: [String]?
}

/// 站点定义：内置清单 / Agent 远端下发 / App 内自定义编辑 共用同一结构
struct SiteDef: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var title: String
    var domain: String
    var urlString: String
    var serverID: String
    var primaryServiceID: String?
    var extraServiceIDs: [String]
    var icon: String
    var note: String

    var route: Route? {
        guard let sid = primaryServiceID, !sid.isEmpty else { return nil }
        return Route.service(serverID: serverID, serviceID: sid)
    }

    init(id: String, title: String, domain: String = "", urlString: String = "", serverID: String,
         primaryServiceID: String? = nil, extraServiceIDs: [String] = [], icon: String = "globe", note: String = "") {
        self.id = id
        self.title = title
        self.domain = domain
        self.urlString = urlString
        self.serverID = serverID
        self.primaryServiceID = primaryServiceID
        self.extraServiceIDs = extraServiceIDs
        self.icon = icon
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawID = try c.decode(String.self, forKey: .id)
        id = rawID
        let rawTitle = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        title = rawTitle.isEmpty ? rawID : rawTitle
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        urlString = try c.decodeIfPresent(String.self, forKey: .urlString) ?? ""
        serverID = try c.decodeIfPresent(String.self, forKey: .serverID) ?? "tokyo"
        primaryServiceID = try c.decodeIfPresent(String.self, forKey: .primaryServiceID)
        extraServiceIDs = try c.decodeIfPresent([String].self, forKey: .extraServiceIDs) ?? []
        let rawIcon = try c.decodeIfPresent(String.self, forKey: .icon) ?? ""
        icon = rawIcon.isEmpty ? "globe" : rawIcon
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    /// 由 Agent 下发的配置构造，serverID 取返回该配置的节点
    init?(dto: SiteConfigDTO, serverID: String) {
        guard let sid = dto.id?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty else { return nil }
        let title = (dto.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = (dto.primary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let icon = (dto.icon ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            id: sid,
            title: title.isEmpty ? sid : title,
            domain: dto.domain ?? "",
            urlString: dto.url ?? "",
            serverID: serverID,
            primaryServiceID: primary.isEmpty ? nil : primary,
            extraServiceIDs: (dto.extra ?? []).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
            icon: icon.isEmpty ? "globe" : icon,
            note: dto.note ?? ""
        )
    }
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

/// 打开 App 时检测到的「新服务 / 新站点」候选，确认后追加进站点清单
struct NewSiteCandidate: Identifiable, Equatable {
    enum Kind: String {
        case service, site
    }

    let id: String
    let kind: Kind
    let serverID: String
    let serverName: String
    let title: String
    let detail: String
    /// 确认添加时写入站点清单的定义
    let site: SiteDef

    var kindLabel: String { kind == .service ? "新服务" : "新站点" }

    var summaryLine: String {
        let tail = detail.isEmpty ? "" : "（\(detail)）"
        return "\(serverName) · \(kindLabel)：\(title)\(tail)"
    }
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
    /// 该节点 Agent 下发的站点清单（节点离线时保留上次成功获取的结果）
    var sites: [SiteDef] = []
}
