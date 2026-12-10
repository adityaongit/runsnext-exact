// RunCopy.swift: the words both apps use for runs, holds, approvals, monitoring and pipelines.
// UpdateCopy is not ported: it describes App Store and TestFlight updates.
import { BuildStatus } from "../core/buildStatus.ts";
import { DeployEnvironment } from "../core/deployEnvironment.ts";
import { BuildSummary, type ProjectSummary } from "./api.ts";
import type { DeployHoldModel } from "./parity.ts";
import { ProductionBranches, type ProductionBranchProblem } from "./productionBranches.ts";

const STATUS_TITLES: Record<BuildStatus, string> = {
    success: "Succeeded",
    fixed: "Fixed",
    failed: "Failed",
    timedout: "Timed out",
    infrastructure_fail: "Infrastructure failed",
    canceled: "Canceled",
    running: "Running",
    not_running: "Pending",
    queued: "Queued",
    scheduled: "Scheduled",
    retried: "Retried",
    no_tests: "No tests",
    not_run: "Not run",
    on_hold: "Needs approval",
    unknown: "Unknown status",
};

const sameDay = (a: Date, b: Date) =>
    a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();

export const RunCopy = {
    pendingApprovals: "Pending approvals",
    heldFor: "held for",
    superseded: "Superseded",
    noCommitMessage: "No commit message",
    /** Shown for a 429 that arrives without the API's own message, such as one from the hosting edge. */
    rateLimited: "Too many requests right now. Wait a moment, then try again.",

    branches: "Branches",
    recentRuns: "Recent runs",
    noRunsYet: "No runs yet",
    reorderProjects: "Reorder projects",
    reorderProjectsHelp: "Drag projects into the order you want across Mac and iPhone.",
    moveUp: "Move up",
    moveDown: "Move down",
    moveToTop: "Move to top",
    workflowJobs: "Workflow jobs",
    runInformation: "Run information",
    retryRun: "Retry run",
    cancelWorkflow: "Cancel workflow",
    rejectAndCancel: "Reject and cancel workflow",

    /** The link to a run's pull request; the number is written without digit grouping. */
    openPullRequest: (number?: number | null) => (number == null ? "Open pull request" : "Open pull request #" + String(number)),

    /** `locale` defaults to the device's, as Swift's `formatted()` does. */
    showAllBranches: (count: number, locale?: string) => `Show all ${count.toLocaleString(locale)} branches`,

    /** The word for a run's status, the same on every screen that spells it out. */
    statusTitle: (status: BuildStatus | string) => STATUS_TITLES[BuildStatus.from(status)],

    /** "Today", "Yesterday", or the weekday and date, for a day's heading in Activity. Days are the
     *  device's local days; `now` and `locale` replace Swift's `Date()` and `Locale.current`. */
    dayTitle(day: Date, now: Date, locale?: string): string {
        if (sameDay(day, now)) return "Today";
        if (sameDay(day, new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1))) return "Yesterday";
        return day.toLocaleDateString(locale, { weekday: "long", month: "short", day: "numeric" });
    },

    supersededHelp: (branch: string) => `A newer ${branch} build exists. Deploying this hold ships older code.`,

    /** "release/2.15 #486", or the branch alone without a pull request. */
    branchWithNumber: (build: BuildSummary) => build.branch + (build.pullRequestNumber === undefined ? "" : " #" + String(build.pullRequestNumber)),

    /** The branch and the gate waiting on it. The workflow name stands in when the jobs are unknown. */
    approvalSubtitle: (build: BuildSummary) =>
        [build.branch, BuildSummary.openApprovalJob(build)?.name ?? build.workflowName].filter((s) => s !== undefined).join(" • "),

    // Project monitoring: one-click webhooks, the manual fallback and switching every project at once.
    projectMonitoring: "Project monitoring",
    monitoringMode: "Mode",
    useWebhooks: "Use webhooks",
    useManualRefresh: "Use manual refresh",
    waitingForFirstDelivery: "Waiting for the first delivery. Polling continues until then.",
    webhookSetup: "Setup",
    setUpAutomatically: "Set up automatically",
    setUpByHand: "Set up by hand",
    sharedWithOthers: "Shared with other runsnext users",
    notSwitched: "Not switched",
    monitoringHelp:
        "Use webhooks adds a webhook to the project with your saved token. A project your teammates already set up switches at once. Manual refresh checks the provider only when you refresh the project.",
    manualSetupHelp: "Add the delivery URL and signing key to the project's webhook settings yourself.",
    createSigningKey: "Create signing key",
    secretWithheld: "This webhook is already set up, so its signing key is not shown again.",
    switchAllProjects: "Switch all projects to webhooks",
    switchAllConfirmTitle: "Switch all projects to webhooks?",
    switchAllConfirmMessage:
        "The server will add a webhook to each project in CircleCI or Vercel using the saved token. Each project keeps polling until its first delivery arrives.",
    switchAll: "Switch all",
    switchingAll: "Switching projects to webhooks",
    switchAllResults: "Switch results",
    done: "Done",
    previewNothingSent: "This is a preview. Nothing was sent.",

    deploysSection: "Deploys",
    productionBranches: "Production branches",
    productionBranchesPlaceholder: "main, master",
    productionBranchesHelp:
        "build-and-deploy runs on these branches count as production, not devnet. Separate patterns with commas; * matches any text.",
    productionBranchesUnsupported: "Update the runsnext server to change production branches.",
    saveProductionBranches: "Save",
    savingProductionBranches: "Saving production branches",

    /** The same words the server uses when it rejects the patterns. */
    productionBranchProblem(problem: ProductionBranchProblem): string {
        switch (problem.kind) {
            case "empty": return "Add at least one production branch, such as main.";
            case "tooMany": return `Use ${ProductionBranches.maxCount} production branch patterns or fewer.`;
            case "tooLong": return `Keep each production branch pattern to ${ProductionBranches.maxLength} characters or fewer.`;
            case "blank": return "A production branch pattern is empty.";
            case "invalidCharacter": return `"${problem.pattern}" can't contain spaces or any of these characters: ~ ^ : ? [ \\`;
            case "multipleWildcards": return `"${problem.pattern}" has more than one *. Use a single * per pattern.`;
            case "duplicate": return `"${problem.pattern}" is listed twice.`;
        }
    },
};

