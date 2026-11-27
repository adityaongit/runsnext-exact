import RunsnextClient
import RunsnextCore
import SwiftUI

/// A run in two lines, the layout of every run list on both apps: the status glyph, then the
/// title, its tags and the time; then the supporting line, with badges at the trailing edge.
/// At accessibility text sizes each line stacks vertically so nothing is squeezed or clipped.
/// The caller sets the row's accessibility label, since only it knows what the row stands for.
public struct RunRow<Tags: View, Badges: View>: View {
    let status: RowStatus
    let title: String
    let time: String?
    let detail: Text
    let animated: Bool
    let tags: Tags
    let badges: Badges
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// `animated` spins an in-progress glyph and sweeps its title; pass false where the surface
    /// is hidden or the row shows a past state.
    public init(status: RowStatus, title: String, time: String?, detail: Text, animated: Bool,
                @ViewBuilder tags: () -> Tags, @ViewBuilder badges: () -> Badges) {
        self.status = status
        self.title = title
        self.time = time
        self.detail = detail
        self.animated = animated
        self.tags = tags()
        self.badges = badges()
    }

    private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }

    private var lineLayout: AnyLayout {
        isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusGlyph(status: status, animated: animated)

            VStack(alignment: .leading, spacing: 3) {
                lineLayout {
                    Text(title)
                        .font(RunType.rowTitle)
                        .foregroundStyle(Palette.text)
                        .lineLimit(isLarge ? 4 : 1)
                        .truncationMode(.middle)
                        .shimmering(active: status.isInProgress, paused: !animated)
                        .layoutPriority(1)
                    HStack(spacing: 5) { tags }
                        .fixedSize()
                    if !isLarge { Spacer(minLength: 4) }
                    if let time {
                        Text(time)
                            .font(RunType.rowMeta)
                            .monospacedDigit()
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }

                lineLayout {
                    detail
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(isLarge ? 4 : 1)
                    if !isLarge { Spacer(minLength: 4) }
                    HStack(spacing: 7) { badges }
                        .fixedSize()
                }
            }
        }
    }
}

public extension RunRow where Badges == EmptyView {
    init(status: RowStatus, title: String, time: String?, detail: Text, animated: Bool,
         @ViewBuilder tags: () -> Tags) {
        self.init(status: status, title: title, time: time, detail: detail, animated: animated, tags: tags) { EmptyView() }
    }
}

public extension RunRow where Tags == EmptyView, Badges == EmptyView {
    init(status: RowStatus, title: String, time: String?, detail: Text, animated: Bool) {
        self.init(status: status, title: title, time: time, detail: detail, animated: animated, tags: { EmptyView() }) { EmptyView() }
    }
}

/// Text pieces a run row's second line is made of.
public enum RunText {
    /// "priya-raman · Stream the export", with the author a little heavier and the dot receding.
    public static func authorAndSubject(author: String?, subject: String?) -> Text {
        let subject = Text(subject ?? RunCopy.noCommitMessage).font(RunType.rowMeta)
        guard let author else { return subject }
        return Text("\(Text(author).font(RunType.rowAuthor))\(Text(" · ").font(RunType.rowMeta).foregroundStyle(Palette.textMuted))\(subject)")
    }

