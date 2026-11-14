import SwiftUI

struct ProjectDetailView: View {
    @Environment(AppStore.self) private var store
    let projectID: String
    @State private var search = ""
    @State private var filter = BuildFilter.all
    @State private var branch = ""
    @State private var deployment: DeploymentSelection?

    private var project: ProjectSummary? { store.projects.first { $0.id == projectID } }
    private var card: ProjectCardModel? {
        project.map { ProjectCardModel(project: $0, builds: store.repositories.flatMap(\.builds)) }
    }
    private var runs: [BuildSummary] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (card?.builds ?? []).filter {
            (branch.isEmpty || $0.branch == branch) && filter.includes($0) &&
                (query.isEmpty || $0.branch.localizedCaseInsensitiveContains(query) || ($0.commit?.localizedCaseInsensitiveContains(query) ?? false))
        }
    }

    var body: some View {
        List {
            if let project, let card {
                Section {
                    LabeledContent("Provider", value: project.provider.title)
                        .fixedSize(horizontal: false, vertical: true)
                    if !card.branches.isEmpty {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Status")
                            Spacer(minLength: 12)
                            StatusLabel(status: card.aggregateStatus.rawValue)
                                .labelStyle(.titleAndIcon)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                    if let repository = project.repository {
                        Text(repository).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                } footer: {
                    FreshnessView(date: store.updatedAt, offline: store.isOffline)
                }
                if !card.branches.isEmpty {
                    Section {
                        ForEach(card.branches) { item in
                            NavigationLink(value: AppRoute.build(item.latestBuild.id)) {
                                BranchSummaryRow(build: item.latestBuild)
                            }
                        }
                    } header: {
                        Text("Branches")
                    } footer: {
                        Text("Latest run on each branch. Approvals and active runs appear first.")
                    }
                }
                Section("Recent runs") {
                    Picker("Branch", selection: $branch) {
                        Text("All branches").tag("")
                        ForEach(card.branches) { Text($0.name).tag($0.name) }
                    }
                    .pickerStyle(.menu)
                    Picker("Status", selection: $filter) {
                        ForEach(BuildFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    if runs.isEmpty {
                        ContentUnavailableView(
                            card.builds.isEmpty ? "No runs yet" : "No matching runs",
                            systemImage: "arrow.triangle.branch",
                            description: Text(card.builds.isEmpty ? "Recent runs will appear after this project syncs." : "Try another branch, status, or search.")
                        )
                    } else {
                        ForEach(runs) { build in
                            NavigationLink(value: AppRoute.build(build.id)) { BuildRow(build: build) }
                        }
                    }
                }
            } else {
                ContentUnavailableView("Project unavailable", systemImage: "folder.badge.questionmark", description: Text("This project may have been disconnected. Return to Projects to choose another."))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(project?.name ?? "Project")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $search, prompt: "Branch or commit")
        .toolbar {
            if let project, project.provider == .circleci, project.isWatched {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Run pipeline", systemImage: "play") {
                        deployment = DeploymentSelection(projectID: project.id, branch: branch)
                    }
                    .disabled(store.isOffline)
                    .accessibilityIdentifier("runPipeline")
                }
            }
        }
        .sheet(item: $deployment) { selection in DeployView(projectID: selection.projectID, branch: selection.branch) }
        .refreshable { await store.refresh() }
    }
}

private struct DeploymentSelection: Identifiable {
    let projectID: String
    let branch: String
    var id: String { projectID }
}
