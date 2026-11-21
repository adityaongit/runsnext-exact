import RunsnextClient
import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.appearance") private var appearance = "system"

    private var selectedAppearance: String { store.configuration.screenshotAppearance ?? appearance }

    var body: some View {
        @Bindable var store = store
        Group {
            if store.isStarting {
                VStack(spacing: 20) { Text("runsnext").font(.title2.bold()); ProgressView("Loading your projects…").font(.subheadline) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(uiColor: .systemGroupedBackground))
            } else if !store.isSignedIn {
                WelcomeView()
            } else if store.isSettingUp {
                SetupView()
            } else {
                TabView(selection: $store.selectedTab) {
                    Tab("Projects", systemImage: "square.grid.2x2", value: 0) {
                        NavigationStack(path: $store.dashboardPath) {
                            DashboardView().navigationDestination(for: AppRoute.self, destination: destination)
                        }
                    }
                    Tab("Activity", systemImage: "waveform.path", value: 1) {
                        NavigationStack(path: $store.activityPath) {
                            ActivityView().navigationDestination(for: AppRoute.self, destination: destination)
                        }
                    }
                    Tab("Settings", systemImage: "slider.horizontal.3", value: 2) {
                        NavigationStack(path: $store.settingsPath) {
                            SettingsView().navigationDestination(for: AppRoute.self, destination: destination)
                        }
                    }
                }
            }
        }
        #if DEBUG
        .demoDataControls()
        #endif
        .tint(Color.accentColor)
        .preferredColorScheme(selectedAppearance == "dark" ? .dark : selectedAppearance == "light" ? .light : nil)
        .alert("Unable to complete request", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .alert("runsnext", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("OK") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }

    @ViewBuilder private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .project(let id): ProjectDetailView(projectID: id)
        case .build(let id): BuildDetailView(buildID: id)
        case .manageProjects: ManageProjectsView()
        }
    }
}

