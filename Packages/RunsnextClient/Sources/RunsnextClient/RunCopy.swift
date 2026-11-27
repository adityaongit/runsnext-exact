import Foundation

/// Words both apps use for runs, holds and approvals, so the Mac menu and the iPhone say the
/// same thing about the same run.
public enum RunCopy {
    public static let pendingApprovals = "Pending approvals"
    public static let heldFor = "held for"
    public static let superseded = "Superseded"
    public static let noCommitMessage = "No commit message"
    /// Shown for a 429 that arrives without the API's own message, such as one from the hosting edge.
    public static let rateLimited = "Too many requests right now. Wait a moment, then try again."

    public static func supersededHelp(branch: String) -> String {
        "A newer \(branch) build exists. Deploying this hold ships older code."
    }

    /// "release/2.15 #486", or the branch alone without a pull request.
    public static func branchWithNumber(_ build: BuildSummary) -> String {
        build.branch + (build.pullRequestNumber.map { " #" + String($0) } ?? "")
    }

    /// The branch and the gate waiting on it. The workflow name stands in when the jobs are unknown.
    public static func approvalSubtitle(_ build: BuildSummary) -> String {
        [build.branch, build.openApprovalJob?.name ?? build.workflowName].compactMap { $0 }.joined(separator: " • ")
    }

    public static let deploysSection = "Deploys"
    public static let productionBranches = "Production branches"
    public static let productionBranchesPlaceholder = "main, master"
    public static let productionBranchesHelp =
        "build-and-deploy runs on these branches count as production, not devnet. Separate patterns with commas; * matches any text."
    public static let productionBranchesUnsupported = "Update the runsnext server to change production branches."
    public static let saveProductionBranches = "Save"
    public static let savingProductionBranches = "Saving production branches"

    /// The same words the server uses when it rejects the patterns.
    public static func productionBranchProblem(_ problem: ProductionBranches.Problem) -> String {
        switch problem {
        case .empty: "Add at least one production branch, such as main."
        case .tooMany: "Use \(ProductionBranches.maxCount) production branch patterns or fewer."
        case .tooLong: "Keep each production branch pattern to \(ProductionBranches.maxLength) characters or fewer."
        case .blank: "A production branch pattern is empty."
        case .invalidCharacter(let pattern): "\"\(pattern)\" can't contain spaces or any of these characters: ~ ^ : ? [ \\"
        case .multipleWildcards(let pattern): "\"\(pattern)\" has more than one *. Use a single * per pattern."
        case .duplicate(let pattern): "\"\(pattern)\" is listed twice."
        }
    }
}

/// What a confirmation says before anything is sent: it names the run, the gate and the environment.
public struct ActionPromptCopy: Equatable, Sendable {
    public let title: String
    public let message: String
    public let confirmTitle: String
    public let isDestructive: Bool

    public static func approve(_ build: BuildSummary, gate: String?) -> Self {
        .init(title: "Approve \(gate ?? build.workflowName ?? "this workflow")?",
              message: "This approves the workflow for \(build.branch) in \(build.projectName).",
              confirmTitle: "Approve", isDestructive: false)
    }

    public static func reject(_ build: BuildSummary) -> Self {
        .init(title: "Reject \(build.openApprovalJob?.name ?? build.workflowName ?? "this approval")?",
              message: "This cancels the workflow for \(build.branch). Its remaining jobs will not run.",
              confirmTitle: "Reject", isDestructive: true)
    }

    public static func deployHold(_ hold: DeployHoldModel, gate: String?) -> Self {
        let build = hold.build
        let base = gate.map { "This approves \($0) for \(build.branch) in \(build.projectName)." }
            ?? "This approves the held deploy of \(build.branch) in \(build.projectName)."
        let message = hold.isSuperseded ? base + " A newer build exists on this branch, so this ships older code." : base
        return .init(title: "Deploy \(build.branch) to \(hold.environment.label)?",
                     message: message, confirmTitle: "Deploy", isDestructive: false)
    }

    public static func rejectHold(_ hold: DeployHoldModel) -> Self {
        .init(title: "Reject the \(hold.environment.label) deploy?",
              message: "This cancels the deploy workflow for \(hold.build.branch). Nothing ships to \(hold.environment.label).",
              confirmTitle: "Reject", isDestructive: true)
    }

    public static func retry(_ build: BuildSummary) -> Self {
        .init(title: "Retry \(build.workflowName ?? "this workflow")?",
              message: "This starts a new run of the workflow for \(build.branch) in \(build.projectName).",
              confirmTitle: "Retry", isDestructive: false)
    }

    public static func cancel(_ build: BuildSummary) -> Self {
        .init(title: "Cancel this workflow?",
              message: "This cancels the whole workflow for \(build.branch), including its other running jobs.",
              confirmTitle: "Cancel Workflow", isDestructive: true)
    }
}
