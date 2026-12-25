import Foundation
import Observation
import SwiftUI

struct NodeResult: Sendable {
    var overview: NodeOverview?
    var services: [ServiceInfo]?
    var errorText: String?
    var latencyMs: Int?
    var sites: [SiteDef]? = nil
}

@MainActor
@Observable
final class AppStore {

    // MARK: 状态
    var servers: [ServerConfig] = []
    var snapshots: [String: NodeSnapshot] = [:]
    var lastUpdated: Date?
    var isRefreshing = false
    var tab: AppTab = .overview
    var refreshInterval: Double = 5
    var autoRefresh = true
    var appearance: AppearanceMode = .system
    var forceDemo = false
    var toast: ToastMessage?
    var actionInFlight: Set<String> = []
    var launchRoute: Route?
    var serversLoaded = false
    /// App 内自定义站点清单；nil = 跟随 Agent 下发的 sites 配置（无配置时回退内置 SiteCatalog）
    var customSites: [SiteDef]?

    private var pollTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    private struct StoredSettings: Codable {
        var refreshInterval: Double
        var autoRefresh: Bool
        var appearance: AppearanceMode
        var forceDemo: Bool
    }

    // MARK: 计算属性
    var activeServers: [ServerConfig] { servers.filter { $0.enabled } }

    var orderedSnapshots: [NodeSnapshot] {
        activeServers.map { server in
            snapshots[server.id] ?? NodeSnapshot(server: server, overview: nil, services: [], online: false, errorText: nil, latencyMs: nil, updatedAt: nil, isDemo: forceDemo || !server.isConfigured)
        }
    }

    var allServices: [(server: ServerConfig, service: ServiceInfo)] {
        orderedSnapshots.flatMap { snap in
            snap.services.map { (server: snap.server, service: $0) }
        }
    }

    var totalCounts: NodeCounts {
        var total = 0, running = 0, stopped = 0, err = 0, degraded = 0
        for snap in orderedSnapshots {
            guard let c = snap.overview?.counts else { continue }
            total += c.total; running += c.running; stopped += c.stopped; err += c.error; degraded += c.degraded
        }
        return NodeCounts(total: total, running: running, stopped: stopped, error: err, degraded: degraded)
    }

    var onlineNodes: Int { orderedSnapshots.filter { $0.online }.count }
    var isDemoActive: Bool { forceDemo || orderedSnapshots.contains(where: { $0.isDemo }) }

    /// 当前生效的站点清单：自定义 > 各节点 Agent 下发（按节点顺序合并）> 内置兜底
    var sites: [SiteDef] {
        if let custom = customSites { return custom }
        let remote = orderedSnapshots.flatMap { $0.sites }
        return remote.isEmpty ? SiteCatalog.all : remote
    }

    /// 站点清单来源说明（供管理页展示）
    var sitesSourceNote: String {
        if customSites != nil { return "当前使用 App 内自定义清单（保存在本机）" }
        let remote = orderedSnapshots.flatMap { $0.sites }
        if remote.isEmpty { return "当前使用内置清单：在任一节点 agent.json 写入 sites 配置并重启 Agent，即可远程下发站点" }
        let names = orderedSnapshots.filter { !$0.sites.isEmpty }.map { $0.server.name }.joined(separator: "、")
        return "当前跟随服务器配置（来自 \(names) 的 agent.json → sites）"
    }

