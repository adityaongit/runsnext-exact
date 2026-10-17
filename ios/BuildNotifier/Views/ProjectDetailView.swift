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
        (card?.builds ?? []).filter {
            (branch.isEmpty || $0.branch == branch) && filter.includes($0) &&
                (search.isEmpty || $0.branch.localizedCaseInsensitiveContains(search) || ($0.commit?.localizedCaseInsensitiveContains(search) ?? false))
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if let project, let card {
                    VStack(alignment: .leading, spacing: 14) {
                        Label(project.provider.title.uppercased(), systemImage: project.provider.symbol)
                            .font(.caption.weight(.bold)).tracking(1.2).foregroundStyle(RunTheme.accent)
                        Text(project.name).font(.system(.largeTitle, design: .rounded, weight: .bold)).tracking(-1)
                        if let repository = project.repository {
                            Text(repository).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        FreshnessView(date: store.updatedAt, offline: store.isOffline)
                    }.padding(.top, 8)
                    if !card.branches.isEmpty {
                        RunSectionHeading(title: "Branches", subtitle: "Latest run on each branch")
                        VStack(spacing: 0) {
                            ForEach(card.branches) { item in
                                NavigationLink(value: AppRoute.build(item.latestBuild.id)) {
                                    BranchSummaryRow(build: item.latestBuild).padding(18).contentShape(.rect)
                                }.buttonStyle(.plain)
                                if item.id != card.branches.last?.id { Divider().padding(.leading, 18) }
                            }
                        }.background(RunTheme.surface, in: .rect(cornerRadius: 24))
                    }
                    HStack {
                        RunSectionHeading(title: "Recent runs")
                        Spacer()
                        Menu {
                            Button("All branches") { branch = "" }
                            ForEach(card.branches) { item in Button(item.name) { branch = item.name } }
                        } label: {
                            Label(branch.isEmpty ? "All branches" : branch, systemImage: "line.3.horizontal.decrease")
                                .font(.caption.weight(.semibold)).lineLimit(1)
                                .frame(minHeight: 44).contentShape(.rect)
                        }.accessibilityLabel("Filter branch: \(branch.isEmpty ? "All branches" : branch)")
                    }
                    RunFilterBar(selection: $filter)
                    if runs.isEmpty {
                        ContentUnavailableView(card.builds.isEmpty ? "Waiting for your first run" : "No matching runs", systemImage: "arrow.triangle.branch", description: Text(card.builds.isEmpty ? "Recent runs will appear after this project syncs." : "Try another branch, status, or search."))
                    } else {
                        ForEach(runs) { build in
                            NavigationLink(value: AppRoute.build(build.id)) { BuildRow(build: build).runCard().contentShape(.rect) }.buttonStyle(.plain)
                        }
                    }
                } else {
                    ContentUnavailableView("Project unavailable", systemImage: "folder.badge.questionmark", description: Text("This project may have been disconnected. Return to Projects to choose another."))
                }
            }.padding(20).padding(.bottom, 24)
        }
        .background(RunTheme.canvas)
        .navigationTitle("Project").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Branch or commit")
        .toolbar {
            if let project, project.provider == .circleci, project.isWatched {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Run pipeline", systemImage: "play") { deployment = DeploymentSelection(projectID: project.id, branch: branch) }
                        .disabled(store.isOffline).accessibilityIdentifier("runPipeline")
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
