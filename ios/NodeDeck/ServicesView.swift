import SwiftUI

struct ServiceRow: View {
    let server: ServerConfig
    let service: ServiceInfo

    var body: some View {
        let svc = service
        let st = svc.svcStatus
        HStack(spacing: 10) {
            StatusDot(status: st, size: 9)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(svc.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if svc.protected {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(svc.name) · \(Fmt.kindLabel(svc.kind))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(st.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(st.color)
                if st == .running, let cpu = svc.cpu {
                    Text("CPU \(String(format: "%.2f%%", cpu))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if st == .running, let mem = svc.memMb {
                    Text("内存 \(Fmt.mb(mem))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if st == .running {
                    Text(Fmt.uptime(svc.uptimeSeconds))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(svc.detail.isEmpty ? svc.id : svc.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 110, alignment: .trailing)
                }
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 20, tint: st.color)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct ServiceGroup: Identifiable {
    let id: String
    let server: ServerConfig
    let services: [ServiceInfo]
}

struct ServicesView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var nodeFilter: String? = nil
    @State private var statusFilter: SvcStatus? = nil

    private let statusOptions: [SvcStatus] = [.running, .stopped, .error, .degraded]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                PageHeader(title: "服务", subtitle: subtitle, isRefreshing: store.isRefreshing) {
                    Task { await store.refreshAll() }
                }
                searchField
                chips
                if store.isDemoActive {
                    DemoBanner()
                }
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 100)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refreshAll() }
    }

    private var subtitle: String {
        let c = store.totalCounts
        if c.total == 0 { return "暂无服务数据" }
        return "共 \(c.total) 项 · 运行 \(c.running) · 停止 \(c.stopped) · 异常 \(c.error)"
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("搜索服务名称、标识或描述", text: $query)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .glassCard(radius: 20, tint: NDColor.accent)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "全部节点", isSelected: nodeFilter == nil) {
                    nodeFilter = nil
                }
                ForEach(store.activeServers) { s in
                    FilterChip(title: s.name, dotColor: NDColor.accent, isSelected: nodeFilter == s.id) {
                        nodeFilter = s.id
                    }
                }
                Rectangle()
                    .fill(Color.primary.opacity(0.15))
                    .frame(width: 1, height: 18)
                    .padding(.horizontal, 2)
                FilterChip(title: "全部状态", isSelected: statusFilter == nil) {
                    statusFilter = nil
                }
                ForEach(statusOptions, id: \.rawValue) { st in
                    FilterChip(title: st.shortLabel, dotColor: st.color, isSelected: statusFilter == st) {
                        statusFilter = st
                    }
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var groups: [ServiceGroup] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result: [ServiceGroup] = []
        for snap in store.orderedSnapshots {
            if let nf = nodeFilter, snap.server.id != nf { continue }
            let matched = snap.services.filter { svc in
                if let sf = statusFilter, svc.svcStatus != sf { return false }
                if q.isEmpty { return true }
                let haystack = [svc.title, svc.name, svc.desc, svc.id, svc.kind, svc.detail].joined(separator: " ").lowercased()
                return haystack.contains(q)
            }
            if !matched.isEmpty {
                result.append(ServiceGroup(id: snap.server.id, server: snap.server, services: matched))
            }
        }
        return result
    }

    @ViewBuilder private var content: some View {
        let list = groups
        if list.isEmpty {
            EmptyStateCard(
                icon: "magnifyingglass",
                title: "没有匹配的服务",
                message: store.allServices.isEmpty ? "等待节点返回服务列表，或前往「设置」检查节点配置。" : "试试更换关键词，或清除筛选条件。"
            )
        } else {
            // 懒加载：只为可见行创建玻璃卡片与上下文菜单，长列表滚动不再一次性渲染全部
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(list) { group in
                    HStack(spacing: 6) {
                        Text(group.server.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("\(group.services.count) 项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if store.snapshot(for: group.server.id)?.online == true {
                            Text("在线")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(NDColor.green)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
                    ForEach(group.services) { svc in
                        NavigationLink(value: Route.service(serverID: group.server.id, serviceID: svc.id)) {
                            ServiceRow(server: group.server, service: svc)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: svc, server: group.server) }
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder private func menu(for svc: ServiceInfo, server: ServerConfig) -> some View {
        ForEach(ServiceAction.allCases) { action in
            Button {
                Task { _ = await store.perform(action, serverID: server.id, service: svc) }
            } label: {
                Label(action.label, systemImage: action.icon)
            }
            .disabled(!svc.canPerform(action) || store.isActing(serverID: server.id, serviceID: svc.id))
        }
    }
}
