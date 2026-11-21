import RunsnextClient
#if DEBUG
import SwiftUI

extension AppStore {
    static func preview(scenario: DemoDataScenario = .demo, empty: Bool = false, offline: Bool = false, reconnect: Bool = false) -> AppStore {
        let store = AppStore(configuration: .init(baseURL: nil, privacyURL: nil, supportURL: nil, pushEnvironment: "sandbox", isDemo: true))
        store.installDemoFixtures(scenario: empty ? .empty : scenario)
        if reconnect { store.connections = [.init(id: "demo-circle", provider: .circleci, label: "fntune", needsReconnect: true)] }
        store.isOffline = offline
        return store
    }
}

#Preview("Empty workspace") { NavigationStack { DashboardView() }.environment(AppStore.preview(empty: true)) }
#Preview("Worst case") { NavigationStack { DashboardView() }.environment(AppStore.preview(scenario: .worst)) }
#Preview("One project") { NavigationStack { DashboardView() }.environment(AppStore.preview(scenario: .one)) }
#Preview("Worst case · large text") {
    NavigationStack { DashboardView() }
        .environment(AppStore.preview(scenario: .worst))
        .environment(\.dynamicTypeSize, .accessibility2)
}
#Preview("Worst case approval") {
    NavigationStack { BuildDetailView(buildID: "circleci:demo-approval") }
        .environment(AppStore.preview(scenario: .worst))
}
#Preview("Offline") { NavigationStack { DashboardView() }.environment(AppStore.preview(offline: true)).preferredColorScheme(.dark) }
#Preview("Reconnect") { NavigationStack { DashboardView() }.environment(AppStore.preview(reconnect: true)) }
#Preview("Approval") { NavigationStack { BuildDetailView(buildID: "circleci:demo-approval") }.environment(AppStore.preview()).preferredColorScheme(.dark) }
#Preview("Running") { NavigationStack { BuildDetailView(buildID: "circleci:demo-running") }.environment(AppStore.preview()) }
#Preview("Failed") { NavigationStack { BuildDetailView(buildID: "circleci:web-failed") }.environment(AppStore.preview()) }
#endif
