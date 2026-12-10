import RunsnextClient
import RunsnextDesign
import SwiftUI

struct ManageProjectsView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var changingProjectID: String?
    @State private var connectionProvider: Provider?
    @State private var showingReorder = false

    private var watchedCount: Int { store.projects.filter(\.isWatched).count }
    private var watchedCardCount: Int {
        WorkspacePresentation.build(
            projects: store.projects,
            builds: [],
            productionBranches: store.preferences.effectiveProductionBranches
        ).repoCards.count
    }
    private var filteredProjects: [ProjectSummary] {
        store.projects.filter {
            query.isEmpty || $0.name.localizedStandardContains(query)
                || ($0.repository?.localizedStandardContains(query) ?? false)
                || $0.provider.title.localizedStandardContains(query)
        }.sorted { left, right in
            if left.isWatched != right.isWatched { return left.isWatched }
            switch (left.sortOrder, right.sortOrder) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                return left.name.localizedStandardCompare(right.name) == .orderedAscending
            }
        }
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Watched projects") {
                    Text("\(watchedCount) of \(store.watchLimit)").monospacedDigit().foregroundStyle(Palette.textMuted)
                }
                .font(RunType.rowBody)
                if watchedCardCount > 1 {
                    Button { showingReorder = true } label: {
                        Label(RunCopy.reorderProjects, systemImage: "arrow.up.arrow.down")
                            .font(RunType.rowBody)
                    }
                }
            } footer: {
                Text(watchedCount >= store.watchLimit ? "Turn off a project before watching another." : "Choose the projects you want to monitor and receive alerts for.")
                    .foregroundStyle(Color.secondaryText)
            }
            if let error = store.settingsError {
                Section { SettingsLoadError(message: error) }
            }
            if store.isLoadingSettings && store.projects.isEmpty {
                Section { ProgressView("Finding your projects…").frame(maxWidth: .infinity).padding(.vertical, 24) }
            } else if store.projects.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(store.connections.isEmpty ? "Connect your first provider" : "No projects found", systemImage: "square.stack.3d.up")
                    } description: {
                        Text(store.connections.isEmpty ? "Add CircleCI or Vercel to choose the projects you want to follow." : "Check that your API token can access the projects you want to follow.")
                    } actions: {
                        connectMenu
                    }
                }
            } else if filteredProjects.isEmpty {
                Section { ContentUnavailableView.search(text: query) }
            } else {
                ForEach(Provider.allCases) { provider in
                    let providerProjects = filteredProjects.filter { $0.provider == provider }
                    if !providerProjects.isEmpty {
                        Section {
                            ForEach(providerProjects) { project in
                                ProjectWatchToggle(project: project, changingProjectID: $changingProjectID)
                                    .runRowInsets()
                            }
                        } header: { Text(provider.title) }
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle("Manage projects").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search projects or repositories")
        .task { await store.loadSettings() }
        .refreshable { await store.loadSettings() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !store.configuration.isDemo && !store.connections.isEmpty {
                    Button("Refresh projects", systemImage: "arrow.clockwise") { Task { await store.refreshCatalogs() } }
                }
                connectMenu
            }
        }
        .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
        .sheet(isPresented: $showingReorder) { ReorderProjectsSheet() }
    }

    private var connectMenu: some View {
        Menu {
            ForEach(Provider.allCases) { provider in
                Button(provider.title, systemImage: provider.symbol) { connectionProvider = provider }
            }
        } label: { Label("Connect provider", systemImage: "plus") }
    }

}

