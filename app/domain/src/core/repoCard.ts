// RepoCard.swift: one repository card merged from CircleCI builds and Vercel deployments.
import type { Build } from "./build.ts";
import { Build as BuildOps } from "./build.ts";
import { BuildStatus } from "./buildStatus.ts";
import type { WatchedProject } from "./project.ts";
import type { VercelDeployment, WatchedVercelProject } from "./vercel.ts";

export interface RepoCard {
    /** The CircleCI project id (`gh/org/repo`), or `vercel:<projectId>` with no CircleCI side. */
    id: string;
    title: string;
    circleCI?: WatchedProject;
    vercel: WatchedVercelProject[];
    branches: BranchActivity[];
}

export interface BranchActivity {
    /** Also the id. */
    branch: string;
    build?: Build;
    span?: WorkflowSpan;
    deployments: BranchDeployment[];
}

export interface BranchDeployment {
    project: WatchedVercelProject;
    /** Its `uid` is the id. */
    deployment: VercelDeployment;
}

/** The builds endpoint is job-level, so a workflow spans its earliest job start to its latest job stop. */
export interface WorkflowSpan {
    started?: Date;
    stopped?: Date;
}

const minDate = (dates: (Date | undefined)[]) => extreme(dates, (a, b) => a < b);
const maxDate = (dates: (Date | undefined)[]) => extreme(dates, (a, b) => a > b);
function extreme(dates: (Date | undefined)[], better: (a: number, b: number) => boolean): Date | undefined {
    let best: Date | undefined;
    for (const d of dates) if (d && (!best || better(d.getTime(), best.getTime()))) best = d;
    return best;
}

function elapsed(since: Date, now: Date): string {
    const seconds = Math.max(0, (now.getTime() - since.getTime()) / 1000);
    if (seconds < 60) return `${Math.trunc(seconds)}s`;
    if (seconds < 3600) return `${Math.trunc(seconds / 60)}m`;
    if (seconds < 86400) return `${Math.trunc(seconds / 3600)}h`;
    return `${Math.trunc(seconds / 86400)}d`;
}

export const WorkflowSpan = {
    /** `WorkflowSpan(jobs:)`. A span stops only once every job is terminal. */
    of: (jobs: readonly Build[]): WorkflowSpan => ({
        started: minDate(jobs.map(BuildOps.startedDate)),
        stopped: jobs.every((j) => BuildStatus.isTerminal(BuildOps.buildStatus(j))) ? maxDate(jobs.map(BuildOps.stoppedDate)) : undefined,
    }),

    /** "running 4m", "queued", "3h ago" or "unknown". `now` replaces Swift's `Date()`. */
    label(span: WorkflowSpan, inProgress: boolean, now: Date): string {
        if (inProgress) return span.started ? `running ${elapsed(span.started, now)}` : "queued";
        const stamp = span.stopped ?? span.started;
        return stamp ? `${elapsed(stamp, now)} ago` : "unknown";
    },
};
