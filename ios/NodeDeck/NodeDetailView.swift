import SwiftUI

struct NodeDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let serverID: String

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                topBar
                if let snap = store.snapshot(for: serverID) {
                    content(snap)
                } else {
                    EmptyStateCard(
                        icon: "server.rack",
                        title: "节点不可用",
                        message: "该节点已被停用或从配置中移除，请返回后刷新。"
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await store.refreshAll() }
    }

    private var topBar: some View {
        let server = store.server(serverID) ?? store.snapshot(for: serverID)?.server
        return DetailTopBar(
            title: server?.name ?? "节点",
            subtitle: server?.region ?? "",
            onBack: { dismiss() }
        ) {
            RefreshButton(isRefreshing: store.isRefreshing) {
                Task { await store.refreshAll() }
            }
        }
    }

    @ViewBuilder
    private func content(_ snap: NodeSnapshot) -> some View {
        let tint: Color = snap.isDemo ? NDColor.violet : (snap.online ? NDColor.accent : NDColor.red)

        // 1. 节点状态卡
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snap.server.name)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                    Text(snap.server.region)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(snap.server.displayHost)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 6) {
                    OnlinePill(online: snap.online, isDemo: snap.isDemo)
                    if let latency = snap.latencyMs, snap.online, !snap.isDemo {
                        Text("延迟 \(latency) ms")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let ov = snap.overview {
                if snap.isStale {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("连接中断：显示的是 \(Fmt.ago(snap.updatedAt)) 的缓存数据（\(snap.errorText ?? "网络错误")）")
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .font(.caption)
                    .foregroundStyle(NDColor.red)
                    .padding(10)
                    .background {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(NDColor.red.opacity(0.12))
                    }
                }

                HStack(spacing: 16) {
                    RingGauge(
                        value: ov.cpuPercent / 100.0,
                        tint: NDColor.accent,
                        size: 104,
                        lineWidth: 10,
                        title: Fmt.percent(ov.cpuPercent),
                        caption: "CPU · \(ov.cpuCores) 核"
                    )
                    VStack(spacing: 10) {
                        MetricBar(
                            label: "内存",
                            value: ov.memPercent,
                            detail: "\(Fmt.mb(ov.memUsedMb)) / \(Fmt.mb(ov.memTotalMb))",
                            tint: NDColor.cyan
                        )
                        MetricBar(
                            label: "交换分区",
                            value: ov.swapTotalMb > 0 ? ov.swapUsedMb / ov.swapTotalMb * 100 : 0,
                            detail: "\(Fmt.mb(ov.swapUsedMb)) / \(Fmt.mb(ov.swapTotalMb))",
                            tint: NDColor.violet
                        )
                        MetricBar(
                            label: "磁盘",
                            value: ov.diskPercent,
                            detail: "\(Fmt.gb(ov.diskUsedGb)) / \(Fmt.gb(ov.diskTotalGb))",
                            tint: ov.diskPercent > 85 ? NDColor.red : NDColor.pink
                        )
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    InfoTile(label: "平均负载", value: Fmt.load(ov.load), icon: "waveform.path.ecg")
                    InfoTile(label: "运行时长", value: Fmt.uptime(ov.uptimeSeconds), icon: "clock")
                    InfoTile(label: "系统", value: "\(ov.os) · \(ov.arch)", icon: "desktopcomputer")
                    InfoTile(label: "内核", value: ov.kernel, icon: "cpu", mono: true)
                    InfoTile(label: "主机名", value: ov.hostname, icon: "network")
                    InfoTile(label: "IP 地址", value: ov.ip.isEmpty ? (snap.server.baseURL.isEmpty ? "—" : snap.server.displayHost) : ov.ip, icon: "globe", mono: true)
                    InfoTile(label: "Agent 版本", value: "v\(ov.agentVersion)", icon: "shippingbox")
                    InfoTile(label: "最后同步", value: snap.updatedAt.map { Fmt.clock($0) } ?? "—", icon: "arrow.triangle.2.circlepath")
                }
            } else if let err = snap.errorText {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(NDColor.red)
                        Text("无法连接节点")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("请检查节点地址与访问令牌是否正确，或确认服务器上的 NodeDeck Agent 正在运行。可在「设置」中测试连接。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(NDColor.red.opacity(0.10))
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在连接节点…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 30, tint: tint)

        // 2. 服务列表
        let services = snap.services
        SectionHeader(title: "服务", subtitle: services.isEmpty ? nil : "\(services.count) 项")
        if services.isEmpty && snap.overview == nil && snap.errorText != nil {
            EmptyStateCard(icon: "antenna.radiowaves.left.and.right.slash", title: "暂无服务数据", message: "节点恢复连接后将自动加载服务列表。")
        } else if services.isEmpty {
            EmptyStateCard(icon: "shippingbox", title: "正在加载服务", message: "稍候片刻，或下拉刷新。")
        } else {
            // 懒加载服务行：避免一次性为全部服务生成玻璃材质
            LazyVStack(spacing: 12) {
                ForEach(services) { svc in
                    NavigationLink(value: Route.service(serverID: snap.server.id, serviceID: svc.id)) {
                        ServiceRow(server: snap.server, service: svc)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        // 3. 采集错误
        if let ov = snap.overview, !ov.errors.isEmpty {
            SectionHeader(title: "采集告警", subtitle: "\(ov.errors.count) 条")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(ov.errors.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(NDColor.orange)
                            .padding(.top, 1)
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 20, tint: NDColor.orange)
        }
    }
}
