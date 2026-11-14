import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var filter = BuildFilter.all

    private var cards: [ProjectCardModel] {
        ProjectCardModel.watchedProjects(store.projects, builds: store.repositories.flatMap(\.builds))
    }
    private var visible: [ProjectCardModel] {
        cards.filter { card in
            card.matches(search: search, filter: filter)
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    FreshnessView(date: store.updatedAt, offline: store.isOffline)
                    Spacer()
                    if store.isRefreshing { ProgressView().accessibilityLabel("Refreshing projects") }
                }
                if store.connections.contains(where: \.needsReconnect) {
                    Button { store.selectedTab = 2 } label: {
                        Label("Reconnect a provider", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                if filter != .all {
                    LabeledContent("Showing", value: filter.rawValue)
                }
            } footer: {
                Text(store.configuration.isDemo ? "Sample projects" : "\(cards.count) watched \(cards.count == 1 ? "project" : "projects")")
            }
            if store.isLoadingSettings && cards.isEmpty {
                Section {
                    ForEach(0..<3, id: \.self) { _ in ProjectPlaceholder() }
                }
            } else if let error = store.settingsError, cards.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("Projects unavailable", systemImage: "wifi.exclamationmark")
                    } description: { Text(error) } actions: {
                        Button("Try again") { Task { await store.loadSettings(); await store.refresh() } }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else if cards.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No watched projects", systemImage: "square.stack.3d.up")
                    } description: {
                        Text("Choose projects to see their branches and latest runs.")
                    } actions: {
                        NavigationLink("Choose projects", value: AppRoute.manageProjects)
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else if visible.isEmpty {
                Section {
                    ContentUnavailableView.search(text: search.isEmpty ? filter.rawValue.lowercased() : search)
                }
            } else {
                ForEach(visible) { card in ProjectSection(card: card, filter: filter, search: search) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Projects")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Build status", selection: $filter) {
                        ForEach(BuildFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label("Filter projects", systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityValue(filter.rawValue)
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.manageProjects) { Label("Manage projects", systemImage: "plus") }
            }
        }
        .searchable(text: $search, prompt: "Project or branch")
        .task { if !store.didLoadSettings { await store.loadSettings() } }
        .refreshable { await store.loadSettings(); await store.refresh() }
    }
}

private struct ProjectSection: View {
    let card: ProjectCardModel
    let filter: BuildFilter
    let search: String
    private var shownBranches: [ProjectBranchModel] {
        card.visibleBranches(search: search, filter: filter)
    }

    var body: some View {
        Section {
            NavigationLink(value: AppRoute.project(card.project.id)) {
                HStack(spacing: 12) {
                    Image(systemName: card.project.provider.symbol)
                        .font(.title3).foregroundStyle(.secondary).frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(card.project.name).font(.headline)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { projectContext }
                            VStack(alignment: .leading, spacing: 4) { projectContext }
                        }
                    }
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .combine)
                .accessibilityHint("View all branches and recent runs")
            }
            if card.branches.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No runs yet")
                    Text("Recent runs will appear after the next sync.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                ForEach(shownBranches) { branch in
                    NavigationLink(value: AppRoute.build(branch.latestBuild.id)) {
                        BranchSummaryRow(build: branch.latestBuild)
                    }
                }
                if card.branches.count > 3 {
                    NavigationLink("View all \(card.branches.count) branches", value: AppRoute.project(card.project.id))
                        .font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder private var projectContext: some View {
        Text(card.project.provider.title).font(.caption).foregroundStyle(.secondary)
        if !card.branches.isEmpty { StatusLabel(status: card.aggregateStatus.rawValue, compact: true) }
    }
}

private struct ProjectPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Project name").font(.headline)
            Text("Loading branch status").font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading project")
    }
}

#if DEBUG
#Preview("Projects · Dark") {
    NavigationStack { DashboardView() }.environment(AppStore.preview()).preferredColorScheme(.dark)
}
#Preview("Projects · Light") {
    NavigationStack { DashboardView() }.environment(AppStore.preview()).preferredColorScheme(.light)
}
#endif

