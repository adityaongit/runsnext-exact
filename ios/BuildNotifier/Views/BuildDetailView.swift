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
                    summary(detail)
                    if let localError { errorSection(localError) }
                    if !detail.jobs.isEmpty {
                        Section("Workflow jobs") {
                            ForEach(detail.jobs) { job in
                                jobRow(job, canApprove: detail.availableActions.contains("approve"))
                            }
                        }
                    }
                    metadata(detail)
                    if detail.summary.isActive { liveActivity(detail) }
                    actions(detail)
                }
                .listStyle(.insetGrouped)
                .refreshable { await load() }
            } else if loading {
                ProgressView("Loading run…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Run unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(localError ?? "We couldn’t load this run. Try refreshing it.")
                } actions: {
                    Button("Try again") { Task { await load() } }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Run details")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: buildID) { await load() }
        .onChange(of: store.updatedAt) { _, _ in Task { await load() } }
        .confirmationDialog(pendingAction.map { "\($0.title) this run?" } ?? "Run action", isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }), titleVisibility: .visible) {
            if let action = pendingAction {
                Button(action.title, role: action.action == "cancel" ? .destructive : nil) {
                    pendingAction = nil
                    Task { await perform(action) }
                }
            }
        } message: {
            if let detail {
                Text("\(detail.projectName)\nBranch: \(detail.branch)\nEnvironment: \(detail.environment ?? "provider default")")
            }
        }
    }

    // MARK: - Run information

    private func summary(_ detail: BuildDetail) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(detail.projectName).font(.headline).accessibilityAddTraits(.isHeader)
                Label(detail.branch, systemImage: "arrow.triangle.branch")
                    .font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                StatusLabel(status: detail.status)
            }
            .padding(.vertical, 4)
            LabeledContent(detail.summary.isActive ? "Elapsed" : "Duration") {
                duration(detail).monospacedDigit()
            }
        } footer: {
            HStack(spacing: 8) {
                FreshnessView(date: detail.updatedAt, offline: stale)
                if loading { ProgressView().controlSize(.mini).accessibilityLabel("Refreshing run") }
            }
        }
    }

    @ViewBuilder
    private func duration(_ detail: BuildDetail) -> some View {
        if let start = detail.startedAt {
            if let end = detail.finishedAt {
                Text(end.timeIntervalSince(start).formattedDuration)
            } else if detail.summary.isActive {
                Text(start, style: .timer)
            } else {
                Text("—").accessibilityLabel("Duration unavailable")
            }
        } else {
            Text("—").accessibilityLabel("Duration unavailable")
        }
    }

    private func jobRow(_ job: BuildJob, canApprove: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(job.name)
                    Spacer(minLength: 16)
                    StatusLabel(status: job.status, compact: true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(job.name)
                    StatusLabel(status: job.status, compact: true)
                }
            }
            if let approvalID = job.approvalRequestId, job.status == "approval", canApprove {
                Button("Approve job", systemImage: "checkmark") {
                    pendingAction = PendingBuildAction(action: "approve", approvalRequestID: approvalID)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Approve \(job.name)")
                .disabled(stale || performing)
            }
        }
        .padding(.vertical, 4)
    }

    private func metadata(_ detail: BuildDetail) -> some View {
        Section("Run information") {
            LabeledContent("Provider", value: detail.provider.title)
            if let environment = detail.environment { LabeledContent("Environment", value: environment) }
            if let author = detail.author { LabeledContent("Author", value: author) }
            if let commit = detail.commit {
                LabeledContent("Commit") {
                    Text(String(commit.prefix(12))).font(.body.monospaced()).textSelection(.enabled)
                }
            }
            if let start = detail.startedAt {
                LabeledContent("Started") { Text(start, format: .dateTime.month().day().hour().minute()) }
            }
            if let url = detail.summary.safeURL {
                Link(destination: url) { Label("Open in \(detail.provider.title)", systemImage: "arrow.up.right.square") }
            }
        }
    }

    // MARK: - Run controls

    private func liveActivity(_ detail: BuildDetail) -> some View {
        Section {
            Button("Follow on Lock Screen", systemImage: "waveform.path") {
                do {
                    if store.configuration.isDemo {
                        throw APIError(code: "demo", message: "Live Activities require a connected account and a running build.", status: 0)
                    }
                    try store.liveActivities.start(detail.summary)
                    store.notice = "Live Activity started. Updates will appear on your Lock Screen."
                } catch { store.report(error) }
            }
            .disabled(stale)
        } header: {
            Text("Live Activity")
        } footer: {
            Text("Follow progress from your Lock Screen and Dynamic Island.")
        }
    }

    @ViewBuilder
    private func actions(_ detail: BuildDetail) -> some View {
        let available = detail.availableActions.filter { $0 == "retry" || $0 == "cancel" }
        if !available.isEmpty {
            Section {
                ForEach(available, id: \.self) { action in
                    Button(role: action == "cancel" ? .destructive : nil) {
                        pendingAction = PendingBuildAction(action: action, approvalRequestID: nil)
                    } label: {
                        Label("\(action.capitalized) run", systemImage: action == "retry" ? "arrow.clockwise" : "stop.circle")
                    }
                    .disabled(stale || performing)
                }
                if performing { ProgressView("Sending request…") }
            } header: {
                Text("Run controls")
            } footer: {
                Text(stale ? "Refresh this run to use its controls." : "You’ll review the project and branch before confirming.")
            }
        }
        if let failedAction {
            Section {
                Button("Retry \(failedAction.title.lowercased()) request") { Task { await perform(failedAction) } }
                    .disabled(stale || performing)
            } footer: {
                Text("The original request ID is reused to prevent a duplicate action.")
            }
        }
    }

    private func errorSection(_ message: String) -> some View {
        Section {
            Text(message).foregroundStyle(.secondary)
            Button("Refresh run", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(loading)
        } header: {
            Label("Couldn’t complete the request", systemImage: "exclamationmark.circle")
        }
    }

    // MARK: - Requests

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await store.detail(buildID)
            guard !Task.isCancelled else { return }
            detail = result.0
            stale = result.1
            localError = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            stale = detail != nil
            localError = error.localizedDescription
        }
    }

    private func perform(_ action: PendingBuildAction) async {
        guard !performing, !stale else { return }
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

extension TimeInterval {
    var formattedDuration: String {
        let seconds = max(0, Int(self))
        return seconds >= 3600 ? "\(seconds / 3600)h \((seconds % 3600) / 60)m" : "\(seconds / 60)m \(seconds % 60)s"
    }
}

#if DEBUG
#Preview("Approval run") {
    NavigationStack { BuildDetailView(buildID: "circleci:demo-approval") }
        .environment(AppStore.preview())
}

#Preview("Running · large text") {
    NavigationStack { BuildDetailView(buildID: "circleci:demo-running") }
        .environment(AppStore.preview())
        .environment(\.dynamicTypeSize, .accessibility2)
}
#endif
