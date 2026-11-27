import RunsnextClient
import RunsnextDesign
import SwiftUI

/// Starts a pipeline on a branch after a review. The Mac workspace's sheet asks the same
/// questions in the same words, from `PipelineCopy`.
struct DeployView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var projectID: String
    @State private var branch: String
    @State private var environment = ""
    @State private var confirming = false
    @State private var deploying = false
    @State private var error: String?
    @State private var request: PipelineRequest?
    @FocusState private var focusedField: Field?

    private enum Field { case branch, environment }
    private var projects: [ProjectSummary] { store.projects.filter { $0.provider == .circleci && $0.isWatched } }
    private var project: ProjectSummary? { projects.first { $0.id == projectID } }
    private var canReview: Bool { !deploying && project != nil && !branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(projectID: String = "", branch: String = "") {
        _projectID = State(initialValue: projectID)
        _branch = State(initialValue: branch)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(PipelineCopy.projectField, selection: $projectID) {
                        Text("Choose a project").tag("")
                        ForEach(projects) { project in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(project.name).font(RunType.rowTitle).foregroundStyle(Palette.text)
                                if let repository = project.repository, !repository.isEmpty {
                                    Text(repository).font(RunType.rowMeta).foregroundStyle(Palette.textSecondary)
                                }
                                if let connection = connectionLabel(for: project) {
                                    Text(connection).font(RunType.rowMeta).foregroundStyle(Palette.textMuted)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                            .tag(project.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    TextField(PipelineCopy.branchField, text: $branch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .branch)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .environment }
                        .accessibilityLabel(PipelineCopy.branchField)
                } header: {
                    Text("Pipeline")
                } footer: {
                    Text(PipelineCopy.pipelineHelp)
                        .foregroundStyle(Color.secondaryText)
                }
                .font(RunType.rowBody)
                .disabled(deploying || request != nil)

                Section {
                    TextField(PipelineCopy.environmentField, text: $environment)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .environment)
                        .submitLabel(.done)
                        .onSubmit { focusedField = nil }
                        .accessibilityLabel("Environment, optional")
                } footer: {
                    Text(PipelineCopy.environmentHelp)
                        .foregroundStyle(Color.secondaryText)
                }
                .font(RunType.rowBody)
                .disabled(deploying || request != nil)

                if projects.isEmpty {
                    Section {
                        Text("Watch a CircleCI project in Manage projects to run its pipeline.")
                            .font(RunType.rowBody)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                if let error {
                    Section {
                        Text(error).font(RunType.rowBody).foregroundStyle(Palette.textSecondary)
                    } header: { Text("Request not confirmed") }
                }
                Section {
                    Button {
                        focusedField = nil
                        confirming = true
                    } label: {
                        HStack(spacing: 8) {
                            if deploying { ProgressView() }
                            Label(deploying ? PipelineCopy.requesting : request != nil ? PipelineCopy.retryRequest : PipelineCopy.review, systemImage: "play")
                        }
                    }
                    .font(RunType.rowBody.weight(.semibold))
                    .disabled(!canReview)
                } footer: {
                    if request != nil {
                        Text(PipelineCopy.retryHelp)
                            .foregroundStyle(Color.secondaryText)
                    } else {
                        Text(PipelineCopy.reviewHelp)
                            .foregroundStyle(Color.secondaryText)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .listSectionSpacing(.compact)
            .navigationTitle(PipelineCopy.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(deploying)
                }
            }
            .interactiveDismissDisabled(deploying)
            .task { await store.loadSettings() }
            .confirmationDialog(PipelineCopy.confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
                Button(request != nil ? PipelineCopy.retryRequest : PipelineCopy.title) { Task { await deploy() } }
            } message: {
                Text(confirmationSummary)
            }
        }
    }

    private func connectionLabel(for project: ProjectSummary) -> String? {
        store.connections.first { $0.id == project.connectionId }?.label
    }

    private var confirmationSummary: String {
        guard let project else { return "" }
        return ActionPromptCopy.runPipeline(project: project, connection: connectionLabel(for: project),
                                            branch: branch, environment: environment).message
    }

    private func deploy() async {
        guard let project, !deploying else { return }
        deploying = true
        let pending = request ?? PipelineRequest(projectID: project.id, branch: branch, environment: environment)
        request = pending
        defer { deploying = false }
        do {
            _ = try await store.deploy(pending)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

#if DEBUG
#Preview("Run pipeline") {
    DeployView(projectID: DemoData.projects[0].id, branch: "develop")
        .environment(AppStore.preview())
}
#endif
