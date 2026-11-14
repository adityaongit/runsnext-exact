import Foundation

public struct Build: Codable, Identifiable, Equatable {
    public let vcsUrl: String?
    public let buildUrl: String?
    public let buildNum: Int
    public let branch: String?
    public let vcsRevision: String?
    public let committerName: String?
    public let committerEmail: String?
    public let authorName: String?
    public let authorEmail: String?
    public let subject: String?
    public let body: String?
    public let why: String?
    public let queuedAt: String?
    public let startTime: String?
    public let stopTime: String?
    public let buildTimeMillis: Int?
    public let username: String?
    public let reponame: String?
    public let lifecycle: String?
    public let outcome: String?
    public let status: String?
    public let retryOf: Int?
    public let workflows: WorkflowInfo?
    public let pullRequests: [PullRequest]?

    public var id: String { "\(username ?? "")/\(reponame ?? "")/\(buildNum)" }

    enum CodingKeys: String, CodingKey {
        case vcsUrl = "vcs_url"
        case buildUrl = "build_url"
        case buildNum = "build_num"
        case branch
        case vcsRevision = "vcs_revision"
        case committerName = "committer_name"
        case committerEmail = "committer_email"
        case authorName = "author_name"
        case authorEmail = "author_email"
        case subject
        case body
        case why
        case queuedAt = "queued_at"
        case startTime = "start_time"
        case stopTime = "stop_time"
        case buildTimeMillis = "build_time_millis"
        case username
        case reponame
        case lifecycle
        case outcome
        case status
        case retryOf = "retry_of"
        case workflows
        case pullRequests = "pull_requests"
    }

    public static func == (lhs: Build, rhs: Build) -> Bool {
        lhs.buildNum == rhs.buildNum &&
        lhs.username == rhs.username &&
        lhs.reponame == rhs.reponame
    }

    public init(
        vcsUrl: String?,
        buildUrl: String?,
        buildNum: Int,
        branch: String?,
        vcsRevision: String?,
        committerName: String?,
        committerEmail: String?,
        authorName: String?,
        authorEmail: String?,
        subject: String?,
        body: String?,
        why: String?,
        queuedAt: String?,
        startTime: String?,
        stopTime: String?,
        buildTimeMillis: Int?,
        username: String?,
        reponame: String?,
        lifecycle: String?,
        outcome: String?,
        status: String?,
        retryOf: Int?,
        workflows: WorkflowInfo?,
        pullRequests: [PullRequest]?
    ) {
        self.vcsUrl = vcsUrl
        self.buildUrl = buildUrl
        self.buildNum = buildNum
        self.branch = branch
        self.vcsRevision = vcsRevision
        self.committerName = committerName
        self.committerEmail = committerEmail
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.subject = subject
        self.body = body
        self.why = why
        self.queuedAt = queuedAt
        self.startTime = startTime
        self.stopTime = stopTime
        self.buildTimeMillis = buildTimeMillis
        self.username = username
        self.reponame = reponame
        self.lifecycle = lifecycle
        self.outcome = outcome
        self.status = status
        self.retryOf = retryOf
        self.workflows = workflows
        self.pullRequests = pullRequests
    }
}

public struct PullRequest: Codable, Equatable {
    public let headSha: String?
    public let url: String?

    enum CodingKeys: String, CodingKey {
        case headSha = "head_sha"
        case url
    }

    public init(
        headSha: String?,
        url: String?
    ) {
        self.headSha = headSha
        self.url = url
    }
}

public struct WorkflowInfo: Codable, Equatable {
    public let jobName: String?
    public let workflowId: String?
    public let workflowName: String?

    enum CodingKeys: String, CodingKey {
        case jobName = "job_name"
        case workflowId = "workflow_id"
        case workflowName = "workflow_name"
    }

    public init(
        jobName: String?,
        workflowId: String?,
        workflowName: String?
    ) {
        self.jobName = jobName
        self.workflowId = workflowId
        self.workflowName = workflowName
    }
}

extension Build {
    public var projectOrganizationName: String? {
        username
    }

    public var projectRepositoryName: String {
        reponame ?? "unknown"
    }

    public var buildStatus: BuildStatus {
        BuildStatus(status: status, outcome: outcome, lifecycle: lifecycle)
    }

    public var projectSlug: String {
        guard let username = username, let reponame = reponame else {
            return "unknown"
        }
        return "\(username)/\(reponame)"
    }

    public var vcsType: String {
        guard let vcsUrl = vcsUrl else { return "gh" }
        if vcsUrl.contains("github.com") {
            return "gh"
        } else if vcsUrl.contains("bitbucket.org") {
            return "bb"
        }
        return "gh"
    }

