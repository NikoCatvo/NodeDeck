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
        .onAppear { applyLaunchRoute() }
        .onChange(of: store.launchRoute) { _, _ in applyLaunchRoute() }
        .onChange(of: store.tab) { _, _ in path = [] }
    }

    @ViewBuilder private var tabContent: some View {
        switch store.tab {
        case .overview:
            OverviewView()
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
                                .fill(NDColor.accent.opacity(0.20))
                                .overlay {
                                    Capsule(style: .continuous)
                                        .strokeBorder(NDColor.accent.opacity(0.40), lineWidth: 0.8)
                                }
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
