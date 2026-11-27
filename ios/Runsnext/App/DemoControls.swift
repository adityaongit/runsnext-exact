import RunsnextClient
#if DEBUG
import SwiftUI

extension View {
    func demoDataControls() -> some View {
        modifier(DemoDataControls())
    }
}

private struct DemoDataControls: ViewModifier {
    @Environment(AppStore.self) private var store
    @State private var screenshotSheet: DemoScreenshotSheet?
    @State private var didPresentScreenshot = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.configuration.isDemo, store.configuration.showsDemoControls, store.isSignedIn, !store.isStarting {
                    VStack(spacing: 5) {
                        Text("Demo data").font(.caption2).foregroundStyle(Color.secondaryText)
                        Picker("Demo data", selection: Binding(
                            get: { store.demoDataScenario },
                            set: selectScenario
                        )) {
                            ForEach(DemoDataScenario.allCases) { scenario in
                                Text(scenario.title).tag(scenario)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.regularMaterial)
                }
            }
            .sheet(item: $screenshotSheet) { screen in
                screenshotContent(screen)
            }
            .task(id: store.isStarting) {
                guard store.configuration.isDemo, !store.isStarting, !didPresentScreenshot else { return }
                didPresentScreenshot = true
                screenshotSheet = store.configuration.screenshotScreen.flatMap(DemoScreenshotSheet.init(rawValue:))
            }
    }

    private func selectScenario(_ scenario: DemoDataScenario) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            store.installDemoFixtures(scenario: scenario)
        }
        UserDefaults.standard.set(scenario.rawValue, forKey: DemoDataScenario.preferenceKey)
    }

    @ViewBuilder
    private func screenshotContent(_ screen: DemoScreenshotSheet) -> some View {
        switch screen {
        case .connections:
            NavigationStack {
                if let connection = store.connections.first {
                    ConnectionDetailView(connection: connection)
                } else {
                    ContentUnavailableView("No connections", systemImage: "link")
                        .navigationTitle("Connections")
                }
            }
        case .notifications:
            NavigationStack { NotificationSettingsView() }
        case .deploy:
            DeployView(projectID: store.projects.first(where: { $0.provider == .circleci && $0.isWatched })?.id ?? "",
                       branch: store.repositories.flatMap(\.builds).first(where: { $0.provider == .circleci })?.branch ?? "")
        case .circleci:
            ConnectionView(provider: .circleci)
        case .vercel:
            ConnectionView(provider: .vercel)
        }
    }
}

private enum DemoScreenshotSheet: String, Identifiable {
    case connections, notifications, deploy
    case circleci = "connect-circleci"
    case vercel = "connect-vercel"
    var id: String { rawValue }
}
#endif
