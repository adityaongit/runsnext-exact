import SwiftUI

enum BuildFilter: String, CaseIterable, Identifiable {
    case all = "All", running = "Running", failed = "Failed", approval = "Approvals"
    var id: String { rawValue }
    func includes(_ build: BuildSummary) -> Bool {
        switch self {
        case .all: true
        case .running: build.normalizedStatus.isRunning
        case .failed: build.normalizedStatus.isFailure
        case .approval: build.status == "approval"
        }
    }
}

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var filter = BuildFilter.all

    private var cards: [ProjectCardModel] {
        ProjectCardModel.watchedProjects(store.projects, builds: store.repositories.flatMap(\.builds))
    }
    private var visible: [ProjectCardModel] {
        cards.filter { card in
            !matchingBranches(card, search: search, filter: filter).isEmpty ||
                (card.branches.isEmpty && filter == .all && card.matches(search: search))
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Your workspace").font(.title2.weight(.bold)).tracking(-0.5)
                        Text("\(cards.count) watched \(cards.count == 1 ? "project" : "projects")")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.isRefreshing { ProgressView().accessibilityLabel("Refreshing projects") }
                }.padding(.top, 8)
                FreshnessView(date: store.updatedAt, offline: store.isOffline)
                if store.configuration.isDemo {
                    Label("Design preview · sample projects", systemImage: "sparkles").font(.caption).foregroundStyle(RunTheme.accent)
                }
                if store.connections.contains(where: \.needsReconnect) {
                    Button { store.selectedTab = 2 } label: {
                        Label("Reconnect a provider to resume updates", systemImage: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                            .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).runCard()
                    }.buttonStyle(.plain).foregroundStyle(.orange)
                }
                RunFilterBar(selection: $filter)
                if store.isLoadingSettings && cards.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in ProjectPlaceholder() }
                } else if let error = store.settingsError, cards.isEmpty {
                    ContentUnavailableView {
                        Label("Workspace unavailable", systemImage: "wifi.exclamationmark")
                    } description: { Text(error) } actions: {
                        Button("Try again") { Task { await store.loadSettings(); await store.refresh() } }.buttonStyle(.borderedProminent)
                    }
                } else if cards.isEmpty {
                    ContentUnavailableView {
                        Label("Make it your workspace", systemImage: "square.grid.2x2")
                    } description: { Text("Choose the projects you want to follow. Their branches and latest runs will appear here.") } actions: {
                        NavigationLink("Choose projects", value: AppRoute.manageProjects).buttonStyle(.borderedProminent)
                    }
                } else if visible.isEmpty {
                    ContentUnavailableView.search(text: search.isEmpty ? filter.rawValue.lowercased() : search)
                } else {
                    ForEach(visible) { card in ProjectCardView(card: card, filter: filter, search: search) }
                }
            }.padding(.horizontal, 20).padding(.bottom, 24)
        }
        .background(RunTheme.canvas)
        .navigationTitle("Projects")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { RunWordmark() }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.manageProjects) { Image(systemName: "square.grid.2x2.badge.plus") }
                    .accessibilityLabel("Manage projects")
            }
        }
        .searchable(text: $search, prompt: "Project or branch")
        .task { if !store.didLoadSettings { await store.loadSettings() } }
        .refreshable { await store.loadSettings(); await store.refresh() }
    }
}

struct RunFilterBar: View {
    @Binding var selection: BuildFilter
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BuildFilter.allCases) { filter in
                    Button { selection = filter } label: {
                        Text(filter.rawValue).font(.subheadline.weight(.semibold)).padding(.horizontal, 17).padding(.vertical, 12)
                            .foregroundStyle(selection == filter ? RunTheme.accent : Color.secondary)
                            .background(selection == filter ? RunTheme.accent.opacity(0.15) : RunTheme.surface, in: .capsule)
                            .overlay(Capsule().strokeBorder(selection == filter ? RunTheme.accent.opacity(0.4) : .clear))
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(selection == filter ? .isSelected : [])
                }
            }
        }
        .contentMargins(.vertical, 2)
    }
}

