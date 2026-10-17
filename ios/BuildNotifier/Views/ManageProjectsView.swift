import SwiftUI

struct ManageProjectsView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var changingProjectID: String?
    @State private var connectionProvider: Provider?

    private var watchedCount: Int { store.projects.filter(\.isWatched).count }
    private var filteredProjects: [ProjectSummary] {
        store.projects.filter {
            query.isEmpty || $0.name.localizedStandardContains(query)
                || ($0.repository?.localizedStandardContains(query) ?? false)
                || $0.provider.title.localizedStandardContains(query)
        }.sorted { left, right in
            if left.isWatched != right.isWatched { return left.isWatched }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Your watchlist").font(.title2.weight(.bold))
                        Spacer()
                        Text("\(watchedCount) / 10").font(.headline.monospacedDigit()).foregroundStyle(RunTheme.accent)
                    }
                    Text("Follow the projects that matter. We’ll keep their branches and builds together.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    ProgressView(value: Double(watchedCount), total: 10).tint(RunTheme.accent)
                    if watchedCount >= 10 {
                        Label("Watchlist full. Turn off a project to add another.", systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)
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
                        Section(provider.title) {
                            ForEach(providerProjects) { project in projectRow(project) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(RunTheme.canvas)
        .navigationTitle("Manage projects").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search projects or repositories")
        .task { await store.loadSettings() }
        .refreshable { await store.loadSettings() }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { connectMenu } }
        .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
    }

    private var connectMenu: some View {
        Menu {
            ForEach(Provider.allCases) { provider in
                Button(provider.title, systemImage: provider.symbol) { connectionProvider = provider }
            }
        } label: { Label("Connect provider", systemImage: "plus") }
    }

    private func projectRow(_ project: ProjectSummary) -> some View {
        Toggle(isOn: Binding(get: {
            store.projects.first { $0.id == project.id }?.isWatched ?? false
        }, set: { value in
            changingProjectID = project.id
            Task {
                await store.setWatched(project, watched: value)
                changingProjectID = nil
            }
        })) {
            HStack(spacing: 12) {
                if changingProjectID == project.id {
                    ProgressView().frame(width: 22)
                } else {
                    Image(systemName: project.provider.symbol).foregroundStyle(RunTheme.accent).frame(width: 22)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name).font(.body.weight(.medium))
                    if let repository = project.repository {
                        Text(repository).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }.padding(.vertical, 4)
        }
        .tint(RunTheme.accent)
        .disabled(changingProjectID != nil || (!project.isWatched && watchedCount >= 10) || store.configuration.isDemo)
        .accessibilityHint(project.isWatched ? "Stop following this project" : "Follow builds and receive alerts for this project")
    }
}
