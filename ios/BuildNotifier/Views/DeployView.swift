import SwiftUI

struct DeployView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var projectID = ""
    @State private var branch = ""
    @State private var environment = ""
    @State private var confirming = false
    @State private var deploying = false
    @State private var error: String?
    @State private var requestKey = UUID().uuidString
    @State private var requestAttempted = false
    private var projects: [ProjectSummary] { store.projects.filter { $0.provider == .circleci && $0.isWatched } }
    private var project: ProjectSummary? { projects.first { $0.id == projectID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Run a CircleCI pipeline for a branch. If your pipeline accepts an env parameter, you can choose it below.")
                        .foregroundStyle(.secondary)
                }
                Section("Deployment") {
                    Picker("Project", selection: $projectID) {
                        Text("Choose a project").tag("")
                        ForEach(projects) { Text($0.name).tag($0.id) }
                    }
                    TextField("Branch name", text: $branch).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Environment (optional)", text: $environment).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                .disabled(deploying || requestAttempted)
                if projects.isEmpty {
                    Section { Text("Watch a CircleCI project in Settings to deploy a branch.").foregroundStyle(.secondary) }
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                Section {
                    Button(deploying ? "Requesting deployment…" : requestAttempted ? "Retry deployment request" : "Review deployment") {
                        confirming = true
                    }
                    .disabled(deploying || project == nil || branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    if requestAttempted { Text("Retrying uses the same request ID so an uncertain response cannot create a duplicate pipeline.") }
                }
            }
            .navigationTitle("Deploy a branch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(deploying) } }
            .interactiveDismissDisabled(deploying)
            .task { await store.loadSettings() }
            .confirmationDialog("Deploy this branch?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Deploy branch") { Task { await deploy() } }
            } message: {
                Text("Project: \(project?.name ?? "")\nBranch: \(branch)\nEnvironment: \(environment.isEmpty ? "provider default" : environment)")
            }
        }
    }

    private func deploy() async {
        guard let project else { return }
        deploying = true
        requestAttempted = true
        defer { deploying = false }
        do {
            _ = try await store.deploy(project: project, branch: branch, environment: environment, key: requestKey)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
