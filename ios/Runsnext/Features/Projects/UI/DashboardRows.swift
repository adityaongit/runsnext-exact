import RunsnextClient
import RunsnextCore
import RunsnextDesign
import SwiftUI

// Rows for the Projects dashboard. They are the Mac menu's rows at iPhone sizes: the same order
// (deploy holds, pending approvals, then each repository's newest branches), the same glyphs,
// tags, colors and words, all drawn from RunsnextDesign and RunCopy.

extension View {
    /// Closer than the system's row padding; the rows carry no padding of their own.
    func dashboardRowInsets() -> some View {
        listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 14))
    }
}

/// A repository section's header. It opens the project, where every run and the pipeline
/// controls live.
struct RepositoryHeaderRow: View {
    let card: MergedRepoCardModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(card.title)
                .font(RunType.repositoryTitle)
                .foregroundStyle(Palette.text)
            Text(card.providersLabel)
                .font(RunType.sectionSubtitle)
                .foregroundStyle(Palette.textMuted)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(RunType.smallGlyph)
                .foregroundStyle(Palette.textMuted)
        }
        .textCase(nil)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.title), \(card.providersLabel), view project")
        .accessibilityAddTraits(.isHeader)
    }
}

/// One branch in the Mac menu's two lines: branch, tags and time; then who and what, with where
/// it is deployed at the trailing edge.
struct DashboardBranchRow: View {
    let row: MergedBranchRow
    let viewerLogins: Set<String>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    private var build: BuildSummary? { row.circleCIBuild }
    private var status: RowStatus {
        if let build { return RowStatus(build.normalizedStatus) }
        return row.vercelDeployments.first.map { RowStatus($0.normalizedStatus) } ?? .neutral
    }
    private var author: String? { row.author(excluding: viewerLogins) }
    private var span: String { RunSpan.label(for: row.primaryBuild, fallback: row.lastRunAt) }
    private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }
    private var isVisible: Bool { scenePhase == .active }

    private var lineLayout: AnyLayout {
        isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusGlyph(status: status, animated: isVisible)

            VStack(alignment: .leading, spacing: 3) {
                lineLayout {
                    Text(row.branch)
                        .font(RunType.rowTitle)
                        .foregroundStyle(Palette.text)
                        .lineLimit(isLarge ? 4 : 1)
                        .truncationMode(.middle)
                        .shimmering(active: status.isInProgress, paused: !isVisible)
                        .layoutPriority(1)
                    HStack(spacing: 5) {
                        if row.pullRequestURL != nil || row.pullRequestNumber != nil {
                            PullRequestTag(number: row.pullRequestNumber)
                        }
                        if build != nil {
                            ForEach(row.vercelDeployments.prefix(2)) { deployment in
                                VercelMark(status: RowStatus(deployment.normalizedStatus), animated: isVisible)
                            }
                            if row.vercelDeployments.count > 2 {
                                Text("+" + String(row.vercelDeployments.count - 2))
                                    .font(RunType.tag)
                                    .foregroundStyle(Palette.textMuted)
                            }
                        }
                        if row.isAutoApproveArmed { AutoTag() }
                    }
                    .fixedSize()
                    if !isLarge { Spacer(minLength: 4) }
                    Text(span)
                        .font(RunType.rowMeta)
                        .monospacedDigit()
                        .foregroundStyle(Palette.textMuted)
                        .lineLimit(1)
                        .fixedSize()
                }

                lineLayout {
                    meta
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(isLarge ? 4 : 1)
                    if !isLarge { Spacer(minLength: 4) }
                    if !row.deployBadges.isEmpty {
                        HStack(spacing: 7) {
                            ForEach(row.deployBadges) { badge in
                                EnvironmentBadge(badge.environment, isDeploying: badge.isDeploying, animated: isVisible)
                            }
                        }
                        .fixedSize()
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var meta: Text {
        let subject = Text(row.commitSubject ?? RunCopy.noCommitMessage).font(RunType.rowMeta)
        guard let author else { return subject }
        return Text("\(Text(author).font(RunType.rowAuthor))\(Text(" · ").font(RunType.rowMeta).foregroundStyle(Palette.textMuted))\(subject)")
    }

    private var accessibilitySummary: String {
        var parts = [row.branch, status.label]
        if let number = row.pullRequestNumber { parts.append("pull request \(number)") }
        for badge in row.deployBadges {
            parts.append(badge.isDeploying ? "deploying to \(badge.environment.label)" : "on \(badge.environment.label)")
        }
        if row.isAutoApproveArmed { parts.append("auto-approve armed") }
        if let author { parts.append(author) }
        if let subject = row.commitSubject { parts.append(subject) }
        parts.append(span)
        return parts.joined(separator: ", ")
    }
}

/// An approval gate in front of a deploy workflow. These wait on every merge by design, so they
/// stay quiet and offer Deploy on the row.
struct DashboardHoldRow: View {
    let hold: DeployHoldModel
    let isPreparing: Bool
    let onDeploy: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let branch = RunCopy.branchWithNumber(hold.build)
        ActionRowLayout(isLarge: isLarge) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StatusGlyph(status: .onHold, animated: false)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(branch)
                            .font(RunType.rowTitle)
                            .foregroundStyle(Palette.text)
                            .lineLimit(isLarge ? nil : 1)
                            .truncationMode(.middle)
                        if hold.isSuperseded { SupersededTag() }
                    }
                    HoldDetailLine(hold: hold)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hold.build.projectName), \(branch) \(RunCopy.heldFor) \(hold.environment.label)\(hold.isSuperseded ? ", superseded by a newer build" : "")")
        } action: {
            if isPreparing {
                ProgressView().controlSize(.small).accessibilityLabel("Preparing deploy")
            } else {
                Button("Deploy", action: onDeploy)
                    .font(RunType.tagStrong)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Deploy \(hold.build.branch) to \(hold.environment.label)")
            }
        }
    }
}

