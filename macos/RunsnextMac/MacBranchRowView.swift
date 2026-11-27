import AppKit
import RunsnextClient
import RunsnextCore
import SwiftUI

/// A branch row in the workspace window's project detail.
struct MacMergedBranchRowView: View {
    let row: MergedBranchRow
    let circleProject: ProjectSummary?
    let onOpenBuild: (String) -> Void
    let onRedeploy: (String) -> Void
    let onRetry: (BuildSummary) -> Void
    let onCancel: (BuildSummary) -> Void
    let onToggleAutoApprove: (BuildSummary, Bool) -> Void

    @State private var hovered = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: row.aggregateStatus.iconName)
                .foregroundStyle(statusTint(row.aggregateStatus))
                .font(.caption)
                .frame(width: 14)
                .padding(.top, 2)
                .accessibilityLabel(row.aggregateStatus.displayName)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Button {
                        if let build = row.primaryBuild { onOpenBuild(build.id) }
                    } label: {
                        Text(row.branch)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)

                    if let pr = row.pullRequestNumber {
                        if let url = row.pullRequestURL {
                            Button { NSWorkspace.shared.open(url) } label: {
                                Text("PR #\(pr)")
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(row.pullRequestTitle ?? "Open pull request #\(pr)")
                        } else {
                            Text("#\(pr)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !row.vercelDeployments.isEmpty {
                        ForEach(row.vercelDeployments.prefix(2)) { deployment in
                            Button {
                                if let target = deployment.safePreviewURL ?? deployment.safeURL {
                                    NSWorkspace.shared.open(target)
                                } else {
                                    onOpenBuild(deployment.id)
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "triangle.fill")
                                        .font(.system(size: 7))
                                        .foregroundStyle(statusTint(deployment.normalizedStatus))
                                    Text(deployment.environment == "production" ? "prod" : "preview")
                                        .font(.caption2)
                                }
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(deployment.safePreviewURL?.absoluteString ?? "Open Vercel deployment")
                        }
                    }

                    if row.isAutoApproveArmed {
                        Text("Auto")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    if hovered || copied {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(row.branch, forType: .string)
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.2))
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copy branch name \(row.branch)")
                    }
                    Spacer(minLength: 0)
                }

                let meta = [row.author, row.commitSubject].compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                if row.lastRunAt != .distantPast {
                    Text(row.lastRunAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if hovered, let circle = row.circleCIBuild {
                    HStack(spacing: 6) {
                        if circle.isActive {
                            if circle.canArmAutoApprove || row.isAutoApproveArmed {
                                Button {
                                    onToggleAutoApprove(circle, !row.isAutoApproveArmed)
                                } label: {
                                    Image(systemName: row.isAutoApproveArmed ? "bolt.fill" : "bolt")
                                        .font(.caption2)
                                        .foregroundStyle(row.isAutoApproveArmed ? Color.accentColor : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help(row.isAutoApproveArmed ? "Cancel Auto-Approve" : "Arm Auto-Approve")
                            }
                            Button { onCancel(circle) } label: {
                                Image(systemName: "stop.circle").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Cancel workflow")
                        } else {
                            Button { onRetry(circle) } label: {
                                Image(systemName: "arrow.clockwise").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Retry workflow")
                        }
                        if circleProject != nil {
                            Button { onRedeploy(row.branch) } label: {
                                Image(systemName: "paperplane").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Deploy \(row.branch)")
                        }
                    }
                } else if !row.deployBadges.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(row.deployBadges) { badge in
                            Text(badge.isDeploying ? "\(badge.environment.label)…" : badge.environment.label)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(badge.isDeploying ? Color.blue : Color.green)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((badge.isDeploying ? Color.blue : Color.green).opacity(0.12), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(hovered ? Color.primary.opacity(0.05) : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }

    private func statusTint(_ value: BuildStatus) -> Color {
        if value.isPending { return .orange }
        if value.isFailure { return .red }
        if value.isRunning { return .blue }
        if value.isSuccess { return .green }
        return .secondary
    }
}
