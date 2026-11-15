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
            if !cards.isEmpty || store.updatedAt != nil || store.isOffline {
                Section {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            workspaceLabel
                            Spacer(minLength: 8)
                            refreshStatus
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            workspaceLabel
                            refreshStatus
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowSeparator(.hidden)
                }
            }
            if store.connections.contains(where: \.needsReconnect) {
                Section {
                    Button { store.selectedTab = 2 } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Connection needs attention")
                                Text("Reconnect in Settings to resume updates.")
                                    .font(.subheadline).foregroundStyle(Color.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.primary)
                        }
                    }
                }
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
                    ContentUnavailableView {
                        Label("No matching projects", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try another project, branch, or run status.")
                    } actions: {
                        Button("Clear search and filters") {
                            search = ""
                            filter = .all
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else {
                ForEach(visible) { card in ProjectSection(card: card, filter: filter, search: search) }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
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

    private var workspaceLabel: some View {
        Text(store.configuration.isDemo ? "Sample projects" : "\(cards.count.formatted()) watched \(cards.count == 1 ? "project" : "projects")")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var refreshStatus: some View {
        HStack(spacing: 8) {
            FreshnessView(date: store.updatedAt, offline: store.isOffline)
            if store.isRefreshing {
                ProgressView().controlSize(.mini).accessibilityLabel("Refreshing projects")
            }
        }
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
                        .font(.title3).foregroundStyle(Color.secondaryText).frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(card.project.name).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { projectContext }
                            VStack(alignment: .leading, spacing: 4) { projectContext }
                        }
                    }
                }
                .padding(.vertical, 3)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                .accessibilityElement(children: .combine)
                .accessibilityHint("View all branches and recent runs")
            }
            if card.branches.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No runs yet")
                    Text("Recent runs will appear after the next sync.")
                        .font(.subheadline).foregroundStyle(Color.secondaryText)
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
        Text(card.project.provider.title).font(.caption).foregroundStyle(Color.secondaryText)
        if !card.branches.isEmpty { StatusLabel(status: card.aggregateStatus.rawValue, compact: true) }
    }
}

private struct ProjectPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Project name").font(.headline)
            Text("Loading branch status").font(.subheadline).foregroundStyle(Color.secondaryText)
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

