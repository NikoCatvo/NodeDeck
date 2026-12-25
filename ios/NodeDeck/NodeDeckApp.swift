import SwiftUI

@main
struct NodeDeckApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(store.appearance.colorScheme)
                .tint(NDColor.accent)
                .task { store.bootstrap() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        store.resumePollingIfNeeded()
                        // 每次回到前台：标记「打开时检测」；自动刷新已关时手动拉一轮，开着时轮询循环会立刻刷新
                        store.armNewItemDetection()
                        if !store.autoRefresh {
                            Task { await store.refreshAll(silent: true) }
                        }
                    case .background:
                        // 切到后台就停掉轮询，省电也避免回前台瞬间连开一轮刷新
                        store.stopPolling()
                    default:
                        break
                    }
                }
        }
    }
}
