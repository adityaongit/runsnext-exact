#if DEBUG
import SwiftUI

extension AppStore {
    static func preview(empty: Bool = false, offline: Bool = false, reconnect: Bool = false) -> AppStore {
        let store = AppStore(configuration: .init(baseURL: nil, privacyURL: nil, supportURL: nil, pushEnvironment: "sandbox", isDemo: true))
        store.isSignedIn = true
        store.isStarting = false
        store.projects = empty ? [] : DemoData.projects
        store.repositories = empty ? [] : DemoData.repositories
        store.activity = empty ? [] : DemoData.activity
        store.connections = reconnect ? [.init(id: "demo-circle", provider: .circleci, label: "fntune", needsReconnect: true)] : DemoData.connections
        store.updatedAt = empty ? nil : Date().addingTimeInterval(-30)
        store.isOffline = offline
        return store
    }
}

#Preview("Empty workspace") { NavigationStack { DashboardView() }.environment(AppStore.preview(empty: true)) }
#Preview("Offline") { NavigationStack { DashboardView() }.environment(AppStore.preview(offline: true)).preferredColorScheme(.dark) }
#Preview("Reconnect") { NavigationStack { DashboardView() }.environment(AppStore.preview(reconnect: true)) }
#Preview("Approval") { NavigationStack { BuildDetailView(buildID: "circleci:demo-approval") }.environment(AppStore.preview()).preferredColorScheme(.dark) }
#Preview("Running") { NavigationStack { BuildDetailView(buildID: "circleci:demo-running") }.environment(AppStore.preview()) }
#Preview("Failed") { NavigationStack { BuildDetailView(buildID: "circleci:web-failed") }.environment(AppStore.preview()) }
#endif
