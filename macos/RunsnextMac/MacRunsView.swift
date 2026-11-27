import AppKit
import RunsnextClient
import SwiftUI

struct MacRunDetail: View {
    let store: MacStore
    let backTitle: String
    let confirmAction: (MacAction) -> Void
    @State private var updatingAutoApprove = false

    var body: some View {
        Group {
            if let detail = store.selectedDetail {
                let isArmed = detail.summary.autoApproveArmed == true || store.armedBuildIDs.contains(detail.summary.id)
                Form {
                    if let error = store.detailError {
                        Section { MacLoadError(message: error) { Task { await store.loadDetail() } } }
                    }
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(detail.summary.branch)
                                    .font(.title2.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(detail.summary.branch, forType: .string)
                                } label: {
                                    Label("Copy branch", systemImage: "doc.on.doc").labelStyle(.iconOnly)
                                }
                                .buttonStyle(.borderless)
                                .help("Copy branch name")
                            }
                            HStack(spacing: 12) {
                                Text("\(detail.summary.projectName) · \(detail.summary.provider.title)")
                                    .foregroundStyle(.secondary)
                                MacBuildStatus(status: detail.summary.status)
                            }
                            if let message = detail.summary.commitMessage, !message.isEmpty {
                                Text(message).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    Section {
                        if let workflow = detail.summary.workflowName { LabeledContent("Workflow", value: workflow) }
                        if let number = detail.summary.buildNumber { LabeledContent("Pipeline", value: "#\(number)") }
                        if let commit = detail.summary.commit { LabeledContent("Commit", value: commit) }
                        if let environment = detail.summary.environment { LabeledContent("Environment", value: environment) }
                        if let author = detail.summary.author { LabeledContent("Author", value: author) }
                        if let date = detail.summary.startedAt {
                            LabeledContent("Started", value: date.formatted(date: .abbreviated, time: .shortened))
                        }
                        if let prURL = detail.summary.safePullRequestURL {
                            let label = detail.summary.pullRequestNumber.map { "Open Pull Request #\($0)" } ?? "Open Pull Request"
                            Link(label, destination: prURL)
                        }
                        if let preview = detail.summary.safePreviewURL {
                            Link("Open Branch Preview", destination: preview)
                        }
                        if let url = detail.summary.safeURL { Link("Open in \(detail.summary.provider.title)", destination: url) }
                    }
                    if detail.summary.provider == .circleci && detail.summary.isActive {
                        Section("Auto-Approve") {
                            Toggle(isOn: Binding(
                                get: { isArmed },
                                set: { next in
                                    updatingAutoApprove = true
                                    Task {
                                        await store.setAutoApprove(buildID: detail.summary.id, armed: next)
                                        updatingAutoApprove = false
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Approve pending gates automatically")
                                    Text("Runs server-side while this workflow is active and disarms once it completes.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(updatingAutoApprove)
                        }
                    }
                    Section("Jobs") {
                        if detail.jobs.isEmpty { Text("No job details").foregroundStyle(.secondary) }
                        ForEach(detail.jobs) { job in
                            HStack {
                                Text(job.name)
                                Spacer()
                                MacBuildStatus(status: job.status)
                                if detail.availableActions.contains("approve"), job.status == "approval",
                                   let id = job.approvalRequestId {
                                    action("Approve", workflow: .approve(id), detail: detail, job: job.name)
                                }
                            }
                        }
                    }
                    if detail.availableActions.contains("retry") || detail.availableActions.contains("cancel") {
                        Section("Actions") {
                            if detail.availableActions.contains("retry") {
                                action("Retry Run", workflow: .retry, detail: detail)
                            }
                            if detail.availableActions.contains("cancel") {
                                let label = detail.summary.normalizedStatus.isPending ? "Reject & Cancel Workflow" : "Cancel Workflow"
                                action(label, workflow: .cancel, detail: detail, titleOverride: detail.summary.normalizedStatus.isPending ? "Reject" : "Cancel")
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .textSelection(.enabled)
            } else if let error = store.detailError {
                ContentUnavailableView {
                    Label("Could not load run", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await store.loadDetail() } }
                }
            } else {
                ProgressView("Loading run").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Run Details")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { store.closeBuild() } label: { Label(backTitle, systemImage: "chevron.left") }
                    .keyboardShortcut("[", modifiers: .command)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await store.loadDetail() } } label: { Label("Reload Run", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r")
                    .disabled(store.loadingDetail)
            }
        }
    }

    private func action(_ title: String, workflow: WorkflowAction, detail: BuildDetail, job: String? = nil, titleOverride: String? = nil) -> some View {
        Button(title, role: workflow == .cancel ? .destructive : nil) {
            let request = WorkflowActionRequest(buildID: detail.summary.id, action: workflow)
            let target = [detail.summary.projectName, detail.summary.branch, job].compactMap { $0 }.joined(separator: " · ")
            confirmAction(MacAction(request, target: target, titleOverride: titleOverride))
        }
        .disabled(store.loadingDetail || store.detailError != nil || store.performingAction || store.pendingAction != nil)
    }
}

struct MacActivityView: View {
    let store: MacStore

    var body: some View {
        VStack(spacing: 0) {
            if let error = store.activityError {
                MacLoadError(message: error) { Task { await store.loadActivity() } }
            }
            if store.loadingActivity && store.activity.isEmpty {
                ProgressView("Loading activity").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.activity.isEmpty {
                ContentUnavailableView("No recent activity", systemImage: "clock", description: Text("Build updates appear here after runs change."))
            } else {
                List {
                    ForEach(store.activity) { event in
                        Button { store.openBuild(event.buildId) } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(event.projectName).font(.headline)
                                    Text(event.branch).foregroundStyle(.secondary)
                                }
                                Spacer()
                                MacBuildStatus(status: event.status)
                                Text(event.occurredAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.plain)
                    }
                    if store.activityCursor != nil {
                        Button("Load More") { Task { await store.loadActivity(more: true) } }
                            .disabled(store.loadingActivity)
                    }
                }
            }
        }
    }
}

struct MacDeploySheet: View {
    let project: ProjectSummary
    let initialBranch: String
    let prepare: (PipelineRequest) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var branch: String
    @State private var environment = "devnet"

    init(project: ProjectSummary, initialBranch: String = "", prepare: @escaping (PipelineRequest) -> Void) {
        self.project = project
        self.initialBranch = initialBranch
        self.prepare = prepare
        _branch = State(initialValue: initialBranch)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Deploy Branch").font(.title2.weight(.semibold))
            Text(project.repository ?? project.name).foregroundStyle(.secondary)
            TextField("Branch", text: $branch)
            TextField("Environment (optional)", text: $environment)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Review") {
                    let request = PipelineRequest(projectID: project.id, branch: branch, environment: environment)
                    prepare(request)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 410)
    }
}
