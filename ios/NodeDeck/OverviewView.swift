import SwiftUI

struct OverviewView: View {
    @Environment(AppStore.self) private var store

    private let columns = [GridItem(.adaptive(minimum: 310), spacing: 14, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                PageHeader(title: "总览", subtitle: subtitle, isRefreshing: store.isRefreshing) {
                    Task { await store.refreshAll() }
                }
                if store.isDemoActive {
                    DemoBanner()
                }
                SummaryCard()
                SectionHeader(title: "节点", subtitle: nodeSubtitle)
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(store.orderedSnapshots, id: \.server.id) { snap in
                        NavigationLink(value: Route.node(serverID: snap.server.id)) {
                            NodeCard(snapshot: snap)
                        }
                        .buttonStyle(.plain)
                    }
                }
                AttentionSection()
                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refreshAll() }
    }

    private var subtitle: String {
        if let d = store.lastUpdated {
            return "最后同步 \(Fmt.clock(d)) · \(Fmt.ago(d))"
        }
        return "正在连接节点…"
    }

    private var nodeSubtitle: String {
        "\(store.onlineNodes)/\(store.activeServers.count) 台在线"
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.caption2)
            Text(store.autoRefresh ? "每 \(Int(store.refreshInterval)) 秒自动刷新" : "自动刷新已关闭")
                .font(.caption2)
            Spacer(minLength: 6)
            Text("NodeDeck")
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}

// MARK: - 汇总卡

private struct SummaryCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let counts = store.totalCounts
        let total = max(counts.total, 1)
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                RingGauge(
                    value: Double(counts.running) / Double(total),
                    tint: counts.error > 0 ? NDColor.orange : NDColor.green,
                    size: 104,
                    lineWidth: 10,
                    title: "\(counts.running)/\(total)",
                    caption: "运行中"
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text("服务总览")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(headline(counts: counts))
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text("节点 \(store.onlineNodes)/\(store.activeServers.count) 在线 · 更新于 \(Fmt.ago(store.lastUpdated))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.primary.opacity(0.0), Color.primary.opacity(0.12), Color.primary.opacity(0.0)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.8)
            HStack(spacing: 8) {
                summaryPill(color: NDColor.green, label: "运行", value: counts.running)
                summaryPill(color: NDColor.gray, label: "停止", value: counts.stopped)
                summaryPill(color: NDColor.red, label: "异常", value: counts.error)
                summaryPill(color: NDColor.orange, label: "降级", value: counts.degraded)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 30, tint: NDColor.accent)
    }

    private func headline(counts: NodeCounts) -> String {
        if counts.total == 0 { return "等待节点数据" }
        if counts.error > 0 { return "有 \(counts.error) 项服务异常" }
        if counts.stopped > 0 { return "\(counts.stopped) 项服务已停止" }
        if counts.degraded > 0 { return "\(counts.degraded) 项服务降级运行" }
        return "全部服务运行正常"
    }

    private func summaryPill(color: Color, label: String, value: Int) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text("\(value)")
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(value > 0 ? color.opacity(0.10) : Color.primary.opacity(0.045))
        }
    }
}

// MARK: - 节点卡片

private struct NodeCard: View {
    let snapshot: NodeSnapshot

