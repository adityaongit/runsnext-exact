import RunsnextClient
import SwiftUI
import UIKit

struct BuildDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let buildID: String
    @State private var detail: BuildDetail?
    @State private var stale = false
    @State private var reload = AsyncReload<(BuildDetail, Bool)>()
    private var loading: Bool { reload.isLoading }
    @State private var localError: String?
    @State private var pendingAction: WorkflowActionRequest?
    @State private var failedAction: WorkflowActionRequest?
    @State private var performing = false
    @State private var updatingAutoApprove = false
    @State private var copiedBranch = false

    var body: some View {
        Group {
            if let detail {
                List {
                    summary(detail)
                    if let localError { errorSection(localError) }
                    if !detail.jobs.isEmpty {
                        Section {
                            ForEach(detail.jobs) { job in
                                jobRow(job, canApprove: detail.availableActions.contains("approve"))
                            }
                        } header: { Text("Workflow jobs").foregroundStyle(Color.secondaryText) }
                    }
                    metadata(detail)
                    if detail.summary.isActive && !store.configuration.isDemo
                        && (detail.summary.canArmAutoApprove || detail.summary.autoApproveArmed == true
                            || store.armedBuildIDs.contains(detail.summary.id)) {
                        autoApproveSection(detail)
                    }
                    if detail.summary.isActive { liveActivity(detail) }
                    actions(detail)
                }
                .listStyle(.insetGrouped)
                .refreshable { await load(force: true) }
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
        .task(id: buildID) { await load(force: true) }
        .onDisappear { reload.invalidate() }
        .onChange(of: store.buildSummary(buildID)) { _, _ in
            Task { if store.isSceneActive { await load(force: true) } }
        }
        .onChange(of: store.isSceneActive) { _, active in
            if !active { reload.invalidate() }
            else if detail == nil { Task { await load() } }
        }
        .confirmationDialog(pendingAction.map { "\($0.title) this run?" } ?? "Run action", isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }), titleVisibility: .visible) {
            if let action = pendingAction {
                Button(action.title, role: action.action == .cancel ? .destructive : nil) {
                    pendingAction = nil
                    Task { await perform(action) }
                }
            }
        } message: {
            if let detail {
                Text("\(detail.summary.projectName)\nBranch: \(detail.summary.branch)\nEnvironment: \(detail.summary.environment ?? "provider default")")
            }
        }
    }

    // MARK: - Run information

    private func summary(_ detail: BuildDetail) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(detail.summary.projectName)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Label {
                    Text(detail.summary.branch)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } icon: {
                    Image(systemName: "arrow.triangle.branch").accessibilityHidden(true)
                }
                .font(.subheadline)
                .foregroundStyle(Color.secondaryText)
                if let message = detail.summary.commitMessage, !message.isEmpty {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                StatusLabel(status: detail.summary.status)
            }
            .padding(.vertical, 4)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            informationRow(detail.summary.isActive ? "Elapsed" : "Duration") {
                BuildDurationView(build: detail.summary, showsAwaitingStart: false).monospacedDigit()
            }
        } footer: {
            HStack(spacing: 8) {
                FreshnessView(date: detail.summary.updatedAt, offline: stale)
                if loading { ProgressView().controlSize(.mini).accessibilityLabel("Refreshing run") }
            }
        }
    }

    private func jobRow(_ job: BuildJob, canApprove: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text(job.name).fixedSize(horizontal: false, vertical: true)
                    StatusLabel(status: job.status, compact: true)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(job.name).fixedSize()
                        Spacer(minLength: 16)
                        StatusLabel(status: job.status, compact: true).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(job.name).fixedSize(horizontal: false, vertical: true)
                        StatusLabel(status: job.status, compact: true)
                    }
                }
            }
            if let approvalID = job.approvalRequestId, job.status == "approval", canApprove {
                Button("Approve job") {
                    pendingAction = WorkflowActionRequest(buildID: buildID, action: .approve(approvalID))
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityLabel("Approve \(job.name)")
                .disabled(stale || performing)
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    private func metadata(_ detail: BuildDetail) -> some View {
        Section {
            informationRow("Provider") { Text(detail.summary.provider.title) }
            if let workflow = detail.summary.workflowName {
                informationRow("Workflow") { Text(workflow).textSelection(.enabled) }
            }
            if let buildNumber = detail.summary.buildNumber {
                informationRow("Pipeline") { Text("#\(buildNumber)").monospacedDigit() }
            }
            if let environment = detail.summary.environment {
                informationRow("Environment") { Text(environment).textSelection(.enabled) }
            }
            if let author = detail.summary.author {
                informationRow("Author") { Text(author).textSelection(.enabled) }
            }
            if let commit = detail.summary.commit {
                informationRow("Commit") {
                    Text(commit).font(.body.monospaced()).textSelection(.enabled)
                }
            }
            if let start = detail.summary.startedAt {
                informationRow("Started") {
                    Text(start, format: .dateTime.month().day().hour().minute()).monospacedDigit()
                }
            }
            Button(copiedBranch ? "Branch copied" : "Copy branch name", systemImage: copiedBranch ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = detail.summary.branch
                copiedBranch = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copiedBranch = false
                }
            }
            if let prURL = detail.summary.safePullRequestURL {
                let title = detail.summary.pullRequestNumber.map { "Open pull request #\($0)" } ?? "Open pull request"
                Link(destination: prURL) { Label(title, systemImage: "arrow.triangle.pull") }
            }
            if let preview = detail.summary.safePreviewURL {
                Link(destination: preview) { Label("Open branch preview", systemImage: "safari") }
            }
            if let url = detail.summary.safeURL {
                Link(destination: url) { Label("Open in \(detail.summary.provider.title)", systemImage: "arrow.up.right.square") }
            }
        } header: { Text("Run information").foregroundStyle(Color.secondaryText) }
    }

    private func autoApproveSection(_ detail: BuildDetail) -> some View {
        let isArmed = detail.summary.autoApproveArmed == true || store.armedBuildIDs.contains(detail.summary.id)
        return Section {
            Toggle(isOn: Binding(
                get: { isArmed },
                set: { next in
                    updatingAutoApprove = true
                    Task {
                        defer { updatingAutoApprove = false }
                        do {
                            try await store.setAutoApprove(buildID: detail.summary.id, armed: next)
                            await load(force: true)
                        } catch {
                            localError = error.localizedDescription
                        }
                    }
                }
            )) {
                Text("Approve pending gates automatically")
            }
            .disabled(stale || updatingAutoApprove)
        } header: {
            Text("Auto-approve").foregroundStyle(Color.secondaryText)
        } footer: {
            Text("Approves pending gates server-side while this workflow runs and disarms automatically once it completes.")
                .foregroundStyle(Color.secondaryText)
        }
    }

    @ViewBuilder
    private func informationRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(Color.secondaryText)
                content().fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(title) {
                content().foregroundStyle(Color.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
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
            Text("Live Activity").foregroundStyle(Color.secondaryText)
        } footer: {
            Text("Follow progress from your Lock Screen and Dynamic Island.")
                .foregroundStyle(Color.secondaryText)
        }
    }

    @ViewBuilder
    private func actions(_ detail: BuildDetail) -> some View {
        let available = detail.availableActions.filter { $0 == "retry" || $0 == "cancel" }
        if !available.isEmpty {
            Section {
                ForEach(available, id: \.self) { action in
                    Button(role: action == "cancel" ? .destructive : nil) {
                        pendingAction = WorkflowActionRequest(buildID: buildID, action: action == "retry" ? .retry : .cancel)
                    } label: {
                        let labelText = action == "cancel" && detail.summary.normalizedStatus.isPending
                            ? "Reject & cancel run"
                            : "\(action.capitalized) run"
                        Label(labelText, systemImage: action == "retry" ? "arrow.clockwise" : "stop.circle")
                    }
                    .disabled(stale || performing)
                }
                if performing { ProgressView("Sending request…") }
            } header: {
                Text("Run controls").foregroundStyle(Color.secondaryText)
            } footer: {
                Text(stale ? "Refresh this run to use its controls." : "You’ll review the project and branch before confirming.")
                    .foregroundStyle(Color.secondaryText)
            }
        }
        if let failedAction {
            Section {
                Button("Retry \(failedAction.title.lowercased()) request") { Task { await perform(failedAction) } }
                    .disabled(stale || performing)
            } footer: {
                Text("The original request ID is reused to prevent a duplicate action.")
                    .foregroundStyle(Color.secondaryText)
            }
        }
    }

    private func errorSection(_ message: String) -> some View {
        Section {
            Text(message).foregroundStyle(Color.secondaryText)
            Button("Refresh run", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(loading)
        } header: {
            Label("Couldn’t complete the request", systemImage: "exclamationmark.circle")
                .foregroundStyle(Color.secondaryText)
        }
    }

    // MARK: - Requests

    private func load(force: Bool = false) async {
        if force { reload.invalidate() }
        do {
            let result = try await reload.load { try await store.detail(buildID) }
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

    private func perform(_ action: WorkflowActionRequest) async {
        guard !performing, !stale else { return }
        performing = true
        defer { performing = false }
        do {
            _ = try await store.perform(action)
            failedAction = nil
            await load()
        } catch {
            localError = error.localizedDescription
            failedAction = action
        }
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
