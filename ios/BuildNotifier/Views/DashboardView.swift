import SwiftUI

enum BuildFilter: String, CaseIterable, Identifiable {
    case all = "All", running = "Running", failed = "Failed", approval = "Approvals"
    var id: String { rawValue }
    func includes(_ build: BuildSummary) -> Bool {
        switch self {
        case .all: true
        case .running: build.normalizedStatus.isRunning
        case .failed: build.normalizedStatus.isFailure
        case .approval: build.normalizedStatus.isPending
        }
    }
}

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var filter = BuildFilter.all
    @State private var showingDeploy = false

    private var visibleRepositories: [RepositorySummary] {
        store.repositories.compactMap { repository in
            let builds = repository.builds.filter { build in
                filter.includes(build) && (search.isEmpty || repository.name.localizedCaseInsensitiveContains(search) || build.branch.localizedCaseInsensitiveContains(search) || build.projectName.localizedCaseInsensitiveContains(search))
            }
            return builds.isEmpty ? nil : RepositorySummary(id: repository.id, name: repository.name, repository: repository.repository, builds: builds)
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Release with confidence.")
                        .font(.title2.weight(.semibold))
                    HStack(spacing: 24) {
                        metric("Running", count: store.repositories.flatMap(\.builds).filter { $0.normalizedStatus.isRunning }.count, color: .blue)
                        metric("Failed", count: store.repositories.flatMap(\.builds).filter { $0.normalizedStatus.isFailure }.count, color: .red)
                        metric("To approve", count: store.repositories.flatMap(\.builds).filter { $0.normalizedStatus.isPending }.count, color: .orange)
                    }
                    FreshnessView(date: store.updatedAt, offline: store.isOffline)
                    if store.configuration.isDemo { Label("Preview data", systemImage: "sparkles").font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            Section {
                Picker("Build status", selection: $filter) {
                    ForEach(BuildFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            }
            if visibleRepositories.isEmpty {
                ContentUnavailableView {
                    Label(store.repositories.isEmpty ? "Your builds start here" : "No matching builds", systemImage: "square.stack.3d.up")
                } description: {
                    Text(store.repositories.isEmpty ? "Connect CircleCI or Vercel in Settings, then choose projects to watch." : "Try another filter or search for a repository or branch.")
                } actions: {
                    if store.repositories.isEmpty { Button("Connect a provider") { store.selectedTab = 2 }.buttonStyle(.glassProminent) }
                }
                .listRowBackground(Color.clear)
            }
            ForEach(visibleRepositories) { repository in
                Section(repository.name) {
                    ForEach(repository.builds) { build in
                        NavigationLink(value: build.id) { BuildRow(build: build) }
                    }
                }
            }
        }
        .navigationTitle("Builds")
        .searchable(text: $search, prompt: "Repository or branch")
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Deploy a branch", systemImage: "plus") { showingDeploy = true }
                    .accessibilityIdentifier("deployBranch")
            }
        }
        .sheet(isPresented: $showingDeploy) { DeployView() }
    }

    private func metric(_ title: String, count: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(count, format: .number).font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ActivityView: View {
    @Environment(AppStore.self) private var store
    @State private var loadingMore = false
    var body: some View {
        List {
            if store.activity.isEmpty {
                ContentUnavailableView("All quiet for now", systemImage: "waveform.path", description: Text("Status changes from your watched projects will appear here."))
                    .listRowBackground(Color.clear)
            }
            ForEach(store.activity) { event in
                NavigationLink(value: event.buildId) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(event.projectName).font(.headline); Spacer(); StatusLabel(status: event.status, compact: true) }
                        Text(event.branch).font(.subheadline).foregroundStyle(.secondary)
                        Text(event.occurredAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }
            }
            if store.nextActivityCursor != nil {
                Button(loadingMore ? "Loading…" : "Load earlier activity") {
                    Task { loadingMore = true; await store.loadMoreActivity(); loadingMore = false }
                }.disabled(loadingMore)
            }
        }
        .navigationTitle("Activity")
        .refreshable { await store.refresh() }
    }
}
