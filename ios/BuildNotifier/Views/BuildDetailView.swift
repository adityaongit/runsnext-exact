import SwiftUI

private struct PendingBuildAction: Identifiable {
    let id = UUID().uuidString
    let action: String
    let approvalRequestID: String?
    var title: String { action.capitalized }
}

struct BuildDetailView: View {
    @Environment(AppStore.self) private var store
    let buildID: String
    @State private var detail: BuildDetail?
    @State private var stale = false
    @State private var loading = false
    @State private var localError: String?
    @State private var pendingAction: PendingBuildAction?
    @State private var failedAction: PendingBuildAction?
    @State private var performing = false

    var body: some View {
        Group {
            if let detail {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 14) {
                            Label(detail.provider.title, systemImage: detail.provider.symbol).font(.subheadline).foregroundStyle(.secondary)
                            Text(detail.branch).font(.title2.weight(.bold)).textSelection(.enabled)
                            StatusLabel(status: detail.status)
                            FreshnessView(date: detail.updatedAt, offline: stale)
                        }.padding(.vertical, 10)
                    }
                    Section("Build") {
                        if let environment = detail.environment { LabeledContent("Environment", value: environment) }
                        if let author = detail.author { LabeledContent("Author", value: author) }
                        if let commit = detail.commit { LabeledContent("Commit") { Text(String(commit.prefix(12))).font(.callout.monospaced()).textSelection(.enabled) } }
                        if let start = detail.startedAt {
                            LabeledContent("Started") { Text(start, format: .dateTime.month().day().hour().minute()) }
                            LabeledContent("Duration") {
                                if let end = detail.finishedAt { Text(end.timeIntervalSince(start).formattedDuration) }
                                else { Text(start, style: .timer).monospacedDigit() }
                            }
                        }
                        if let url = detail.summary.safeURL { Link(destination: url) { Label("Open in \(detail.provider.title)", systemImage: "arrow.up.right.square") } }
                    }
                    if !detail.jobs.isEmpty {
                        Section("Workflow jobs") {
                            ForEach(detail.jobs) { job in
                                jobRow(job, canApprove: detail.availableActions.contains("approve"))
                            }
                        }
                    }
                    if detail.summary.isActive {
                        Section {
                            Button("Follow on Lock Screen", systemImage: "waveform.path") {
                                do {
                                    if store.configuration.isDemo { throw APIError(code: "demo", message: "Live Activities require a connected account and a running build.", status: 0) }
                                    try store.liveActivities.start(detail.summary)
                                    store.notice = "Live Activity started. Updates will appear on your Lock Screen."
                                } catch { store.report(error) }
                            }.disabled(stale)
                        }
                    }
                    if !detail.availableActions.isEmpty {
                        Section {
                            ForEach(detail.availableActions.filter { $0 == "retry" || $0 == "cancel" }, id: \.self) { action in
                                Button(role: action == "cancel" ? .destructive : nil) {
                                    pendingAction = PendingBuildAction(action: action, approvalRequestID: nil)
                                } label: { Label("\(action.capitalized) build", systemImage: action == "retry" ? "arrow.clockwise" : "stop.circle") }
                                .disabled(stale || performing)
                            }
                        } header: { Text("Actions") } footer: {
                            Text(stale ? "Refresh to use build actions." : "Actions use your connected provider account and its current permissions.")
                        }
                    }
                    if let failedAction {
                        Section {
                            Button("Retry \(failedAction.title.lowercased()) request") { Task { await perform(failedAction) } }
                                .disabled(performing)
                        } footer: { Text("This reuses the original request ID to prevent duplicate actions after a connection failure.") }
                    }
                    if let localError { Section { Text(localError).foregroundStyle(.red) } }
                }
            } else if loading { ProgressView("Loading build…") }
            else {
                ContentUnavailableView {
                    Label("Build unavailable", systemImage: "exclamationmark.triangle")
                } description: { Text(localError ?? "Pull to refresh or try again.") }
                actions: { Button("Try again") { Task { await load() } }.buttonStyle(.glassProminent) }
            }
        }
        .navigationTitle(detail?.projectName ?? "Build")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: buildID) { await load() }
        .refreshable { await load() }
        .onChange(of: store.updatedAt) { _, _ in Task { await load() } }
        .confirmationDialog(pendingAction.map { "\($0.title) build?" } ?? "Build action", isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }), titleVisibility: .visible) {
            if let action = pendingAction {
                Button(action.title, role: action.action == "cancel" ? .destructive : nil) {
                    pendingAction = nil
                    Task { await perform(action) }
                }
            }
        } message: {
            if let detail { Text("\(detail.projectName)\nBranch: \(detail.branch)\nEnvironment: \(detail.environment ?? "provider default")") }
        }
    }

    private func jobRow(_ job: BuildJob, canApprove: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(job.name)
                Spacer()
                StatusLabel(status: job.status, compact: true)
            }
            if let approvalID = job.approvalRequestId, job.status == "approval", canApprove {
                Button("Approve \(job.name)") {
                    pendingAction = PendingBuildAction(action: "approve", approvalRequestID: approvalID)
                }
                .buttonStyle(.glass)
                .disabled(stale || performing)
            }
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await store.detail(buildID)
            detail = result.0
            stale = result.1
            localError = nil
        } catch { localError = error.localizedDescription }
    }

    private func perform(_ action: PendingBuildAction) async {
        performing = true
        defer { performing = false }
        do {
            _ = try await store.perform(action.action, buildID: buildID, approvalRequestID: action.approvalRequestID, key: action.id)
            failedAction = nil
            await load()
        } catch {
            localError = error.localizedDescription
            failedAction = action
        }
    }
}

private extension TimeInterval {
    var formattedDuration: String {
        let seconds = max(0, Int(self))
        return seconds >= 3600 ? "\(seconds / 3600)h \((seconds % 3600) / 60)m" : "\(seconds / 60)m \(seconds % 60)s"
    }
}