    /// The first line of a commit message.
    public static func subject(of message: String?) -> String? {
        guard let line = message?.split(whereSeparator: \.isNewline).first else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// One run from a run history, titled by its branch: the pull request and auto-approve tags on
/// the first line, and who pushed what on the second.
public struct BuildHistoryRow: View {
    let build: BuildSummary
    let isArmed: Bool
    let viewerLogins: Set<String>
    let animated: Bool

    public init(build: BuildSummary, isArmed: Bool = false, viewerLogins: Set<String> = [], animated: Bool) {
        self.build = build
        self.isArmed = isArmed
        self.viewerLogins = viewerLogins
        self.animated = animated
    }

    private var status: RowStatus { RowStatus(build.normalizedStatus) }
    private var author: String? { build.author(excluding: viewerLogins) }
    private var subject: String? { build.pullRequestTitle ?? RunText.subject(of: build.commitMessage) }
    private var span: String { RunSpan.label(for: build, fallback: build.updatedAt) }

    public var body: some View {
        RunRow(status: status, title: build.branch, time: span,
               detail: RunText.authorAndSubject(author: author, subject: subject), animated: animated) {
            if build.pullRequestNumber != nil || build.safePullRequestURL != nil {
                PullRequestTag(number: build.pullRequestNumber)
            }
            if isArmed { AutoTag() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        var parts = [build.branch, RunCopy.statusTitle(build.normalizedStatus)]
        if let number = build.pullRequestNumber { parts.append("pull request \(number)") }
        if isArmed { parts.append("auto-approve armed") }
        if let author { parts.append(author) }
        if let subject { parts.append(subject) }
        parts.append(span)
        return parts.joined(separator: ", ")
    }
}

/// A status glyph with its word, where a screen spells the status out.
public struct RunStatusLabel: View {
    let status: BuildStatus
    let animated: Bool

    public init(status: BuildStatus, animated: Bool) {
        self.status = status
        self.animated = animated
    }

    public init(status: String, animated: Bool) {
        self.init(status: BuildStatus(from: status), animated: animated)
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            StatusGlyph(status: RowStatus(status), animated: animated)
            Text(RunCopy.statusTitle(status))
                .font(RunType.rowMeta.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Status: \(RunCopy.statusTitle(status))")
    }
}

/// A workflow job: its glyph and name, with the status word at the trailing edge. At
/// accessibility text sizes the word moves under the name.
public struct JobRow: View {
    let name: String
    let status: BuildStatus
    let animated: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(job: BuildJob, animated: Bool) {
        self.name = job.name
        self.status = BuildStatus(from: job.status)
        self.animated = animated
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusGlyph(status: RowStatus(status), animated: animated)
            let layout = isLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text(name)
                    .font(RunType.rowBody)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: isLarge ? nil : .infinity, alignment: .leading)
                Text(RunCopy.statusTitle(status))
                    .font(RunType.rowMeta)
                    .foregroundStyle(Palette.textMuted)
                    .fixedSize(horizontal: !isLarge, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(RunCopy.statusTitle(status))")
    }
}

/// The top of a run's details: the branch with its tags, then the status, project and provider,
/// then the whole commit message.
public struct RunHeader: View {
    let build: BuildSummary
    let isArmed: Bool
    let animated: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(build: BuildSummary, isArmed: Bool, animated: Bool) {
        self.build = build
        self.isArmed = isArmed
        self.animated = animated
    }

    private var hasPullRequest: Bool { build.pullRequestNumber != nil || build.safePullRequestURL != nil }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let status = RunCopy.statusTitle(build.normalizedStatus)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusGlyph(status: RowStatus(build.normalizedStatus), animated: animated)
            VStack(alignment: .leading, spacing: 4) {
                let titleLayout = isLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                titleLayout {
                    Text(build.branch)
                        .font(RunType.repositoryTitle)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if hasPullRequest || isArmed {
                        HStack(spacing: 5) {
                            if hasPullRequest { PullRequestTag(number: build.pullRequestNumber) }
                            if isArmed { AutoTag() }
                        }
                        .fixedSize()
                    }
                }
                Text("\(Text(status).foregroundStyle(Palette.textSecondary).fontWeight(.medium))\(Text(" · \(build.projectName) · \(build.provider.title)").foregroundStyle(Palette.textMuted))")
                    .font(RunType.rowMeta)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = build.commitMessage, !message.isEmpty {
                    Text(message)
                        .font(RunType.rowMeta)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A labelled value in a run's details, in the run rows' type. The value moves under its label
/// at accessibility text sizes.
public struct RunInfoRow<Content: View>: View {
    let title: String
    let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title)
                .font(RunType.rowMeta)
                .foregroundStyle(Palette.textMuted)
                .fixedSize()
            if !isLarge { Spacer(minLength: 0) }
            content
                .font(RunType.rowMeta)
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(isLarge ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One entry in Activity: the project, the branch under it, and the time of day. The glyph stays
/// still, since the entry records a past state rather than a run still in progress.
public struct ActivityEventRow: View {
    let event: ActivityEvent

    public init(event: ActivityEvent) { self.event = event }

    private var time: String { event.occurredAt.formatted(.dateTime.hour().minute()) }

    public var body: some View {
        RunRow(status: RowStatus(status: event.status), title: event.projectName, time: time,
               detail: Text(event.branch).font(RunType.rowMeta), animated: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(event.projectName), \(event.branch), \(RunCopy.statusTitle(event.status)), \(time)")
    }
}

/// The top of a project's page: its name and providers, the repository, and the newest status.
public struct RepositorySummary: View {
    let title: String
    let providers: String
    let repository: String?
    let status: BuildStatus?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(title: String, providers: String, repository: String?, status: BuildStatus?) {
        self.title = title
        self.providers = providers
        self.repository = repository
        self.status = status
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        VStack(alignment: .leading, spacing: 3) {
            layout {
                Text(title)
                    .font(RunType.repositoryTitle)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(providers)
                    .font(RunType.sectionSubtitle)
                    .foregroundStyle(Palette.textMuted)
                    .fixedSize(horizontal: !isLarge, vertical: true)
                if !isLarge { Spacer(minLength: 6) }
                if let status { RunStatusLabel(status: status, animated: false).fixedSize() }
            }
            if let repository, !repository.isEmpty {
                Text(repository)
                    .font(RunType.rowMeta)
                    .foregroundStyle(Palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
