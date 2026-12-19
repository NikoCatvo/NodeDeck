import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var showResetConfirm = false

    private let intervals: [Double] = [2, 5, 10, 15, 30]

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(spacing: 14) {
                PageHeader(title: "设置", subtitle: "节点接入 · 刷新策略 · 外观", isRefreshing: store.isRefreshing) {
                    Task { await store.refreshAll() }
                }
                if store.isDemoActive {
                    DemoBanner()
                }
                SectionHeader(title: "节点接入", subtitle: "修改后点击「保存并刷新」生效")
                ForEach($store.servers) { $server in
                    ServerEditorCard(server: $server)
                }
                SectionHeader(title: "刷新")
                refreshCard(store: store)
                SectionHeader(title: "外观")
                appearanceCard(store: store)
                SectionHeader(title: "演示")
                demoCard(store: store)
                SectionHeader(title: "关于")
                aboutCard(store: store)
                Text("NodeDeck · 自托管节点管理面板 · 通过 HTTPS 直连各节点 Agent，不经过第三方服务器")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.refreshAll() }
        .confirmationDialog("重置节点配置？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重置为预置值", role: .destructive) {
                store.resetServersToDefault()
                store.showToast("已恢复默认节点配置", isError: false)
                Task { await store.refreshAll() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将丢弃你填写并保存的节点地址、令牌与启停状态，恢复为安装时的预置配置。")
        }
    }

    // MARK: - 刷新设置

    private func refreshCard(store: AppStore) -> some View {
        VStack(spacing: 12) {
            Toggle(isOn: Binding(
                get: { store.autoRefresh },
                set: { newValue in
                    store.autoRefresh = newValue
                    store.persistSettings()
                    if newValue {
                        store.startPolling()
                    } else {
                        store.stopPolling()
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动刷新")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("定时轮询各节点的最新状态与指标")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(NDColor.accent)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.6)

            VStack(alignment: .leading, spacing: 8) {
                Text("刷新间隔")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    ForEach(intervals, id: \.self) { sec in
                        let active = abs(store.refreshInterval - sec) < 0.01
                        Button {
                            store.refreshInterval = sec
                            store.persistSettings()
                        } label: {
                            Text("\(Int(sec)) 秒")
                                .font(.footnote.weight(active ? .bold : .regular))
                                .foregroundStyle(active ? Color.primary : Color.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background {
                                    Capsule()
                                        .fill(active ? NDColor.accent.opacity(0.24) : Color.primary.opacity(0.055))
                                        .overlay {
                                            Capsule()
                                                .strokeBorder(active ? NDColor.accent.opacity(0.50) : Color.clear, lineWidth: 0.8)
                                        }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("最近同步：\(store.lastUpdated.map { Fmt.clock($0) } ?? "尚未同步") · \(store.isRefreshing ? "正在刷新" : "空闲")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard(radius: 26, tint: NDColor.accent)
    }

    // MARK: - 外观

    private func appearanceCard(store: AppStore) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("应用外观")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Picker("应用外观", selection: Binding(
                get: { store.appearance },
                set: { newValue in
                    store.appearance = newValue
                    store.persistSettings()
                }
            )) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text("「跟随系统」会随 iOS 深色模式自动切换；玻璃材质在浅色与深色下分别调整了高光、描边与投影。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26, tint: NDColor.violet)
    }

    // MARK: - 演示模式

    private func demoCard(store: AppStore) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { store.forceDemo },
                set: { newValue in
                    store.forceDemo = newValue
                    store.persistSettings()
                    store.showToast(newValue ? "已开启演示模式" : "已关闭演示模式", isError: false)
                    Task { await store.refreshAll() }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("强制演示模式")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("不访问服务器，使用内置示例数据展示界面")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(NDColor.accent)
            Text("未填写接口地址或访问令牌的节点会自动以演示模式呈现；已接入的真实节点不受开关影响。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26, tint: NDColor.violet)
    }

    // MARK: - 关于

    private func aboutCard(store: AppStore) -> some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        var rows: [(String, String)] = [
            ("应用版本", "v\(version) (\(build))"),
            ("已启用节点", "\(store.activeServers.count) 台"),
        ]
        for snap in store.orderedSnapshots {
            if let ov = snap.overview {
                rows.append(("\(snap.server.name) Agent", snap.isDemo ? "演示数据" : "v\(ov.agentVersion)"))
            } else {
                rows.append(("\(snap.server.name) Agent", "未连接"))
            }
        }
        rows.append(("视觉材质", "Liquid Glass（iOS 26 原生玻璃，旧系统毛玻璃回退）"))

        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack {
                    Text(row.0)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(row.1)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.trailing)
                }
                if index < rows.count - 1 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 0.6)
                }
            }
            Button {
                showResetConfirm = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold))
                    Text("重置节点配置为预置值")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundStyle(NDColor.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(NDColor.red.opacity(0.10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(NDColor.red.opacity(0.22), lineWidth: 0.6)
                        }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26)
    }
}

// MARK: - 节点配置编辑卡

private struct ServerEditorCard: View {
    @Binding var server: ServerConfig
    @Environment(AppStore.self) private var store

    @State private var testing = false
    @State private var revealToken = false
    @State private var testResult: (ok: Bool, message: String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.name.isEmpty ? "未命名节点" : server.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("节点标识 \(server.id) · \(server.displayHost)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                OnlinePill(
                    online: store.snapshot(for: server.id)?.online ?? false,
                    isDemo: store.snapshot(for: server.id)?.isDemo ?? false
                )
                Toggle("", isOn: $server.enabled)
                    .labelsHidden()
                    .tint(NDColor.accent)
            }

            field("显示名称", text: $server.name, placeholder: "例如：东京机")
            field("区域描述", text: $server.region, placeholder: "例如：东京 · DMIT")
            field("接口地址（Base URL）", text: $server.baseURL, placeholder: "https://example.com/<slug>", keyboard: .URL, mono: true)
            tokenField

            HStack(spacing: 8) {
                Button {
                    testConnection()
                } label: {
                    HStack(spacing: 5) {
                        if testing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text("测试连接")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .glassCard(radius: 22, tint: NDColor.cyan, interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(testing)

                Button {
                    save()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("保存并刷新")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [NDColor.accent, NDColor.violet],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay {
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                            }
                            .shadow(color: NDColor.accent.opacity(0.40), radius: 10, x: 0, y: 5)
                    }
                }
                .buttonStyle(.plain)
            }

            if let result = testResult {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.caption)
                        .foregroundStyle(result.ok ? NDColor.green : NDColor.red)
                        .padding(.top, 1)
                    Text(result.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill((result.ok ? NDColor.green : NDColor.red).opacity(0.10))
                }
            }

            Text("接口地址与访问令牌由服务器端 Agent 的配置文件提供，例如 https://up.catvo.net/__nd_xxxxxxxx/。关闭开关可暂时隐藏该节点。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassCard(radius: 26, tint: NDColor.accent)
    }

    @ViewBuilder
    private func field(_ label: String, text: Binding<String>, placeholder: String, keyboard: UIKeyboardType = .default, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .font(mono ? .system(.footnote, design: .monospaced) : .subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .overlay {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                        }
                }
        }
    }

    private var tokenField: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("访问令牌（X-ND-Token）")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Group {
                    if revealToken {
                        TextField("48 位十六进制令牌", text: $server.token)
                    } else {
                        SecureField("48 位十六进制令牌", text: $server.token)
                    }
                }
                .font(.system(.footnote, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(.primary)

                Button {
                    revealToken.toggle()
                } label: {
                    Image(systemName: revealToken ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealToken ? "隐藏令牌" : "显示令牌")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                    }
            }
        }
    }

    private func testConnection() {
        guard !testing else { return }
        testing = true
        testResult = nil
        let target = server
        Task {
            let r = await store.testConnection(target)
            testResult = (r.ok, r.message)
            testing = false
        }
    }

    private func save() {
        var cfg = server
        cfg.name = cfg.name.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.region = cfg.region.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.baseURL = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.token = cfg.token.trimmingCharacters(in: .whitespacesAndNewlines)
        server = cfg
        store.updateServer(cfg)
        testResult = nil
        store.showToast("已保存「\(cfg.name.isEmpty ? cfg.id : cfg.name)」配置，正在刷新", isError: false)
        Task { await store.refreshAll() }
    }
}