    var body: some View {
        let snap = snapshot
        let tint: Color = snap.isDemo ? NDColor.violet : (snap.online ? NDColor.accent : NDColor.red)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.85), tint.opacity(0.45)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                    Image(systemName: "server.rack")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.server.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(snap.server.region) · \(snap.server.displayHost)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                OnlinePill(online: snap.online, isDemo: snap.isDemo)
            }

            if let ov = snap.overview {
                countsRow(ov.counts)
                VStack(spacing: 9) {
                    MetricBar(
                        label: "CPU",
                        value: ov.cpuPercent,
                        detail: "\(Fmt.oneDecimal(ov.cpuPercent))% · \(ov.cpuCores) 核",
                        tint: NDColor.accent
                    )
                    MetricBar(
                        label: "内存",
                        value: ov.memPercent,
                        detail: "\(Fmt.mb(ov.memUsedMb)) / \(Fmt.mb(ov.memTotalMb))",
                        tint: NDColor.cyan
                    )
                    MetricBar(
                        label: "磁盘",
                        value: ov.diskPercent,
                        detail: "\(Fmt.gb(ov.diskUsedGb)) / \(Fmt.gb(ov.diskTotalGb))",
                        tint: ov.diskPercent > 85 ? NDColor.red : NDColor.violet
                    )
                }
                if snap.isStale {
                    offlineStrip(text: "连接中断 · 显示的是 \(Fmt.ago(snap.updatedAt)) 的缓存数据")
                }
                HStack(spacing: 6) {
                    Text("负载 \(Fmt.load(ov.load))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let latency = snap.latencyMs, snap.online, !snap.isDemo {
                        Text("\(latency) ms")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text("运行 \(Fmt.uptime(ov.uptimeSeconds))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else if let err = snap.errorText {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NDColor.red)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("无法连接节点")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(NDColor.red.opacity(0.10))
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在连接节点…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 28, tint: tint)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func countsRow(_ c: NodeCounts) -> some View {
        HStack(spacing: 6) {
            MiniCount(color: NDColor.green, label: "运行", value: c.running)
            MiniCount(color: NDColor.gray, label: "停止", value: c.stopped)
            MiniCount(color: NDColor.red, label: "异常", value: c.error)
            if c.degraded > 0 {
                MiniCount(color: NDColor.orange, label: "降级", value: c.degraded)
            }
            Spacer(minLength: 0)
            Text("共 \(c.total) 项")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func offlineStrip(text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption2)
            Text(text)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(NDColor.red)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(NDColor.red.opacity(0.12))
        }
    }
}

// MARK: - 需要关注

private struct AttentionItem: Identifiable {
    let id: String
    let route: Route
    let status: SvcStatus
    let title: String
    let detail: String
}

private struct AttentionSection: View {
    @Environment(AppStore.self) private var store

    private var items: [AttentionItem] {
        var out: [AttentionItem] = []
        for snap in store.orderedSnapshots {
            for svc in snap.services where svc.svcStatus != .running {
                out.append(
                    AttentionItem(
                        id: "\(snap.server.id)|\(svc.id)",
                        route: .service(serverID: snap.server.id, serviceID: svc.id),
                        status: svc.svcStatus,
                        title: svc.title,
                        detail: "\(snap.server.name) · \(svc.detail.isEmpty ? svc.name : svc.detail)"
                    )
                )
            }
            if !snap.online && !snap.isDemo && snap.overview == nil {
                out.append(
                    AttentionItem(
                        id: "\(snap.server.id)|offline",
                        route: .node(serverID: snap.server.id),
                        status: .error,
                        title: "\(snap.server.name) 离线",
                        detail: snap.errorText ?? "无法连接节点"
                    )
                )
            }
        }
        return out
    }

    var body: some View {
        let list = items
        VStack(spacing: 10) {
            SectionHeader(title: "需要关注", subtitle: list.isEmpty ? nil : "\(list.count) 项")
            if list.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(NDColor.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("一切正常")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("所有已接入节点的服务均在运行中。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: 22, tint: NDColor.green)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.prefix(6).enumerated()), id: \.element.id) { index, item in
                        NavigationLink(value: item.route) {
                            HStack(spacing: 10) {
                                StatusDot(status: item.status, size: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(item.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text(item.status.shortLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(item.status.color)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 11)
                            .padding(.horizontal, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < min(list.count, 6) - 1 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.08))
                                .frame(height: 0.6)
                                .padding(.leading, 36)
                                .padding(.trailing, 14)
                        }
                    }
                }
                .glassCard(radius: 22)
            }
        }
    }
}