private struct ProjectCardView: View {
    let card: ProjectCardModel
    let filter: BuildFilter
    let search: String
    private var shownBranches: [ProjectBranchModel] {
        Array(matchingBranches(card, search: search, filter: filter).prefix(3))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: AppRoute.project(card.project.id)) {
                HStack(spacing: 12) {
                    Image(systemName: card.project.provider.symbol).font(.title3)
                        .foregroundStyle(RunTheme.accent).frame(width: 42, height: 42)
                        .background(RunTheme.accent.opacity(0.12), in: .rect(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.project.name).font(.headline).foregroundStyle(.primary).lineLimit(2)
                        HStack(spacing: 8) { Text(card.project.provider.title).font(.caption).foregroundStyle(.secondary); if !card.branches.isEmpty { StatusLabel(status: card.aggregateStatus.rawValue, compact: true) } }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                }.padding(18).contentShape(.rect)
            }.buttonStyle(.plain)
            if card.branches.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No runs yet").font(.subheadline.weight(.medium))
                    Text("Recent runs will appear after the next sync.").font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 18).padding(.bottom, 20)
            } else {
                ForEach(shownBranches) { branch in
                    Divider().padding(.leading, 18)
                    NavigationLink(value: AppRoute.build(branch.latestBuild.id)) {
                        BranchSummaryRow(build: branch.latestBuild).padding(.horizontal, 18).padding(.vertical, 14).contentShape(.rect)
                    }.buttonStyle(.plain)
                }
                if card.branches.count > 3 {
                    NavigationLink(value: AppRoute.project(card.project.id)) {
                        Text("View all \(card.branches.count) branches").font(.caption.weight(.semibold))
                            .foregroundStyle(RunTheme.accent).frame(maxWidth: .infinity, alignment: .leading).padding(18)
                    }.buttonStyle(.plain)
                }
            }
        }
        .background(RunTheme.surface, in: .rect(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.055)))
    }
}

struct BranchSummaryRow: View {
    let build: BuildSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "arrow.triangle.branch").font(.caption).foregroundStyle(.tertiary)
                Text(build.branch).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                Spacer(minLength: 4)
            }
            HStack(alignment: .firstTextBaseline) {
                StatusLabel(status: build.status, compact: true)
                Spacer(minLength: 8)
                BuildDurationView(build: build).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }
}

struct BuildDurationView: View {
    let build: BuildSummary
    var body: some View {
        if let start = build.startedAt {
            if let finish = build.finishedAt {
                Text(max(0, finish.timeIntervalSince(start)).formattedDuration).accessibilityLabel("Duration \(max(0, finish.timeIntervalSince(start)).formattedDuration)")
            } else if build.isActive {
                Text(start, style: .timer)
            } else { Text("—").accessibilityLabel("Duration unavailable") }
        } else { Text("Awaiting start") }
    }
}

private struct ProjectPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Project name", systemImage: "square.stack.3d.up").font(.headline)
            Text("main / latest release").font(.subheadline)
            Text("Loading branch status").font(.caption)
        }.frame(maxWidth: .infinity, alignment: .leading).runCard().redacted(reason: .placeholder).accessibilityLabel("Loading project")
    }
}

#Preview("Projects · Dark") {
    DashboardView().environment(AppStore.preview()).preferredColorScheme(.dark)
}
#Preview("Projects · Light") {
    DashboardView().environment(AppStore.preview()).preferredColorScheme(.light)
}

private func matchingBranches(_ card: ProjectCardModel, search: String, filter: BuildFilter) -> [ProjectBranchModel] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let matchesProject = query.isEmpty || [card.project.name, card.project.repository ?? "", card.project.provider.title].contains { $0.localizedCaseInsensitiveContains(query) }
    return card.branches.filter { filter.includes($0.latestBuild) && (matchesProject || $0.name.localizedCaseInsensitiveContains(query)) }
}