    public var authorDisplayName: String? {
        for candidate in [authorName, committerName] {
            if let name = candidate?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                return name
            }
        }
        for email in [authorEmail, committerEmail] {
            if let local = email?.split(separator: "@").first, !local.isEmpty {
                return String(local)
            }
        }
        return nil
    }

    public var truncatedSubject: String {
        let text = commitSubject
        if text.count > 50 {
            return String(text.prefix(47)) + "..."
        }
        return text
    }

    public var activityDate: Date? {
        if let startTime { return Self.parseISO8601(startTime) }
        if let queuedAt { return Self.parseISO8601(queuedAt) }
        if let stopTime { return Self.parseISO8601(stopTime) }
        return nil
    }

    /// When the build reached the state a notification would be about. `activityDate`
    /// prefers `start_time`, which for a long build that just passed is an hour stale.
    public var stateChangeDate: Date? {
        if buildStatus.isTerminal, let stopTime {
            return Self.parseISO8601(stopTime)
        }
        return activityDate
    }

    public var workflowUrl: String? {
        guard let workflowId = workflows?.workflowId else { return nil }
        return "https://app.circleci.com/pipelines/workflows/\(workflowId)"
    }

    /// Falls back to the PR named in a merge commit, so a build on a long-lived branch like
    /// `main` still links to the PR that landed on it after that PR closed.
    public var pullRequestUrl: String? {
        if let url = pullRequests?.first?.url, !url.isEmpty {
            return url
        }
        guard vcsType == "gh",
              let repoUrl = vcsUrl?.trimmingCharacters(in: CharacterSet(charactersIn: "/")), !repoUrl.isEmpty,
              let number = mergedPullRequestNumber else {
            return nil
        }
        return "\(repoUrl)/pull/\(number)"
    }

    /// PR number in a merge commit subject: GitHub's `Merge pull request #281 from org/branch`,
    /// or a squash merge's `Some title (#281)`.
    private var mergedPullRequestNumber: Int? {
        guard let subject else { return nil }
        if let match = subject.firstMatch(of: Self.mergePrefix) { return Int(match.1) }
        if let match = subject.firstMatch(of: Self.squashSuffix) { return Int(match.1) }
        return nil
    }

    /// The PR title, when the commit carries one. GitHub puts it in the body of a merge commit,
    /// and in front of the number on a squash merge. A plain commit has no PR title: its body is
    /// the long message, not a title.
    public var pullRequestTitle: String? {
        guard let subject else { return nil }
        guard subject.starts(with: Self.mergePrefix) else { return squashTitle }
        let title = body?
            .split(separator: "\n").first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return title.isEmpty ? nil : title
    }

    public var commitSubject: String {
        guard let subject = subject?.trimmingCharacters(in: .whitespacesAndNewlines), !subject.isEmpty else {
            return "No commit message"
        }
        guard let branch, subject.hasSuffix(" into \(branch)") else { return subject }
        return String(subject.dropLast(" into \(branch)".count))
    }

    public var rowSubject: String {
        squashTitle ?? commitSubject
    }

    public func authorDisplayName(excluding user: User?) -> String? {
        guard let author = authorDisplayName else { return nil }
        guard let user else { return author }
        let mine = user.identities
        if mine.contains(author.lowercased()) { return nil }
        if let email = authorEmail?.lowercased(), mine.contains(email) { return nil }
        return author
    }

    private var squashTitle: String? {
        guard let subject, let match = subject.firstMatch(of: Self.squashSuffix) else { return nil }
        let title = subject[subject.startIndex..<match.range.lowerBound]
            .trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }

    private static let mergePrefix = #/^Merge pull request #(\d+)/#
    private static let squashSuffix = #/\s*\(#(\d+)\)\s*$/#

    public var pullRequestNumber: Int? {
        if let url = pullRequests?.first?.url,
           let last = url.split(separator: "/").last,
           let number = Int(last) {
            return number
        }
        return mergedPullRequestNumber
    }

    public var autoApproveLabel: String {
        if let workflowName = workflows?.workflowName, !workflowName.isEmpty {
            return workflowName
        }
        if let jobName = workflows?.jobName, !jobName.isEmpty {
            return jobName
        }
        return "Build #\(buildNum)"
    }

    public var startedDate: Date? {
        guard let startTime else { return nil }
        return Self.parseISO8601(startTime)
    }

    public var stoppedDate: Date? {
        guard let stopTime else { return nil }
        return Self.parseISO8601(stopTime)
    }

    // Sort comparators parse dates thousands of times per redraw, and allocating a
    // formatter per call dominated the cost.
    private static let fractionalSecondsFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let wholeSecondsFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func parseISO8601(_ value: String) -> Date? {
        fractionalSecondsFormatter.date(from: value) ?? wholeSecondsFormatter.date(from: value)
    }
}
