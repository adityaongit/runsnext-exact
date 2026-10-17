import SwiftUI

struct DeployView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var projectID: String
    @State private var branch: String
    @State private var environment = ""
    @State private var confirming = false
    @State private var deploying = false
    @State private var error: String?
    @State private var requestKey = UUID().uuidString
    @State private var requestAttempted = false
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
                    Picker("Project", selection: $projectID) {
                        Text("Choose a project").tag("")
                        ForEach(projects) { Text($0.name).tag($0.id) }
                    }
                    TextField("Branch name", text: $branch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .branch)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .environment }
                        .accessibilityLabel("Branch name")
                } header: {
                    Text("Pipeline")
                } footer: {
                    Text("Run a pipeline using this branch’s CircleCI configuration and your connected account.")
                }
                .disabled(deploying || requestAttempted)

                Section {
                    TextField("Environment (optional)", text: $environment)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .environment)
                        .submitLabel(.done)
                        .onSubmit { focusedField = nil }
                        .accessibilityLabel("Environment, optional")
                } footer: {
                    Text("Only set this if the pipeline accepts an env parameter. Leave it blank to use the provider default.")
                }
                .disabled(deploying || requestAttempted)

                if projects.isEmpty {
                    Section {
                        Text("Watch a CircleCI project in Manage projects to run its pipeline.")
                            .foregroundStyle(.secondary)
                    }
                }
                if let error {
                    Section("Request not confirmed") {
                        Text(error).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        focusedField = nil
                        confirming = true
                    } label: {
                        HStack(spacing: 10) {
                            if deploying { ProgressView() }
                            Label(deploying ? "Requesting pipeline…" : requestAttempted ? "Retry pipeline request" : "Review pipeline", systemImage: "play")
                        }
                    }
                    .disabled(!canReview)
                } footer: {
                    if requestAttempted {
                        Text("Retrying reuses the original request ID to prevent a duplicate pipeline.")
                    } else {
                        Text("You’ll review the project and branch before confirming.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Run pipeline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(deploying)
                }
            }
            .interactiveDismissDisabled(deploying)
            .task { await store.loadSettings() }
            .confirmationDialog("Run this pipeline?", isPresented: $confirming, titleVisibility: .visible) {
                Button(requestAttempted ? "Retry pipeline request" : "Run pipeline") { Task { await deploy() } }
            } message: {
                Text("Project: \(project?.name ?? "")\nBranch: \(branch)\nEnvironment: \(environment.isEmpty ? "provider default" : environment)")
            }
        }
    }

    private func deploy() async {
        guard let project, !deploying else { return }
        deploying = true
        requestAttempted = true
        defer { deploying = false }
        do {
            _ = try await store.deploy(project: project, branch: branch, environment: environment, key: requestKey)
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
