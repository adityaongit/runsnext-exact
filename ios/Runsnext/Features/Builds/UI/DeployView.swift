import RunsnextClient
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
                    Picker("Project", selection: $projectID) {
                        Text("Choose a project").tag("")
                        ForEach(projects) { project in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(project.name).foregroundStyle(.primary)
                                if let repository = project.repository, !repository.isEmpty {
                                    Text(repository).font(.subheadline).foregroundStyle(Color.secondaryText)
                                }
                                if let connection = connectionLabel(for: project) {
                                    Text(connection).font(.caption).foregroundStyle(Color.secondaryText)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                            .tag(project.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    TextField("Branch name", text: $branch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .branch)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .environment }
                        .accessibilityLabel("Branch name")
                } header: {
                    Text("Pipeline").foregroundStyle(Color.secondaryText)
                } footer: {
                    Text("Run a pipeline using this branch’s CircleCI configuration and your connected account.")
                        .foregroundStyle(Color.secondaryText)
                }
                .disabled(deploying || request != nil)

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
                        .foregroundStyle(Color.secondaryText)
                }
                .disabled(deploying || request != nil)

                if projects.isEmpty {
                    Section {
                        Text("Watch a CircleCI project in Manage projects to run its pipeline.")
                            .foregroundStyle(Color.secondaryText)
                    }
                }
                if let error {
                    Section {
                        Text(error).foregroundStyle(Color.secondaryText)
                    } header: { Text("Request not confirmed").foregroundStyle(Color.secondaryText) }
                }
                Section {
                    Button {
                        focusedField = nil
                        confirming = true
                    } label: {
                        HStack(spacing: 8) {
                            if deploying { ProgressView() }
                            Label(deploying ? "Requesting pipeline…" : request != nil ? "Retry pipeline request" : "Review pipeline", systemImage: "play")
                        }
                    }
                    .disabled(!canReview)
                } footer: {
                    if request != nil {
                        Text("Retrying reuses the original request ID to prevent a duplicate pipeline.")
                            .foregroundStyle(Color.secondaryText)
                    } else {
                        Text("You’ll review the project and branch before confirming.")
                            .foregroundStyle(Color.secondaryText)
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
                Button(request != nil ? "Retry pipeline request" : "Run pipeline") { Task { await deploy() } }
            } message: {
                Text(confirmationSummary)
            }
        }
    }

    private func connectionLabel(for project: ProjectSummary) -> String? {
        store.connections.first { $0.id == project.connectionId }?.label
    }

    private var confirmationSummary: String {
        var details = ["Project: \(project?.name ?? "")"]
        if let project {
            if let repository = project.repository, !repository.isEmpty { details.append("Repository: \(repository)") }
            if let connection = connectionLabel(for: project) { details.append("Connection: \(connection)") }
        }
        details.append("Branch: \(branch)")
        details.append("Environment: \(environment.isEmpty ? "provider default" : environment)")
        return details.joined(separator: "\n")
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
