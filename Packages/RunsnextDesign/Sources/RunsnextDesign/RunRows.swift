import RunsnextClient
import RunsnextCore
import SwiftUI

/// A run as one line, the layout of every run list on both apps: the title and its tags, then
/// at the trailing edge any deploy badges, the job track and the time. A run history adds the
/// commit under it as a second line. At accessibility text sizes the pieces stack vertically so
/// nothing is squeezed or clipped. The caller sets the row's accessibility label, since only it
/// knows what the row stands for.
public struct RunRow<Tags: View, Badges: View>: View {
    let track: RunTrackModel
    let title: String
    let titleFont: Font
    let time: String?
    let detail: Text?
    let animated: Bool
    let tags: Tags
    let badges: Badges
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// `animated` spins the glyph of a run in progress; pass false where the surface is hidden or
    /// the row shows a past state. Titles are branch names unless `titleFont` says otherwise.
    public init(track: RunTrackModel, title: String, titleFont: Font = RunType.branch, time: String?,
                detail: Text? = nil, animated: Bool,
                @ViewBuilder tags: () -> Tags, @ViewBuilder badges: () -> Badges) {
        self.track = track
        self.title = title
        self.titleFont = titleFont
        self.time = time
        self.detail = detail
        self.animated = animated
        self.tags = tags()
        self.badges = badges()
    }

    private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }

    public var body: some View {
        let lineLayout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
        VStack(alignment: .leading, spacing: 3) {
            lineLayout {
                Text(title)
                    .font(titleFont)
                    .foregroundStyle(Palette.text)
                    .lineLimit(isLarge ? 4 : 1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                // Tags and badges sit in the line itself, so a row without them spends no spacing
                // on empty groups and the branch keeps the room.
                if isLarge {
                    HStack(spacing: 5) { tags }.fixedSize()
                } else {
                    tags.fixedSize()
                    Spacer(minLength: 4)
                }
                if isLarge {
                    HStack(spacing: 7) { badges }.fixedSize()
                } else {
                    badges.fixedSize()
                }
                HStack(spacing: 10) {
                    RunTrack(track, animated: animated)
                    if let time {
                        Text(time)
                            .font(RunType.rowMeta)
                            .monospacedDigit()
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(minWidth: isLarge ? nil : RunMetrics.timeColumn, alignment: .trailing)
                    }
                }
            }

            if let detail {
                detail
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(isLarge ? 4 : 1)
            }
        }
    }
}

public extension RunRow where Badges == EmptyView {
    init(track: RunTrackModel, title: String, titleFont: Font = RunType.branch, time: String?,
         detail: Text? = nil, animated: Bool, @ViewBuilder tags: () -> Tags) {
        self.init(track: track, title: title, titleFont: titleFont, time: time, detail: detail,
                  animated: animated, tags: tags) { EmptyView() }
    }
}

public extension RunRow where Tags == EmptyView, Badges == EmptyView {
    init(track: RunTrackModel, title: String, titleFont: Font = RunType.branch, time: String?,
         detail: Text? = nil, animated: Bool) {
        self.init(track: track, title: title, titleFont: titleFont, time: time, detail: detail,
                  animated: animated, tags: { EmptyView() }) { EmptyView() }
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

/// One run from a run history, titled by its branch: the pull request and auto-approve tags and
/// the job track on the first line, and who pushed what on the second.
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

    private var author: String? { build.author(excluding: viewerLogins) }
    private var subject: String? { build.pullRequestTitle ?? RunText.subject(of: build.commitMessage) }
    private var span: String { RunSpan.label(for: build, fallback: build.updatedAt) }

    public var body: some View {
        RunRow(track: RunTrackModel(build: build), title: build.branch, time: span,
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
        var parts = [build.branch, RunTrackModel(build: build).summary]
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

/// The top of a run's details: the branch with its tags, then the job track with the status,
/// project and provider, then the whole commit message.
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
        VStack(alignment: .leading, spacing: 4) {
                let titleLayout = isLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                titleLayout {
                    Text(build.branch)
                        .font(RunType.branchTitle)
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
                HStack(alignment: .center, spacing: 8) {
                    RunTrack(build: build, animated: animated)
                    Text("\(Text(status).foregroundStyle(Palette.textSecondary).fontWeight(.medium))\(Text(" · \(build.projectName) · \(build.provider.title)").foregroundStyle(Palette.textMuted))")
                        .font(RunType.rowMeta)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let message = build.commitMessage, !message.isEmpty {
                    Text(message)
                        .font(RunType.rowMeta)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// One entry in Activity: the project, the branch under it, and the time of day. The track's glyph
/// stays still, since the entry records a past state rather than a run still in progress.
public struct ActivityEventRow: View {
    let event: ActivityEvent

    public init(event: ActivityEvent) { self.event = event }

    private var time: String { event.occurredAt.formatted(.dateTime.hour().minute()) }

    public var body: some View {
        RunRow(track: RunTrackModel(status: RowStatus(status: event.status)), title: event.projectName,
               titleFont: RunType.rowTitle, time: time,
               detail: Text(event.branch).font(RunType.branchMeta), animated: false)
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
