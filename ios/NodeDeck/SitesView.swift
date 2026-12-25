import SwiftUI

// MARK: - 内置站点清单（兜底：Agent 未下发 sites 配置时使用；控制点映射到真实服务 ID）

enum SiteCatalog {
    static let all: [SiteDef] = [
        SiteDef(
            id: "blog", title: "博客", domain: "catvo.net · www.catvo.net · ovoblog.net",
            urlString: "https://catvo.net/", serverID: "tokyo",
            primaryServiceID: "systemd:catvo-blog.service",
            extraServiceIDs: ["docker:blog-admin", "docker:waline"],
            icon: "doc.richtext",
            note: "停止 = 开启维护页（503）并清理 CDN 缓存；启动 = 恢复上线。由 catvo-blog.service 统一控制。"
        ),
        SiteDef(
            id: "image", title: "图床", domain: "image.catvo.net",
            urlString: "https://image.catvo.net/", serverID: "tokyo",
            primaryServiceID: "docker:zipline",
            extraServiceIDs: ["docker:zipline-db"],
            icon: "photo.on.rectangle",
            note: "停止后站点显示维护页（503）。"
        ),
        SiteDef(
            id: "drive", title: "网盘", domain: "drive.catvo.net",
            urlString: "https://drive.catvo.net/", serverID: "tokyo",
            primaryServiceID: "docker:cloudreve",
            extraServiceIDs: ["docker:aria2"],
            icon: "externaldrive.connected.to.line.below",
            note: "停止后站点显示维护页（503）。"
        ),
        SiteDef(
            id: "github", title: "GitHub 加速", domain: "github.catvo.net",
            urlString: "https://github.catvo.net/", serverID: "tokyo",
            primaryServiceID: "docker:ghproxy",
            extraServiceIDs: [],
            icon: "arrow.triangle.branch",
            note: "停止后站点显示维护页（503）。"
        ),
        SiteDef(
            id: "status", title: "探针", domain: "status.catvo.net",
            urlString: "https://status.catvo.net/", serverID: "tokyo",
            primaryServiceID: "docker:komari",
            extraServiceIDs: [],
            icon: "waveform.path.ecg",
            note: "停止后站点显示维护页（503）。"
        ),
        SiteDef(
            id: "uptime", title: "运行状态页", domain: "catvostatus.com",
            urlString: "https://catvostatus.com/", serverID: "tokyo",
            primaryServiceID: nil, extraServiceIDs: [],
            icon: "checkmark.seal",
            note: "由 Nginx 反代 Better Stack，无独立容器可启停。"
        ),
        SiteDef(
            id: "api", title: "API 中转站", domain: "api.catvo.net",
            urlString: "https://api.catvo.net/", serverID: "hz",
            primaryServiceID: "docker:new-api",
            extraServiceIDs: ["docker:wb2api", "docker:promptshim", "docker:promptshim-nsfw"],
            icon: "arrow.triangle.2.circlepath",
            note: "new-api LLM API 中转网关 · 上游 wb2api 账号池；停止后中转接口不可用。"
        ),
        SiteDef(
            id: "wb2api", title: "WB2API 账号池", domain: "wb.catvo.net",
            urlString: "https://wb.catvo.net/", serverID: "hz",
            primaryServiceID: "docker:wb2api",
            extraServiceIDs: ["docker:promptshim", "docker:promptshim-nsfw"],
            icon: "person.2.badge.gearshape",
            note: "WorkBuddy 转 API 上游面板 · 停止后 API 中转站上游不可用。"
        ),
        SiteDef(
            id: "snow", title: "SnowLuma", domain: "snow.catvo.net",
            urlString: "https://snow.catvo.net/", serverID: "hz",
            primaryServiceID: "docker:snowluma",
            extraServiceIDs: [],
            icon: "snowflake",
            note: "杭州机 QQ 机器人框架 · 停止后不可访问。"
        ),
        SiteDef(
            id: "kakake", title: "咔咔珂框架", domain: "mk.catvo.net",
            urlString: "https://mk.catvo.net/", serverID: "hz",
            primaryServiceID: "pm2:qqbot",
            extraServiceIDs: [],
            icon: "bubble.left.and.bubble.right",
            note: "杭州机 QQ 机器人 · 停止后不可访问。"
        ),
    ]
}