    func saveCustomSites(_ list: [SiteDef]) {
        customSites = list
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: Keys.sites)
        }
    }

    func resetSitesToServer() {
        customSites = nil
        defaults.removeObject(forKey: Keys.sites)
    }

    func server(_ id: String) -> ServerConfig? { servers.first { $0.id == id } }

    func snapshot(for serverID: String) -> NodeSnapshot? { snapshots[serverID] }

    func service(serverID: String, serviceID: String) -> ServiceInfo? {
        snapshots[serverID]?.services.first { $0.id == serviceID }
    }

    func services(for serverID: String) -> [ServiceInfo] {
        snapshots[serverID]?.services ?? []
    }

    func isActing(serverID: String, serviceID: String) -> Bool {
        actionInFlight.contains(serverID + "|" + serviceID)
    }

    // MARK: 启动与持久化
    init() {
        // 首帧前就准备好设置与演示数据，避免启动瞬间闪出空状态
        loadPersisted()
        parseLaunchArguments()
        if forceDemo {
            seedDemoSynchronously()
        }
    }

    func bootstrap() {
        guard !serversLoaded else { return }
        serversLoaded = true
        loadPersisted()
        parseLaunchArguments()
        if forceDemo {
            seedDemoSynchronously()
        }
        if autoRefresh {
            startPolling()
        } else {
            // 关闭自动刷新时（例如截图参数 -ndAutoRefresh 0）仍立即同步一次
            Task { await refreshAll() }
        }
    }

    /// 演示模式下同步填充数据，不经过异步任务
    private func seedDemoSynchronously() {
        var results: [String: NodeResult] = [:]
        for server in activeServers {
            let svcs = DemoData.services(for: server)
            results[server.id] = NodeResult(
                overview: DemoData.overview(for: server, services: svcs),
                services: svcs,
                errorText: nil,
                latencyMs: nil
            )
        }
        guard !results.isEmpty else { return }
        apply(results)
        lastUpdated = Date()
    }

    func loadPersisted() {
        if let data = defaults.data(forKey: Keys.servers), let decoded = try? JSONDecoder().decode([ServerConfig].self, from: data), !decoded.isEmpty {
            servers = decoded
        } else {
            servers = Self.defaultServers()
        }
        if let data = defaults.data(forKey: Keys.settings), let s = try? JSONDecoder().decode(StoredSettings.self, from: data) {
            refreshInterval = s.refreshInterval
            autoRefresh = s.autoRefresh
            appearance = s.appearance
            forceDemo = s.forceDemo
        }
        if let data = defaults.data(forKey: Keys.sites), let decoded = try? JSONDecoder().decode([SiteDef].self, from: data) {
            customSites = decoded
        } else {
            customSites = nil
        }
        for server in servers where server.enabled {
            if snapshots[server.id] == nil {
                snapshots[server.id] = NodeSnapshot(server: server, overview: nil, services: [], online: false, errorText: nil, latencyMs: nil, updatedAt: nil, isDemo: forceDemo || !server.isConfigured)
            }
        }
    }

    static func defaultServers() -> [ServerConfig] {
        [
            ServerConfig(id: "tokyo", name: "东京机", region: "东京 · DMIT", baseURL: Prefill.tokyoURL, token: Prefill.tokyoToken, enabled: true),
            ServerConfig(id: "hz", name: "杭州机", region: "杭州 · 阿里云", baseURL: Prefill.hzURL, token: Prefill.hzToken, enabled: true),
        ]
    }

    func saveServers() {
        if let data = try? JSONEncoder().encode(servers) {
            defaults.set(data, forKey: Keys.servers)
        }
        persistSettings()
    }

    func persistSettings() {
        let s = StoredSettings(refreshInterval: refreshInterval, autoRefresh: autoRefresh, appearance: appearance, forceDemo: forceDemo)
        if let data = try? JSONEncoder().encode(s) {
            defaults.set(data, forKey: Keys.settings)
        }
    }

    func updateServer(_ config: ServerConfig) {
        if let idx = servers.firstIndex(where: { $0.id == config.id }) {
            servers[idx] = config
        } else {
            servers.append(config)
        }
        if config.enabled {
            snapshots[config.id] = NodeSnapshot(server: config, overview: snapshots[config.id]?.overview, services: snapshots[config.id]?.services ?? [], online: false, errorText: nil, latencyMs: nil, updatedAt: snapshots[config.id]?.updatedAt, isDemo: forceDemo || !config.isConfigured)
        } else {
            snapshots.removeValue(forKey: config.id)
        }
        saveServers()
    }

    func resetServersToDefault() {
        servers = Self.defaultServers()
        snapshots.removeAll()
        for server in servers {
            snapshots[server.id] = NodeSnapshot(server: server, overview: nil, services: [], online: false, errorText: nil, latencyMs: nil, updatedAt: nil, isDemo: forceDemo || !server.isConfigured)
        }
        saveServers()
    }

    private enum Keys {
        static let servers = "nd.servers.v1"
        static let settings = "nd.settings.v1"
        static let sites = "nd.sites.v1"
    }

    // MARK: 启动参数（截图 / 调试）
    private func parseLaunchArguments() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }
        if value("-ndDemo") == "1" { forceDemo = true }
        if value("-ndAutoRefresh") == "0" { autoRefresh = false }
        switch value("-ndScreen") ?? "" {
        case "sites":
            tab = .sites
        case "services":
            tab = .services
        case "settings":
            tab = .settings
        case "detail":
            tab = .overview
            launchRoute = .service(serverID: value("-ndServer") ?? "tokyo", serviceID: value("-ndService") ?? "docker:zipline")
        case "node":
            tab = .overview
            launchRoute = .node(serverID: value("-ndServer") ?? "tokyo")
        default:
            tab = .overview
        }
    }

    // MARK: 轮询
    func startPolling() {
        pollTask?.cancel()
        guard autoRefresh else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                // 后台轮询静默刷新：不翻转 isRefreshing，避免每 5 秒让顶栏/刷新按钮重绘一次
                await self.refreshAll(silent: true)
                let interval = max(2.0, self.refreshInterval)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    /// 回到前台时恢复轮询（若本来就在跑则不重复启动）
    func resumePollingIfNeeded() {
        guard autoRefresh, pollTask == nil else { return }
        startPolling()
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: 刷新
    func refreshAll(silent: Bool = false) async {
        if isRefreshing { return }
        if !silent { isRefreshing = true }
        defer { if !silent { isRefreshing = false } }
        let targets = activeServers
        let demo = forceDemo
        var results: [String: NodeResult] = [:]
        await withTaskGroup(of: (String, NodeResult).self) { group in
            for server in targets {
                group.addTask {
                    let res = await Self.loadNode(server: server, forceDemo: demo)
                    return (server.id, res)
                }
            }
            for await (id, res) in group {
                results[id] = res
            }
        }
        apply(results)
        lastUpdated = Date()
    }

    private func apply(_ results: [String: NodeResult]) {
        let demo = forceDemo
        for server in servers where server.enabled {
            guard let res = results[server.id] else { continue }
            var snap = snapshots[server.id] ?? NodeSnapshot(server: server, overview: nil, services: [], online: false, errorText: nil, latencyMs: nil, updatedAt: nil, isDemo: false)
            snap.server = server
            snap.isDemo = demo || !server.isConfigured
            if let ov = res.overview, let svcs = res.services {
                snap.overview = ov
                snap.services = svcs
                snap.online = true
                snap.errorText = nil
                snap.latencyMs = res.latencyMs
                snap.updatedAt = Date()
                // 新版 Agent 会随服务列表下发 sites；旧版无此字段（nil）时保持原值（空则回退内置清单）
                if let remoteSites = res.sites {
                    snap.sites = remoteSites
                }
            } else {
                snap.online = false
                snap.errorText = res.errorText ?? "未知错误"
                snap.latencyMs = nil
            }
            // 数据未变化时不写回，避免整棵视图树无意义重绘（例如断网期间每 5 秒重复同一错误）
            if snapshots[server.id] != snap {
                snapshots[server.id] = snap
            }
        }
        for id in snapshots.keys where !servers.contains(where: { $0.id == id && $0.enabled }) {
            snapshots.removeValue(forKey: id)
        }
    }

    nonisolated private static func loadNode(server: ServerConfig, forceDemo: Bool) async -> NodeResult {
        if forceDemo || !server.isConfigured {
            let services = await MainActor.run { DemoData.services(for: server) }
            let overview = await MainActor.run { DemoData.overview(for: server, services: services) }
            return NodeResult(overview: overview, services: services, errorText: nil, latencyMs: nil)
        }
        let start = Date()
        do {
            async let overviewTask = APIClient.overview(server: server)
            async let servicesTask = APIClient.services(server: server)
            let (ov, sv) = try await (overviewTask, servicesTask)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let remoteSites = sv.sites?.compactMap { SiteDef(dto: $0, serverID: server.id) }
            return NodeResult(overview: ov, services: sv.services, errorText: nil, latencyMs: ms, sites: remoteSites)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return NodeResult(overview: nil, services: nil, errorText: message, latencyMs: nil)
        }
    }

    func demoOverview(for server: ServerConfig) -> NodeOverview? {
        guard forceDemo || !server.isConfigured else { return nil }
        let services = DemoData.services(for: server)
        return DemoData.overview(for: server, services: services)
    }

    // MARK: 操作
    func perform(_ action: ServiceAction, serverID: String, service: ServiceInfo) async -> Bool {
        guard let server = server(serverID) else { return false }
        let key = serverID + "|" + service.id
        guard !actionInFlight.contains(key) else { return false }
        actionInFlight.insert(key)
        defer { actionInFlight.remove(key) }

        if forceDemo || !server.isConfigured {
            try? await Task.sleep(nanoseconds: 500_000_000)
            showToast("演示模式：已模拟\(action.label)「\(service.title)」", isError: false)
            return true
        }
        do {
            let payload = try await APIClient.action(server: server, serviceID: service.id, action: action.rawValue)
            updateService(serverID: serverID, service: payload.service)
            showToast("已\(action.label)「\(service.title)」", isError: false)
            await refreshAll()
            return true
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            showToast("\(action.label)失败：\(message)", isError: true)
            return false
        }
    }

    func updateService(serverID: String, service: ServiceInfo) {
        guard var snap = snapshots[serverID], let idx = snap.services.firstIndex(where: { $0.id == service.id }) else { return }
        snap.services[idx] = service
        snapshots[serverID] = snap
    }

    func fetchLogs(serverID: String, service: ServiceInfo, lines: Int = 160) async -> Result<String, NodeDeckError> {
        guard let server = server(serverID) else { return .failure(.notConfigured) }
        if forceDemo || !server.isConfigured {
            try? await Task.sleep(nanoseconds: 300_000_000)
            return .success(DemoData.logs(for: service, server: server))
        }
        do {
            let payload = try await APIClient.logs(server: server, serviceID: service.id, lines: lines)
            return .success(payload.text.isEmpty ? "（暂无日志输出）" : payload.text)
        } catch {
            return .failure((error as? NodeDeckError) ?? .transport(error.localizedDescription))
        }
    }

    func testConnection(_ server: ServerConfig) async -> (ok: Bool, message: String) {
        if forceDemo || !server.isConfigured {
            return (true, "演示模式：无需连接")
        }
        let start = Date()
        do {
            let health = try await APIClient.health(server: server)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return (true, "连接正常 · Agent v\(health.version) · 延迟 \(ms) ms")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return (false, message)
        }
    }

    // MARK: Toast
    func showToast(_ text: String, isError: Bool) {
        toastTask?.cancel()
        let message = ToastMessage(text: text, isError: isError)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
            toast = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast?.id == message.id {
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.toast = nil
                }
            }
        }
    }
}