/// "payments-api · held for ◆ sigma", the hold row's second line on both apps.
private struct HoldDetailLine: View {
    let hold: DeployHoldModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(hold.build.projectName)
                .font(RunType.rowMeta)
                .foregroundStyle(Palette.textMuted)
                .lineLimit(1)
            Text("· " + RunCopy.heldFor)
                .font(RunType.rowMeta)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize()
            EnvironmentBadge(hold.environment)
        }
    }
}

/// A run stopped at an approval gate, named by the gate so you know what you are approving.
struct DashboardApprovalRow: View {
    let build: BuildSummary
    let isArmed: Bool
    let isPreparing: Bool
    let onApprove: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        ActionRowLayout(isLarge: isLarge) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StatusGlyph(status: .onHold, animated: false)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(build.projectName)
                            .font(RunType.rowTitle)
                            .foregroundStyle(Palette.text)
                            .lineLimit(isLarge ? nil : 1)
                        if isArmed { ArmedTag() }
                    }
                    Text(RunCopy.approvalSubtitle(build))
                        .font(RunType.rowMeta)
                        .foregroundStyle(Palette.textMuted)
                        .lineLimit(isLarge ? nil : 1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        } action: {
            if isPreparing {
                ProgressView().controlSize(.small).accessibilityLabel("Preparing approval")
            } else {
                Button("Approve", action: onApprove)
                    .font(RunType.tagStrong)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityLabel("Approve \(build.projectName) \(build.branch)")
            }
        }
    }
}

/// A row with one action. The action sits at the trailing edge, and moves under the text at
/// accessibility text sizes so neither squeezes the other.
private struct ActionRowLayout<Content: View, Action: View>: View {
    let isLarge: Bool
    @ViewBuilder let content: Content
    @ViewBuilder let action: Action

    var body: some View {
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            content
            action.fixedSize()
        }
    }
}

/// A confirmation before anything is sent. The words come from `ActionPromptCopy`, the same
/// ones the Mac menu shows.
struct DashboardPrompt: Identifiable {
    let id = UUID()
    /// The row the prompt opens from.
    let anchor: String
    let copy: ActionPromptCopy
    let request: WorkflowActionRequest

    var title: String { copy.title }
    var message: String { copy.message }
    var actionTitle: String { copy.confirmTitle }
    var isDestructive: Bool { copy.isDestructive }
}

extension View {
    /// The Mac menu tints a row whose run has auto-approve armed; the list row does the same.
    @ViewBuilder func armedRowBackground(_ isArmed: Bool) -> some View {
        if isArmed {
            listRowBackground(ZStack {
                Color(uiColor: .secondarySystemGroupedBackground)
                Palette.accentSoft
            })
        } else {
            self
        }
    }
}