/** What a confirmation says before anything is sent: it names the run, the gate and the environment. */
export interface ActionPromptCopy {
    title: string;
    message: string;
    confirmTitle: string;
    isDestructive: boolean;
}

export const ActionPromptCopy = {
    approve: (build: BuildSummary, gate?: string | null): ActionPromptCopy => ({
        title: `Approve ${gate ?? build.workflowName ?? "this workflow"}?`,
        message: `This approves the workflow for ${build.branch} in ${build.projectName}.`,
        confirmTitle: "Approve",
        isDestructive: false,
    }),

    reject: (build: BuildSummary): ActionPromptCopy => ({
        title: `Reject ${BuildSummary.openApprovalJob(build)?.name ?? build.workflowName ?? "this approval"}?`,
        message: `This cancels the workflow for ${build.branch}. Its remaining jobs will not run.`,
        confirmTitle: "Reject",
        isDestructive: true,
    }),

    deployHold(hold: DeployHoldModel, gate?: string | null): ActionPromptCopy {
        const build = hold.build;
        const base = gate != null
            ? `This approves ${gate} for ${build.branch} in ${build.projectName}.`
            : `This approves the held deploy of ${build.branch} in ${build.projectName}.`;
        return {
            title: `Deploy ${build.branch} to ${DeployEnvironment.label(hold.environment)}?`,
            message: hold.isSuperseded ? base + " A newer build exists on this branch, so this ships older code." : base,
            confirmTitle: "Deploy",
            isDestructive: false,
        };
    },

    rejectHold: (hold: DeployHoldModel): ActionPromptCopy => ({
        title: `Reject the ${hold.environment} deploy?`,
        message: `This cancels the deploy workflow for ${hold.build.branch}. Nothing ships to ${hold.environment}.`,
        confirmTitle: "Reject",
        isDestructive: true,
    }),

    retry: (build: BuildSummary): ActionPromptCopy => ({
        title: `Retry ${build.workflowName ?? "this workflow"}?`,
        message: `This starts a new run of the workflow for ${build.branch} in ${build.projectName}.`,
        confirmTitle: "Retry",
        isDestructive: false,
    }),

    cancel: (build: BuildSummary): ActionPromptCopy => ({
        title: "Cancel this workflow?",
        message: `This cancels the whole workflow for ${build.branch}, including its other running jobs.`,
        confirmTitle: "Cancel Workflow",
        isDestructive: true,
    }),

    /** Names the project, repository, connection, branch and environment before a pipeline starts. */
    runPipeline(project: ProjectSummary, connection: string | undefined, branch: string, environment: string): ActionPromptCopy {
        const lines = [`Project: ${project.name}`];
        if (project.repository) lines.push(`Repository: ${project.repository}`);
        if (connection) lines.push(`Connection: ${connection}`);
        lines.push(`Branch: ${branch}`);
        lines.push(`Environment: ${environment === "" ? "provider default" : environment}`);
        return { title: PipelineCopy.confirmTitle, message: lines.join("\n"), confirmTitle: PipelineCopy.title, isDestructive: false };
    },
};

/** Words for starting a pipeline on a branch. */
export const PipelineCopy = {
    title: "Run pipeline",
    review: "Review pipeline",
    retryRequest: "Retry pipeline request",
    requesting: "Requesting pipeline…",
    confirmTitle: "Run this pipeline?",
    projectField: "Project",
    branchField: "Branch name",
    environmentField: "Environment (optional)",
    pipelineHelp: "Run a pipeline using this branch’s CircleCI configuration and your connected account.",
    environmentHelp: "Only set this if the pipeline accepts an env parameter. Leave it blank to use the provider default.",
    reviewHelp: "You’ll review the project and branch before confirming.",
    retryHelp: "Retrying reuses the original request ID to prevent a duplicate pipeline.",
};
