import SwiftUI
import UIKit

struct ServiceDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let serverID: String
    let serviceID: String

    @State private var confirmAction: ServiceAction?
    @State private var pendingAction: ServiceAction?
    @State private var logsText: String?
    @State private var logsError: String?
    @State private var logsLoading = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                topBar
                if let svc = store.service(serverID: serverID, serviceID: serviceID) {
                    detail(svc)
                } else {
                    EmptyStateCard(
                        icon: "questionmark.folder",
                        title: "服务不存在",
                        message: "该服务可能已被移除，或节点尚未返回数据。请返回列表后下拉刷新。"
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
        .task(id: serviceID) { await loadLogs() }
        .confirmationDialog(
            confirmTitle,
            isPresented: Binding(
                get: { confirmAction != nil },
                set: { if !$0 { confirmAction = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmAction
        ) { action in
            Button(action == .stop ? "确认停止" : "确认重启", role: action == .stop ? .destructive : nil) {
                if let current = store.service(serverID: serverID, serviceID: serviceID) {
                    run(action, service: current)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { action in
            Text(action == .stop
                 ? "停止后该服务将不可用，直到再次手动启动。"
                 : "服务会短暂中断并重新启动，期间可能无法访问。")
        }
    }

    // MARK: - 顶部栏

    private var topBar: some View {
        DetailTopBar(
            title: store.service(serverID: serverID, serviceID: serviceID)?.title ?? "服务详情",
            subtitle: "\(store.server(serverID)?.name ?? "节点") · 服务详情",
            onBack: { dismiss() }
        ) {
            if let svc = store.service(serverID: serverID, serviceID: serviceID) {
                StatusBadge(status: svc.svcStatus)
            }
        }
    }

    private var confirmTitle: String {
        "确认\(confirmAction?.label ?? "操作")「\(store.service(serverID: serverID, serviceID: serviceID)?.title ?? "")」？"
    }

    // MARK: - 主内容

    @ViewBuilder
    private func detail(_ svc: ServiceInfo) -> some View {
        let serverName = store.server(serverID)?.name ?? "节点"
        let st = svc.svcStatus
        let busy = pendingAction != nil || store.isActing(serverID: serverID, serviceID: svc.id)

        // 1. 状态卡
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(st.color.opacity(0.16))
                        .frame(width: 46, height: 46)
                    Image(systemName: st.icon)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(st.color)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(svc.title)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(svc.name)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
            if !svc.desc.isEmpty {
                Text(svc.desc)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Image(systemName: "circle.fill")
                    .font(.system(size: 6))
                    .foregroundStyle(st.color)
                Text(svc.detail.isEmpty ? st.label : svc.detail)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(st.color)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 30, tint: st.color)

        // 2. 操作区
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ForEach(ServiceAction.allCases) { action in
                    GlassActionButton(
                        action: action,
                        isBusy: pendingAction == action && busy,
                        disabled: !svc.canPerform(action) || busy
                    ) {
                        if action == .stop || action == .restart {
                            confirmAction = action
                        } else {
                            run(action, service: svc)
                        }
                    }
                }
            }
            if svc.protected {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NDColor.orange)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("受保护服务")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("为避免断开远程访问，NodeDeck 禁止在 App 内启停该服务（它承载着当前的管理通道）。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(NDColor.orange.opacity(0.12))
                }
            } else {
                Text("停止与重启需要二次确认；指令会通过 HTTPS 立即下发到\(serverName)，随后自动刷新状态。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26, tint: NDColor.accent)

        // 3. 资源
        if svc.cpu != nil || svc.memMb != nil {
            SectionHeader(title: "资源占用", subtitle: "最近一次采样")
            VStack(spacing: 12) {
                if let cpu = svc.cpu {
                    MetricBar(
                        label: "CPU",
                        value: min(100, max(0, cpu)),
                        detail: "单次采样",
                        tint: NDColor.accent,
                        valueText: String(format: "%.2f%%", cpu)
                    )
                }
                if let mem = svc.memMb {
                    if let pct = svc.memPercent {
                        MetricBar(
                            label: "内存",
                            value: pct,
                            detail: "\(Fmt.mb(mem)) / \(Fmt.mb(svc.memLimitMb))",
                            tint: NDColor.cyan
                        )
                    } else {
                        HStack {
                            Text("内存占用")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(Fmt.mb(mem))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 24, tint: NDColor.cyan)
        }

        // 4. 详细信息
        SectionHeader(title: "详细信息")
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                InfoTile(label: "类型", value: Fmt.kindLabel(svc.kind), icon: "shippingbox")
                InfoTile(label: "状态", value: svc.detail.isEmpty ? st.label : svc.detail, icon: "waveform.path.ecg")
                InfoTile(label: "PID", value: svc.pid.map { "\($0)" } ?? "—", icon: "number", mono: true)
                InfoTile(label: "已运行", value: Fmt.uptime(svc.uptimeSeconds), icon: "clock")
                InfoTile(label: "重启次数", value: svc.restarts.map { "\($0) 次" } ?? "—", icon: "arrow.clockwise")
                InfoTile(label: "健康检查", value: svc.health ?? "—", icon: "heart.text.square")
            }
            VStack(alignment: .leading, spacing: 10) {
                InfoRow(label: "服务标识", value: svc.id, mono: true)
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.6)
                InfoRow(label: "镜像", value: svc.image.isEmpty ? "—" : svc.image, mono: true)
                if !svc.ports.isEmpty {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.6)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("端口映射")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        FlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(svc.ports, id: \.self) { port in
                                Text(port)
                                    .font(.system(.caption, design: .monospaced).weight(.medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background {
                                        Capsule()
                                            .fill(NDColor.accent.opacity(0.14))
                                            .overlay { Capsule().strokeBorder(NDColor.accent.opacity(0.28), lineWidth: 0.5) }
                                    }
                            }
                        }
                    }
                }
                if let server = store.server(serverID) {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.6)
                    InfoRow(label: "所在节点", value: "\(server.name) · \(server.region)")
                }
            }
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26)

        // 5. 日志
        SectionHeader(title: "最近日志")
        logsCard(svc)
    }

    // MARK: - 日志卡片

    private func logsCard(_ svc: ServiceInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NDColor.cyan)
                Text("\(Fmt.kindLabel(svc.kind)) · 最近 160 行")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if logsLoading {
                    ProgressView().controlSize(.mini)
                }
                Spacer(minLength: 4)
                if logsText != nil {
                    smallButton("复制", icon: "doc.on.doc") {
                        UIPasteboard.general.string = logsText ?? ""
                        store.showToast("日志已复制到剪贴板", isError: false)
                    }
                }
                smallButton("刷新", icon: "arrow.clockwise") {
                    Task { await loadLogs() }
                }
            }
            if let err = logsError {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(NDColor.red)
                            .padding(.top, 1)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    smallButton("重试", icon: "arrow.clockwise") {
                        Task { await loadLogs() }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(NDColor.red.opacity(0.10))
                }
            } else if let text = logsText {
                ScrollView([.vertical]) {
                    Text(text)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color(red: 0.82, green: 0.94, blue: 0.90))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(maxHeight: 320)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(red: 0.035, green: 0.055, blue: 0.095).opacity(0.94))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
                        }
                }
            } else if logsLoading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在读取日志…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
            } else {
                Button {
                    Task { await loadLogs() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.doc")
                        Text("加载日志")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26, tint: NDColor.cyan)
    }

    private func smallButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .overlay { Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6) }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 动作与日志加载

    private func run(_ action: ServiceAction, service: ServiceInfo) {
        guard pendingAction == nil else { return }
        pendingAction = action
        Task {
            _ = await store.perform(action, serverID: serverID, service: service)
            pendingAction = nil
        }
    }

    private func loadLogs() async {
        guard !logsLoading else { return }
        logsLoading = true
        logsError = nil
        // 详情页可能在首帧刷新完成前就打开：短暂等待服务数据就绪
        var target: ServiceInfo?
        for _ in 0..<24 {
            target = store.service(serverID: serverID, serviceID: serviceID)
            if target != nil { break }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        guard let svc = target else {
            logsLoading = false
            return
        }
        let result = await store.fetchLogs(serverID: serverID, service: svc, lines: 160)
        switch result {
        case .success(let text):
            logsText = text
            logsError = nil
        case .failure(let err):
            logsError = err.errorDescription ?? "日志加载失败"
        }
        logsLoading = false
    }
}