// MARK: - 站点状态

enum SiteState {
    case online, maintenance, error, offline, unknown

    var label: String {
        switch self {
        case .online: return "在线"
        case .maintenance: return "维护中"
        case .error: return "异常"
        case .offline: return "离线"
        case .unknown: return "未知"
        }
    }

    var color: Color {
        switch self {
        case .online: return NDColor.green
        case .maintenance: return NDColor.orange
        case .error: return NDColor.red
        case .offline: return NDColor.gray
        case .unknown: return NDColor.violet
        }
    }

    var icon: String {
        switch self {
        case .online: return "checkmark.circle.fill"
        case .maintenance: return "wrench.and.screwdriver.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .offline: return "wifi.slash"
        case .unknown: return "questionmark.circle.fill"
        }
    }
}

struct SiteStateBadge: View {
    let state: SiteState

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: state.icon)
                .font(.system(size: 10, weight: .bold))
            Text(state.label)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(state.color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background {
            Capsule().fill(state.color.opacity(0.16))
                .overlay { Capsule().strokeBorder(state.color.opacity(0.34), lineWidth: 0.6) }
        }
    }
}

// MARK: - 站点页

private struct PendingSiteAction: Identifiable {
    let id = UUID()
    let site: SiteDef
    let action: ServiceAction
    let service: ServiceInfo
}

