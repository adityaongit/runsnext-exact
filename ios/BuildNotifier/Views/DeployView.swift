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
                introduction
                Section {
                    Picker(selection: $projectID) {
                        Text("Choose a project").tag("")
                        ForEach(projects) { Text($0.name).tag($0.id) }
                    } label: {
                        Label("Project", systemImage: "square.stack.3d.up")
                    }
                    .pickerStyle(.menu)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Branch", systemImage: "arrow.triangle.branch")
                            .font(.subheadline.weight(.medium))
                        TextField("e.g. develop", text: $branch)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                            .focused($focusedField, equals: .branch)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .environment }
                            .accessibilityLabel("Branch name")
                    }
                    .padding(.vertical, 8)
                } header: {
                    Text("Pipeline")
                } footer: {
                    Text("The pipeline uses this branch’s CircleCI configuration.")
                }
                .disabled(deploying || requestAttempted)
                .listRowBackground(RunTheme.surface)

                Section {
                    TextField("Provider default", text: $environment)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .environment)
                        .submitLabel(.done)
                        .onSubmit { focusedField = nil }
                        .accessibilityLabel("Environment, optional")
                } header: {
                    Text("Environment · optional")
                } footer: {
                    Text("Only set this if the pipeline accepts an env parameter. Leave it blank to use the provider default.")
                }
                .disabled(deploying || requestAttempted)
                .listRowBackground(RunTheme.surface)

                if projects.isEmpty {
                    Section {
                        Label {
                            Text("Watch a CircleCI project in Manage projects to run its pipeline.")
                        } icon: {
                            Image(systemName: "square.stack.3d.up.slash")
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .listRowBackground(RunTheme.surface)
                }
                if let error {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Request not confirmed", systemImage: "exclamationmark.circle")
                                .font(.subheadline.weight(.semibold))
                            Text(error).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(RunTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(RunTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { reviewControl }
            .tint(RunTheme.accent)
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

    private var introduction: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "play.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RunTheme.accent)
                    .frame(width: 48, height: 48)
                    .background(RunTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true)
                Text("Start the next run")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Choose a branch. Review the details. Run it with your connected CircleCI account.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    private var reviewControl: some View {
        VStack(spacing: 10) {
            if requestAttempted {
                Text("Retrying reuses the original request ID to prevent a duplicate pipeline.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                focusedField = nil
                confirming = true
            } label: {
                HStack(spacing: 10) {
                    if deploying { ProgressView().tint(.white) }
                    Text(deploying ? "Requesting pipeline…" : requestAttempted ? "Retry pipeline request" : "Review pipeline")
                        .fontWeight(.semibold)
                    if !deploying { Image(systemName: "arrow.right") }
                }
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.glassProminent)
            .disabled(!canReview)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(.bar)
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
    let store = AppStore(configuration: .init(baseURL: nil, privacyURL: nil, supportURL: nil, pushEnvironment: "sandbox", isDemo: true))
    store.projects = DemoData.projects
    return DeployView(projectID: DemoData.projects[0].id, branch: "develop")
        .environment(store)
        .preferredColorScheme(.dark)
}
#endif
