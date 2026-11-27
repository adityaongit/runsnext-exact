import RunsnextClient
import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var filter = BuildFilter.all

    private var presentation: WorkspacePresentation {
        WorkspacePresentation.build(
            projects: store.projects,
            builds: store.repositories.flatMap(\.builds),
            armedBuildIDs: store.armedBuildIDs
        )
    }

    private var isFiltering: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filter != .all
    }

    var body: some View {
        let presentation = presentation
        let cards = presentation.repoCards
        let visible = isFiltering ? cards.filter { $0.matches(search: search, filter: filter) } : cards
        List {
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
                if !isFiltering && !presentation.deployHolds.isEmpty {
                    Section("Deploy holds") {
                        ForEach(presentation.deployHolds) { hold in
                            NavigationLink(value: AppRoute.build(hold.build.id)) {
                                DeployHoldRowView(hold: hold)
                            }
                        }
                    }
                }
                if !isFiltering {
                    let attention = presentation.attentionRuns.prefix(3)
                    if !attention.isEmpty {
                        Section("Needs attention") {
                            ForEach(attention) { build in
                                NavigationLink(value: AppRoute.build(build.id)) { AttentionRunRow(build: build) }
                            }
                        }
                    }
                }
                Section {
                    ForEach(visible) { card in
                        let row = isFiltering ? card.matchingBranches(search: search, filter: filter).first : card.branches.first
                        let run = row?.primaryBuild
                        NavigationLink(value: AppRoute.project(card.primaryProject.id)) {
                            DashboardRow(
                                title: card.title,
                                subtitle: [card.providersLabel, row?.branch].compactMap { $0 }.joined(separator: " · "),
                                symbol: card.primaryProject.provider.symbol,
                                status: run?.status,
                                deployBadges: row?.deployBadges ?? []
                            )
                            .accessibilityHint("View branches and recent runs")
                        }
                    }
                } header: {
                    Text(isFiltering ? "Matching projects" : "Watched projects")
                } footer: {
                    if !isFiltering { FreshnessView(date: store.updatedAt, offline: store.isOffline) }
                }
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
        .refreshable { await store.refresh() }
    }
}

private struct DeployHoldRowView: View {
    let hold: DeployHoldModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(hold.build.projectName).font(.headline)
                Text(hold.environment.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.orange.opacity(0.14), in: Capsule())
                if hold.isSuperseded {
                    Text("Superseded")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }
            Text("\(hold.build.branch) · Held for \(hold.environment.label)")
                .font(.caption)
                .foregroundStyle(Color.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Review to deploy or reject this hold")
    }
}

private struct DashboardRow: View {
    let title: String
    let subtitle: String
    var symbol: String?
    var status: String?
    var deployBadges: [DeployBadgeModel] = []
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(spacing: 12))
        HStack(alignment: .top, spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(Color.secondaryText)
                    .frame(width: 22)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .truncationMode(.middle)
                    if !deployBadges.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(deployBadges) { badge in
                                Text(badge.isDeploying ? "\(badge.environment.label)…" : badge.environment.label)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(badge.isDeploying ? Color.blue : Color.green)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background((badge.isDeploying ? Color.blue : Color.green).opacity(0.14), in: Capsule())
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                statusLabel.fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var statusLabel: some View {
        if let status {
            StatusLabel(status: status, compact: true)
        } else {
            Text("No runs yet").font(.caption).foregroundStyle(Color.secondaryText)
        }
    }
}

private struct AttentionRunRow: View {
    let build: BuildSummary

    var body: some View {
        DashboardRow(title: build.projectName, subtitle: build.branch, status: build.status)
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
