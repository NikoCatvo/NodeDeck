import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var path: [Route] = []

    var body: some View {
        ZStack {
            AppBackground()
            NavigationStack(path: $path) {
                tabContent
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .node(let serverID):
                            NodeDetailView(serverID: serverID)
                        case .service(let serverID, let serviceID):
                            ServiceDetailView(serverID: serverID, serviceID: serviceID)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if path.isEmpty {
                    GlassTabBar(selected: tabBinding)
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 18)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: path.isEmpty)
        }
        .overlay(alignment: .top) {
            if let toast = store.toast {
                ToastView(message: toast)
                    .padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: store.toast)
        .alert(newItemsTitle, isPresented: Binding(
            get: { !store.pendingNewItems.isEmpty },
            set: { if !$0 { store.dismissNewItems() } }
        )) {
            Button("添加到站点") { store.acceptNewItems() }
            Button("暂不添加", role: .cancel) { store.dismissNewItems() }
        } message: {
            Text(newItemsMessage)
        }
        .onAppear { applyLaunchRoute() }
        .onChange(of: store.launchRoute) { _, _ in applyLaunchRoute() }
        .onChange(of: store.tab) { _, _ in path = [] }
    }

    @ViewBuilder private var tabContent: some View {
        switch store.tab {
        case .overview:
            OverviewView()
        case .sites:
            SitesView()
        case .services:
            ServicesView()
        case .settings:
            SettingsView()
        }
    }

    private var tabBinding: Binding<AppTab> {
        Binding(
            get: { store.tab },
            set: { store.tab = $0 }
        )
    }

    private var newItemsTitle: String {
        let items = store.pendingNewItems
        let svc = items.filter { $0.kind == .service }.count
        let site = items.count - svc
        if svc > 0 && site > 0 { return "发现 \(svc) 个新服务、\(site) 个新站点" }
        if svc > 0 { return "发现 \(svc) 个新服务" }
        return "发现 \(site) 个新站点"
    }

    private var newItemsMessage: String {
        let items = store.pendingNewItems
        var lines = items.prefix(12).map { $0.summaryLine }.joined(separator: "\n")
        if items.count > 12 { lines += "\n… 等共 \(items.count) 项" }
        return lines + "\n\n添加到「站点」页后可一键开启维护 / 恢复上线。"
    }

    private func applyLaunchRoute() {
        guard let route = store.launchRoute else { return }
        store.launchRoute = nil
        DispatchQueue.main.async {
            // 启动直达页面不做推入动画，避免截到转场中间帧
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                path = [route]
            }
        }
    }
}

// MARK: - 悬浮玻璃标签栏

struct GlassTabBar: View {
    @Binding var selected: AppTab
    @Namespace private var ns

    private struct Item: Identifiable {
        let id: AppTab
        let title: String
        let icon: String
    }

    private let items: [Item] = [
        Item(id: .overview, title: "总览", icon: "square.grid.2x2.fill"),
        Item(id: .sites, title: "站点", icon: "globe"),
        Item(id: .services, title: "服务", icon: "list.bullet.rectangle.fill"),
        Item(id: .settings, title: "设置", icon: "gearshape.fill"),
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        selected = item.id
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(height: 20)
                        Text(item.title)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(selected == item.id ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selected == item.id {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.10))
                                .matchedGeometryEffect(id: "nd.tab.selection", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected == item.id ? AccessibilityTraits.isSelected : [])
            }
        }
        .padding(6)
        .glassCard(radius: 34, tint: NDColor.accent, interactive: true)
    }
}
