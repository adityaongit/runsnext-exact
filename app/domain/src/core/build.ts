// Build.swift: a CircleCI v1.1 job-level build, decoded from its snake_case JSON.
import { BuildStatus } from "./buildStatus.ts";
import type { User } from "./project.ts";
import { User as UserOps } from "./project.ts";
import { Fields, parseISO8601, readArray, type Decoder } from "../json.ts";
import { characterCount, parseInt10, splitDroppingEmpty, trimWhitespaces, trimWhitespacesAndNewlines } from "../text.ts";

export interface PullRequest {
    headSha?: string;
    url?: string;
}

export interface WorkflowInfo {
    jobName?: string;
    workflowId?: string;
    workflowName?: string;
}

export interface Build {
    vcsUrl?: string;
    buildUrl?: string;
    buildNum: number;
    branch?: string;
    vcsRevision?: string;
    committerName?: string;
    committerEmail?: string;
    authorName?: string;
    authorEmail?: string;
    subject?: string;
    body?: string;
    why?: string;
    queuedAt?: string;
    startTime?: string;
    stopTime?: string;
    buildTimeMillis?: number;
    username?: string;
    reponame?: string;
    lifecycle?: string;
    outcome?: string;
    status?: string;
    retryOf?: number;
    workflows?: WorkflowInfo;
    pullRequests?: PullRequest[];
}

export const decodePullRequest: Decoder<PullRequest> = (json, path) => {
    const f = Fields.of(json, path);
    return { headSha: f.optString("head_sha"), url: f.optString("url") };
};

export const decodeWorkflowInfo: Decoder<WorkflowInfo> = (json, path) => {
    const f = Fields.of(json, path);
    return { jobName: f.optString("job_name"), workflowId: f.optString("workflow_id"), workflowName: f.optString("workflow_name") };
};

export const decodeBuild: Decoder<Build> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        vcsUrl: f.optString("vcs_url"),
        buildUrl: f.optString("build_url"),
        buildNum: f.int("build_num"),
        branch: f.optString("branch"),
        vcsRevision: f.optString("vcs_revision"),
        committerName: f.optString("committer_name"),
        committerEmail: f.optString("committer_email"),
        authorName: f.optString("author_name"),
        authorEmail: f.optString("author_email"),
        subject: f.optString("subject"),
        body: f.optString("body"),
        why: f.optString("why"),
        queuedAt: f.optString("queued_at"),
        startTime: f.optString("start_time"),
        stopTime: f.optString("stop_time"),
        buildTimeMillis: f.optInt("build_time_millis"),
        username: f.optString("username"),
        reponame: f.optString("reponame"),
        lifecycle: f.optString("lifecycle"),
        outcome: f.optString("outcome"),
        status: f.optString("status"),
        retryOf: f.optInt("retry_of"),
        workflows: f.opt("workflows", decodeWorkflowInfo),
        pullRequests: f.opt("pull_requests", readArray(decodePullRequest)),
    };
};

