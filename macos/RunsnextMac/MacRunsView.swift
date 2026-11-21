import RunsnextClient
import SwiftUI

struct MacRunDetail: View {
    let store: MacStore
    let confirmAction: (MacAction) -> Void

    var body: some View {
        Group {
            if let detail = store.selectedDetail {
                Form {
                    if let error = store.detailError {
                        Section { MacLoadError(message: error) { Task { await store.loadDetail() } } }
                    }
                    Section {
                        LabeledContent("Project", value: detail.summary.projectName)
                        LabeledContent("Branch", value: detail.summary.branch)
                        LabeledContent("Provider", value: detail.summary.provider.title)
                        LabeledContent("Status") { MacBuildStatus(status: detail.summary.status) }
                        if let commit = detail.summary.commit { LabeledContent("Commit", value: commit) }
                        if let environment = detail.summary.environment { LabeledContent("Environment", value: environment) }
                        if let author = detail.summary.author { LabeledContent("Author", value: author) }
                        if let date = detail.summary.startedAt {
                            LabeledContent("Started", value: date.formatted(date: .abbreviated, time: .shortened))
                        }
                        if let url = detail.summary.safeURL { Link("Open in \(detail.summary.provider.title)", destination: url) }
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
                                action("Cancel Run", workflow: .cancel, detail: detail)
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
                Button { store.closeBuild() } label: { Label("Back to Projects", systemImage: "chevron.left") }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await store.loadDetail() } } label: { Label("Reload Run", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r")
                    .disabled(store.loadingDetail)
            }
        }
    }

    private func action(_ title: String, workflow: WorkflowAction, detail: BuildDetail, job: String? = nil) -> some View {
        Button(title, role: workflow == .cancel ? .destructive : nil) {
            let request = WorkflowActionRequest(buildID: detail.summary.id, action: workflow)
            let target = [detail.summary.projectName, detail.summary.branch, job].compactMap { $0 }.joined(separator: " · ")
            confirmAction(MacAction(request, target: target))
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
    let prepare: (PipelineRequest) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var branch = ""
    @State private var environment = ""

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