struct SitesView: View {
    @Environment(AppStore.self) private var store
    @State private var pending: PendingSiteAction?
    @State private var showManager = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    PageTitle(title: "站点", subtitle: subtitle)
                    manageButton
                    RefreshButton(isRefreshing: store.isRefreshing) {
                        Task { await store.refreshAll() }
                    }
                }
                if store.isDemoActive {
                    DemoBanner()
                }
                LazyVStack(spacing: 12) {
                    ForEach(store.sites) { site in
                        SiteCard(site: site) { action, service in
                            if action == .stop || action == .restart {
                                pending = PendingSiteAction(site: site, action: action, service: service)
                            } else {
                                Task { _ = await store.perform(action, serverID: site.serverID, service: service) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 100)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refreshAll() }
        .sheet(isPresented: $showManager) {
            SiteManagerView()
                .environment(store)
        }
        .confirmationDialog(
            pending.map { "确认\($0.action.label)「\($0.site.title)」？" } ?? "",
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            titleVisibility: .visible,
            presenting: pending
        ) { item in
            Button(confirmButtonTitle(item.action), role: item.action == .stop ? .destructive : nil) {
                let target = item
                Task { _ = await store.perform(target.action, serverID: target.site.serverID, service: target.service) }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text(message(for: item))
        }
    }

    private var manageButton: some View {
        Button {
            showManager = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .glassCard(radius: 20, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("管理站点")
    }

    private var subtitle: String {
        let list = store.sites
        let states = list.map { state(for: $0) }
        let online = states.filter { $0 == .online }.count
        let maint = states.filter { $0 == .maintenance }.count
        let bad = states.filter { $0 == .error || $0 == .offline }.count
        return "共 \(list.count) 个站点 · 在线 \(online) · 维护 \(maint) · 异常 \(bad)"
    }

    private func state(for site: SiteDef) -> SiteState {
        guard let snap = store.snapshot(for: site.serverID) else { return .unknown }
        if !snap.online && snap.services.isEmpty { return .offline }
        guard let sid = site.primaryServiceID else {
            return snap.online ? .online : .offline
        }
        guard let svc = store.service(serverID: site.serverID, serviceID: sid) else {
            return snap.online ? .unknown : .offline
        }
        switch svc.svcStatus {
        case .running: return .online
        case .stopped: return .maintenance
        case .error, .degraded: return .error
        case .unknown: return .unknown
        }
    }

    private func confirmButtonTitle(_ action: ServiceAction) -> String {
        switch action {
        case .stop: return "确认停止"
        case .start: return "确认启动"
        case .restart: return "确认重启"
        }
    }

    private func message(for item: PendingSiteAction) -> String {
        switch item.action {
        case .stop:
            if item.site.primaryServiceID?.contains("catvo-blog") == true {
                return "将立即切换到维护页（503）并清理 CDN 缓存，访客会看到维护提示，直到再次启动。"
            }
            return "停止后该站点将不可访问（或显示维护页），直到再次手动启动。"
        case .restart:
            return "服务会短暂中断并重新启动，期间站点可能无法访问。"
        case .start:
            return "将重新启动站点服务。"
        }
    }
}

// MARK: - 站点卡片

private struct SiteCard: View {
    @Environment(AppStore.self) private var store
    let site: SiteDef
    let onAction: (ServiceAction, ServiceInfo) -> Void

    var body: some View {
        let state = siteState
        let primary = primaryService
        let busy = primary.map { store.isActing(serverID: site.serverID, serviceID: $0.id) } ?? false

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                header
                Spacer(minLength: 6)
                SiteStateBadge(state: state)
            }
            Text(site.note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !site.extraServiceIDs.isEmpty, !extraNames.isEmpty {
                Text("关联服务：\(extraNames.joined(separator: " · "))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 8) {
                if let svc = primary {
                    toggleButton(for: svc, busy: busy)
                    restartButton(for: svc, busy: busy)
                }
                Spacer(minLength: 4)
                openLink
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26, tint: state.color)
    }

    @ViewBuilder private var header: some View {
        let content = HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 42, height: 42)
                Image(systemName: site.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(site.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if site.route != nil {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(site.domain)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        if let route = site.route {
            NavigationLink(value: route) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var primaryService: ServiceInfo? {
        guard let sid = site.primaryServiceID else { return nil }
        return store.service(serverID: site.serverID, serviceID: sid)
    }

    private var extraNames: [String] {
        site.extraServiceIDs.compactMap { store.service(serverID: site.serverID, serviceID: $0)?.title }
    }

    private var siteState: SiteState {
        guard let snap = store.snapshot(for: site.serverID) else { return .unknown }
        if !snap.online && snap.services.isEmpty { return .offline }
        guard let sid = site.primaryServiceID else {
            return snap.online ? .online : .offline
        }
        guard let svc = store.service(serverID: site.serverID, serviceID: sid) else {
            return snap.online ? .unknown : .offline
        }
        switch svc.svcStatus {
        case .running: return .online
        case .stopped: return .maintenance
        case .error, .degraded: return .error
        case .unknown: return .unknown
        }
    }

    @ViewBuilder private func toggleButton(for svc: ServiceInfo, busy: Bool) -> some View {
        let isRunning = svc.svcStatus == .running
        let action: ServiceAction = isRunning ? .stop : .start
        let enabled = svc.canPerform(action) && !busy
        Button {
            onAction(action, svc)
        } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: action.icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(enabled ? (isRunning ? NDColor.orange : NDColor.green) : Color.secondary)
                }
                Text(isRunning ? "开启维护" : "恢复上线")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(enabled ? Color.primary : Color.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassCard(radius: 19, interactive: enabled)
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(isRunning ? "停止\(site.title)，开启维护页" : "启动\(site.title)，恢复上线")
    }

    @ViewBuilder private func restartButton(for svc: ServiceInfo, busy: Bool) -> some View {
        let enabled = svc.canPerform(.restart) && !busy
        Button {
            onAction(.restart, svc)
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(enabled ? Color.primary : Color.secondary)
                .frame(width: 36, height: 36)
                .glassCard(radius: 18, interactive: enabled)
                .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("重启\(site.title)")
    }

    private var openLink: some View {
        Link(destination: URL(string: site.urlString) ?? URL(string: "https://catvo.net/")!) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 12, weight: .semibold))
                Text("打开")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(NDColor.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开\(site.title)")
    }
}
