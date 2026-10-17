import SwiftUI
import BuildNotifierCore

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
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        summary(detail)
                        if let localError { errorCard(localError) }
                        if !detail.jobs.isEmpty { workflow(detail) }
                        metadata(detail)
                        if detail.summary.isActive { liveActivity(detail) }
                        actions(detail)
                    }
                    .padding(20)
                    .padding(.bottom, 16)
                }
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
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(.glassProminent)
                }
            }
        }
        .background(RunTheme.canvas)
        .tint(RunTheme.accent)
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

    // MARK: - Summary

    private func summary(_ detail: BuildDetail) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 9) {
                Label(detail.provider.title, systemImage: detail.provider.symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(detail.projectName)
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Label {
                    Text(detail.branch).textSelection(.enabled)
                } icon: {
                    Image(systemName: "arrow.triangle.branch")
                }
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            card {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        statusMetric(detail)
                        Spacer(minLength: 16)
                        durationMetric(detail)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        statusMetric(detail)
                        durationMetric(detail)
                    }
                }
            }
            HStack(alignment: .top, spacing: 10) {
                FreshnessView(date: detail.updatedAt, offline: stale)
                Spacer(minLength: 0)
                if loading { ProgressView().controlSize(.mini).accessibilityLabel("Refreshing run") }
            }
        }
    }

    private func statusMetric(_ detail: BuildDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("STATUS").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
            StatusLabel(status: detail.status).fixedSize(horizontal: true, vertical: false)
        }
    }

    private func durationMetric(_ detail: BuildDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(detail.summary.isActive ? "ELAPSED" : "DURATION")
                .font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
            Group {
                if let start = detail.startedAt {
                    if let end = detail.finishedAt {
                        Text(end.timeIntervalSince(start).formattedDuration)
                    } else if detail.summary.isActive {
                        Text(start, style: .timer)
                    } else {
                        Text("—").accessibilityLabel("Duration unavailable")
                    }
                } else { Text("—") }
            }
            .font(.title3.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Workflow

    private func workflow(_ detail: BuildDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle("Workflow")
                Spacer()
                Text("\(detail.jobs.count) jobs").font(.subheadline).foregroundStyle(.secondary)
            }
            card {
                VStack(spacing: 0) {
                    ForEach(Array(detail.jobs.enumerated()), id: \.element.id) { index, job in
                        jobRow(job, isLast: index == detail.jobs.count - 1, canApprove: detail.availableActions.contains("approve"))
                    }
                }
            }
        }
    }

    private func jobRow(_ job: BuildJob, isLast: Bool, canApprove: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 6) {
                Image(systemName: jobStatus(job).iconName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(jobColor(job))
                    .frame(width: 32, height: 32)
                    .background(jobColor(job).opacity(0.12), in: Circle())
                if !isLast {
                    Rectangle().fill(.quaternary).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(job.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                StatusLabel(status: job.status, compact: true)
                if let approvalID = job.approvalRequestId, job.status == "approval", canApprove {
                    Button {
                        pendingAction = PendingBuildAction(action: "approve", approvalRequestID: approvalID)
                    } label: {
                        Label("Approve job", systemImage: "checkmark").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityLabel("Approve \(job.name)")
                    .disabled(stale || performing)
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
            .padding(.bottom, isLast ? 4 : 26)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func jobStatus(_ job: BuildJob) -> BuildStatus {
        BuildStatus(from: job.status == "approval" ? "on_hold" : job.status)
    }

    private func jobColor(_ job: BuildJob) -> Color {
        switch jobStatus(job).color {
        case "green": .green
        case "red": .red
        case "orange", "yellow": .orange
        case "blue": RunTheme.accent
        default: .secondary
        }
    }

    // MARK: - Context and actions

    private func metadata(_ detail: BuildDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Run information")
            card {
                VStack(alignment: .leading, spacing: 16) {
                    if let environment = detail.environment { metadataRow("Environment", value: environment, symbol: "square.stack.3d.up") }
                    if let author = detail.author { metadataRow("Author", value: author, symbol: "person") }
                    if let commit = detail.commit { metadataRow("Commit", value: String(commit.prefix(12)), symbol: "number", monospaced: true) }
                    if let start = detail.startedAt {
                        metadataRow("Started", value: start.formatted(date: .abbreviated, time: .shortened), symbol: "clock")
                    }
                    if detail.environment == nil, detail.author == nil, detail.commit == nil, detail.startedAt == nil {
                        Text("Run information hasn’t arrived from the provider yet.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let url = detail.summary.safeURL {
                        Divider()
                        Link(destination: url) {
                            Label("Open in \(detail.provider.title)", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 28)
                        }
                    }
                }
            }
        }
    }

    private func metadataRow(_ title: String, value: String, symbol: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(monospaced ? .subheadline.monospaced() : .subheadline).textSelection(.enabled)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func liveActivity(_ detail: BuildDetail) -> some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                Label("Keep this run close", systemImage: "waveform.path").font(.headline)
                Text("Follow progress from your Lock Screen and Dynamic Island.").font(.subheadline).foregroundStyle(.secondary)
                Button("Follow on Lock Screen", systemImage: "plus") {
                    do {
                        if store.configuration.isDemo {
                            throw APIError(code: "demo", message: "Live Activities require a connected account and a running build.", status: 0)
                        }
                        try store.liveActivities.start(detail.summary)
                        store.notice = "Live Activity started. Updates will appear on your Lock Screen."
                    } catch { store.report(error) }
                }
                .buttonStyle(.glass)
                .disabled(stale)
            }
        }
    }

    @ViewBuilder
    private func actions(_ detail: BuildDetail) -> some View {
        let available = detail.availableActions.filter { $0 == "retry" || $0 == "cancel" }
        if !available.isEmpty || failedAction != nil {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Run controls")
                ForEach(available, id: \.self) { action in
                    Button(role: action == "cancel" ? .destructive : nil) {
                        pendingAction = PendingBuildAction(action: action, approvalRequestID: nil)
                    } label: {
                        Label("\(action.capitalized) run", systemImage: action == "retry" ? "arrow.clockwise" : "stop.circle")
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }
                    .buttonStyle(.glass)
                    .disabled(stale || performing)
                }
                Text(stale ? "Refresh this run to use its controls." : "You’ll review the project and branch before confirming.")
                    .font(.caption).foregroundStyle(.secondary)
                if let failedAction {
                    Button("Retry \(failedAction.title.lowercased()) request") { Task { await perform(failedAction) } }
                        .buttonStyle(.glassProminent)
                        .disabled(stale || performing)
                    Text("The original request ID is reused to prevent a duplicate action.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if performing { ProgressView("Sending request…").font(.subheadline) }
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Couldn’t complete the request", systemImage: "exclamationmark.circle").font(.subheadline.weight(.semibold))
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                Button("Refresh run") { Task { await load() } }.buttonStyle(.glass).disabled(loading)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .background(RunTheme.surface, in: RoundedRectangle(cornerRadius: 24))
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
        .environment(AppStore(configuration: .init(baseURL: nil, privacyURL: nil, supportURL: nil, pushEnvironment: "sandbox", isDemo: true)))
        .preferredColorScheme(.dark)
}

#Preview("Running · large text") {
    NavigationStack { BuildDetailView(buildID: "circleci:demo-running") }
        .environment(AppStore(configuration: .init(baseURL: nil, privacyURL: nil, supportURL: nil, pushEnvironment: "sandbox", isDemo: true)))
        .environment(\.dynamicTypeSize, .accessibility2)
}
#endif
