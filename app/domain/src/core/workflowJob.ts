// WorkflowJob.swift: CircleCI v2 workflow jobs, pending approvals and armed auto-approvals.
import type { Build } from "./build.ts";
import { Build as BuildOps } from "./build.ts";
import { Fields, readArray, type Decoder } from "../json.ts";

export interface WorkflowJob {
    id: string;
    name: string;
    projectSlug?: string;
    status: string;
    type?: string;
    approvedBy?: string;
    startedAt?: string;
    stoppedAt?: string;
    jobNumber?: number;
}

export const decodeWorkflowJob: Decoder<WorkflowJob> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        id: f.string("id"),
        name: f.string("name"),
        projectSlug: f.optString("project_slug"),
        status: f.string("status"),
        type: f.optString("type"),
        approvedBy: f.optString("approved_by"),
        startedAt: f.optString("started_at"),
        stoppedAt: f.optString("stopped_at"),
        jobNumber: f.optInt("job_number"),
    };
};

export const decodeWorkflowJobsResponse: Decoder<{ items: WorkflowJob[]; nextPageToken?: string }> = (json, path) => {
    const f = Fields.of(json, path);
    return { items: f.req("items", readArray(decodeWorkflowJob)), nextPageToken: f.optString("next_page_token") };
};

const isApprovalJob = (j: WorkflowJob) => j.type === "approval";

export const WorkflowJob = {
    isApprovalJob,
    /** Only `on_hold` waits on a person; a `blocked` approval waits on upstream jobs. */
    isPendingApproval: (j: WorkflowJob) => isApprovalJob(j) && j.status === "on_hold" && j.approvedBy === undefined,
    isApproved: (j: WorkflowJob) => isApprovalJob(j) && j.approvedBy !== undefined,
    canStillRequireApproval: (j: WorkflowJob) =>
        isApprovalJob(j) && j.approvedBy === undefined && ["blocked", "on_hold", "not_run"].includes(j.status),
    isActive: (j: WorkflowJob) => ["running", "queued", "blocked", "on_hold"].includes(j.status),
};

export interface PendingApproval {
    id: string;
    workflowId: string;
    jobId: string;
    jobName: string;
    build: Build;
}

export const PendingApproval = {
    make: (workflowId: string, job: WorkflowJob, build: Build): PendingApproval =>
        ({ id: `${workflowId}-${job.id}`, workflowId, jobId: job.id, jobName: job.name, build }),

    /** A newer build on the same branch from another workflow replaces this approval. */
    isSuperseded: (approval: PendingApproval, builds: readonly Build[]) =>
        builds.some((b) => b.branch === approval.build.branch && b.buildNum > approval.build.buildNum && b.workflows?.workflowId !== approval.workflowId),
};

export interface ArmedAutoApproval {
    /** Also the id. */
    workflowId: string;
    buildId: string;
    buildNumber: number;
    projectSlug: string;
    branch?: string;
    label: string;
    buildUrl?: string;
    author?: string;
    armedAt: Date;
}

export const ArmedAutoApproval = {
    /** Undefined for a build with no workflow. `armedAt` replaces Swift's `Date()` default. */
    make(build: Build, armedAt: Date): ArmedAutoApproval | undefined {
        const workflowId = build.workflows?.workflowId;
        if (workflowId === undefined) return undefined;
        return {
            workflowId,
            buildId: BuildOps.id(build),
            buildNumber: build.buildNum,
            projectSlug: BuildOps.projectSlug(build),
            branch: build.branch,
            label: BuildOps.autoApproveLabel(build),
            buildUrl: BuildOps.workflowUrl(build) ?? build.buildUrl,
            author: BuildOps.authorDisplayName(build),
            armedAt,
        };
    },
};