const MERGE_PREFIX = /^Merge pull request #([0-9]+)/;
const SQUASH_SUFFIX = /\s*\(#([0-9]+)\)\s*$/;

const mergedPullRequestNumber = (b: Build): number | undefined => {
    if (b.subject === undefined) return undefined;
    const match = MERGE_PREFIX.exec(b.subject) ?? SQUASH_SUFFIX.exec(b.subject);
    return match ? parseInt10(match[1] as string) : undefined;
};

const squashTitle = (b: Build): string | undefined => {
    if (b.subject === undefined) return undefined;
    const match = SQUASH_SUFFIX.exec(b.subject);
    if (!match) return undefined;
    const title = trimWhitespaces(b.subject.slice(0, match.index));
    return title === "" ? undefined : title;
};

const vcsType = (b: Build): "gh" | "bb" => (b.vcsUrl !== undefined && !b.vcsUrl.includes("github.com") && b.vcsUrl.includes("bitbucket.org") ? "bb" : "gh");

const authorDisplayName = (b: Build): string | undefined => {
    for (const candidate of [b.authorName, b.committerName]) {
        const name = candidate === undefined ? "" : trimWhitespaces(candidate);
        if (name !== "") return name;
    }
    for (const email of [b.authorEmail, b.committerEmail]) {
        const local = email === undefined ? undefined : splitDroppingEmpty(email, "@")[0];
        if (local) return local;
    }
    return undefined;
};

const commitSubject = (b: Build): string => {
    const subject = b.subject === undefined ? "" : trimWhitespacesAndNewlines(b.subject);
    if (subject === "") return "No commit message";
    const suffix = ` into ${b.branch}`;
    return b.branch !== undefined && subject.endsWith(suffix) ? subject.slice(0, subject.length - suffix.length) : subject;
};

const activityDate = (b: Build): Date | undefined => {
    if (b.startTime !== undefined) return parseISO8601(b.startTime);
    if (b.queuedAt !== undefined) return parseISO8601(b.queuedAt);
    if (b.stopTime !== undefined) return parseISO8601(b.stopTime);
    return undefined;
};

/** Build.swift's computed properties, as functions of the build. */
export const Build = {
    id: (b: Build) => `${b.username ?? ""}/${b.reponame ?? ""}/${b.buildNum}`,
    projectOrganizationName: (b: Build) => b.username,
    projectRepositoryName: (b: Build) => b.reponame ?? "unknown",
    buildStatus: (b: Build) => BuildStatus.of(b.status, b.outcome, b.lifecycle),
    projectSlug: (b: Build) => (b.username !== undefined && b.reponame !== undefined ? `${b.username}/${b.reponame}` : "unknown"),
    vcsType,
    authorDisplayName,
    commitSubject,

    truncatedSubject(b: Build): string {
        const text = commitSubject(b);
        return characterCount(text) > 50 ? Array.from(text).slice(0, 47).join("") + "..." : text;
    },

    activityDate,

    /** When the build reached the state a notification would be about. */
    stateChangeDate: (b: Build): Date | undefined =>
        BuildStatus.isTerminal(Build.buildStatus(b)) && b.stopTime !== undefined ? parseISO8601(b.stopTime) : activityDate(b),

    workflowUrl: (b: Build) =>
        b.workflows?.workflowId === undefined ? undefined : `https://app.circleci.com/pipelines/workflows/${b.workflows.workflowId}`,

    /** Falls back to the PR named in a merge commit, so a build on `main` still links to the PR that landed. */
    pullRequestUrl(b: Build): string | undefined {
        const url = b.pullRequests?.[0]?.url;
        if (url !== undefined && url !== "") return url;
        const repoUrl = b.vcsUrl?.replace(/^\/+|\/+$/g, "");
        const number = mergedPullRequestNumber(b);
        if (vcsType(b) !== "gh" || !repoUrl || number === undefined) return undefined;
        return `${repoUrl}/pull/${number}`;
    },

    /** The PR title: the first line of a merge commit's body, or the text before a squash merge's number. */
    pullRequestTitle(b: Build): string | undefined {
        if (b.subject === undefined) return undefined;
        if (!MERGE_PREFIX.test(b.subject)) return squashTitle(b);
        const first = b.body === undefined ? undefined : splitDroppingEmpty(b.body, "\n")[0];
        const title = first === undefined ? "" : trimWhitespaces(first);
        return title === "" ? undefined : title;
    },

    rowSubject: (b: Build) => squashTitle(b) ?? commitSubject(b),

    /** `authorDisplayName(excluding:)`: nil when the author is the signed-in user. */
    authorDisplayNameExcluding(b: Build, user: User | undefined): string | undefined {
        const author = authorDisplayName(b);
        if (author === undefined || user === undefined) return author;
        const mine = UserOps.identities(user);
        if (mine.has(author.toLowerCase())) return undefined;
        if (b.authorEmail !== undefined && mine.has(b.authorEmail.toLowerCase())) return undefined;
        return author;
    },

    pullRequestNumber(b: Build): number | undefined {
        const url = b.pullRequests?.[0]?.url;
        const last = url === undefined ? undefined : splitDroppingEmpty(url, "/").pop();
        const number = last === undefined ? undefined : parseInt10(last);
        return number ?? mergedPullRequestNumber(b);
    },

    autoApproveLabel: (b: Build) => b.workflows?.workflowName || b.workflows?.jobName || `Build #${b.buildNum}`,

    startedDate: (b: Build) => (b.startTime === undefined ? undefined : parseISO8601(b.startTime)),
    stoppedDate: (b: Build) => (b.stopTime === undefined ? undefined : parseISO8601(b.stopTime)),
};
