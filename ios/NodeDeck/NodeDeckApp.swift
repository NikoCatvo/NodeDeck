import SwiftUI

@main
struct NodeDeckApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(store.appearance.colorScheme)
                .tint(NDColor.accent)
                .task { store.bootstrap() }
        }
    }
}
