import SwiftUI
import UIKit

// MARK: - 站点管理（新增 / 编辑 / 删除 / 排序，保存为本机自定义清单）

struct SiteManagerView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: [SiteDef] = []
    @State private var loaded = false
    @State private var editing: EditorTarget?
    @State private var confirmReset = false

    private struct EditorTarget: Identifiable {
        let id = UUID()
        let site: SiteDef
        let isNew: Bool
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if draft.isEmpty {
                        Text("暂无站点，点下方「新增站点」或恢复服务器配置。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(draft) { site in
                        Button {
                            editing = EditorTarget(site: site, isNew: false)
                        } label: {
                            row(site)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        draft.remove(atOffsets: offsets)
                        store.saveCustomSites(draft)
                    }
                    .onMove { from, to in
                        draft.move(fromOffsets: from, toOffset: to)
                        store.saveCustomSites(draft)
                    }
                } header: {
                    Text("站点（\(draft.count)）")
                } footer: {
                    Text(store.sitesSourceNote + "。点按编辑、左滑删除、右上角「编辑」可拖动排序；任一修改都会保存为本机自定义清单。")
                }

                Section {
                    Button {
                        let first = store.activeServers.first?.id ?? "tokyo"
                        let base = SiteDef(id: newID(), title: "", serverID: first)
                        editing = EditorTarget(site: base, isNew: true)
                    } label: {
                        Label("新增站点", systemImage: "plus.circle.fill")
                    }
                    if store.customSites != nil {
                        Button(role: .destructive) {
                            confirmReset = true
                        } label: {
                            Label("恢复为服务器配置", systemImage: "arrow.uturn.backward.circle")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("站点管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(item: $editing) { target in
                SiteEditorView(site: target.site, isNew: target.isNew) { saved in
                    apply(saved, isNew: target.isNew)
                }
                .environment(store)
            }
            .confirmationDialog("恢复为服务器配置？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("恢复并丢弃自定义", role: .destructive) {
                    store.resetSitesToServer()
                    draft = store.sites
                    store.showToast("已恢复为服务器配置", isError: false)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将丢弃你在 App 内新增或修改的站点清单，重新使用 Agent 下发的 sites 配置（无配置时回退内置清单）。")
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                draft = store.sites
            }
            .onChange(of: store.sites) { _, newValue in
                // 跟随服务器配置时，远端清单变化后同步刷新草稿
                if store.customSites == nil {
                    draft = newValue
                }
            }
        }
    }

    private func apply(_ site: SiteDef, isNew: Bool) {
        if let idx = draft.firstIndex(where: { $0.id == site.id }) {
            draft[idx] = site
        } else {
            draft.append(site)
        }
        store.saveCustomSites(draft)
        store.showToast(isNew ? "已新增站点「\(site.title)」" : "已更新站点「\(site.title)」", isError: false)
    }

    private func newID() -> String {
        "site-" + UUID().uuidString.prefix(8).lowercased()
    }

    private func row(_ site: SiteDef) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 32, height: 32)
                Image(systemName: site.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(site.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(store.server(site.serverID)?.name ?? site.serverID) · \(site.primaryServiceID ?? "只读展示")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - 站点编辑

private struct SiteEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool
    let onSave: (SiteDef) -> Void

    @State private var siteID: String
    @State private var title: String
    @State private var domain: String
    @State private var urlString: String
    @State private var icon: String
    @State private var serverID: String
    @State private var primary: String
    @State private var extra: Set<String>
    @State private var note: String
    @State private var showExtras = false

    init(site: SiteDef, isNew: Bool, onSave: @escaping (SiteDef) -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        _siteID = State(initialValue: site.id)
        _title = State(initialValue: isNew ? "" : site.title)
        _domain = State(initialValue: site.domain)
        _urlString = State(initialValue: site.urlString)
        _icon = State(initialValue: site.icon)
        _serverID = State(initialValue: site.serverID)
        _primary = State(initialValue: site.primaryServiceID ?? "")
        _extra = State(initialValue: Set(site.extraServiceIDs))
        _note = State(initialValue: site.note)
    }

    private var nodeServices: [ServiceInfo] { store.services(for: serverID) }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var iconPreview: String {
        let trimmed = icon.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "globe" : trimmed
    }

    private struct ServiceOption: Identifiable {
        let id: String
        let label: String
    }

    private var primaryOptions: [ServiceOption] {
        var list = nodeServices.map { ServiceOption(id: $0.id, label: "\($0.title) · \($0.id)") }
        let current = primary
        if !current.isEmpty && !list.contains(where: { $0.id == current }) {
            list.insert(ServiceOption(id: current, label: "\(current)（当前值）"), at: 0)
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    basicsCard
                    controlCard
                    extrasCard
                    saveButton
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(isNew ? "新增站点" : "编辑站点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onChange(of: serverID) { _, newValue in
                let ids = Set(store.services(for: newValue).map { $0.id })
                guard !ids.isEmpty else { return }
                if !primary.isEmpty && !ids.contains(primary) { primary = "" }
                extra = extra.intersection(ids)
            }
        }
    }

    // MARK: 基本信息

    private var basicsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("标题", text: $title, placeholder: "例如：博客 / API 中转站")
            field("域名 / 副标题", text: $domain, placeholder: "例如：catvo.net", mono: true)
            field("打开链接", text: $urlString, placeholder: "https://example.com/", keyboard: .URL, mono: true)
            HStack(alignment: .bottom, spacing: 10) {
                field("图标（SF Symbol 名称）", text: $icon, placeholder: "globe", mono: true)
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 42, height: 42)
                    Image(systemName: iconPreview)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.bottom, 2)
            }
            field("备注", text: $note, placeholder: "卡片底部说明文字")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26)
    }

    // MARK: 节点与服务

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("所属节点")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker("所属节点", selection: $serverID) {
                    ForEach(store.activeServers) { s in
                        Text(s.name).tag(s.id)
                    }
                }
                .pickerStyle(.segmented)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.6)

            VStack(alignment: .leading, spacing: 4) {
                Text("主控服务")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker("主控服务", selection: $primary) {
                    Text("无（只读展示）").tag("")
                    ForEach(primaryOptions) { opt in
                        Text(opt.label).tag(opt.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(NDColor.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("主控服务决定站点状态与「开启维护 / 恢复上线」按钮；选「无」时站点只作为快捷入口展示。服务标题与描述由节点 agent.json 的 meta 字段下发。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26)
    }

    // MARK: 关联服务

    private var extrasCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showExtras.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("关联服务")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(extra.isEmpty ? "未选择" : "已选 \(extra.count) 个")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: showExtras ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showExtras {
                if nodeServices.isEmpty {
                    Text("该节点服务列表尚未加载，无法选择关联服务。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(nodeServices) { svc in
                            if svc.id != primary {
                                extraRow(svc)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26)
    }

    private func extraRow(_ svc: ServiceInfo) -> some View {
        let selected = extra.contains(svc.id)
        return Button {
            if selected {
                extra.remove(svc.id)
            } else {
                extra.insert(svc.id)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(selected ? NDColor.accent : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(svc.title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(svc.id)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 保存

    private var saveButton: some View {
        Button {
            save()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(isNew ? "新增站点" : "保存修改")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background {
                Capsule(style: .continuous)
                    .fill(NDColor.accent)
            }
            .opacity(canSave ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        let trimmedPrimary = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        let known = nodeServices.map { $0.id }.filter { extra.contains($0) && $0 != trimmedPrimary }
        let unknown = extra.filter { id in
            id != trimmedPrimary && !nodeServices.contains(where: { $0.id == id })
        }.sorted()
        let result = SiteDef(
            id: siteID,
            title: trimmedTitle,
            domain: domain.trimmingCharacters(in: .whitespacesAndNewlines),
            urlString: urlString.trimmingCharacters(in: .whitespacesAndNewlines),
            serverID: serverID,
            primaryServiceID: trimmedPrimary.isEmpty ? nil : trimmedPrimary,
            extraServiceIDs: known + unknown,
            icon: iconPreview,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        onSave(result)
        dismiss()
    }

    // MARK: 输入框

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
}
