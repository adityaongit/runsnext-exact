// BuildAction.swift: workflow actions and pipeline requests, each keeping one request id across retries.
// Swift defaults the id to a new UUID; here the caller passes it, so this code needs no random source.
import { APIError } from "./api.ts";
import { Fields, type Decoder } from "../json.ts";
import { trimWhitespacesAndNewlines } from "../text.ts";

export type WorkflowAction = { kind: "approve"; approvalRequestId: string } | { kind: "retry" } | { kind: "cancel" };

export const WorkflowAction = {
    approve: (approvalRequestId: string): WorkflowAction => ({ kind: "approve", approvalRequestId }),
    retry: { kind: "retry" } as WorkflowAction,
    cancel: { kind: "cancel" } as WorkflowAction,
    name: (action: WorkflowAction) => action.kind,
    approvalRequestID: (action: WorkflowAction) => (action.kind === "approve" ? action.approvalRequestId : undefined),
};

export interface WorkflowActionRequest {
    /** The `Idempotency-Key`. */
    id: string;
    buildID: string;
    action: WorkflowAction;
    title: string;
    /** `POST /v1/builds/{buildID}/actions` body. */
    body: { action: string; approvalRequestId?: string };
}

export const WorkflowActionRequest = {
    make(buildID: string, action: WorkflowAction, id: string): WorkflowActionRequest {
        const name = WorkflowAction.name(action);
        const body: WorkflowActionRequest["body"] = { action: name };
        if (action.kind === "approve") body.approvalRequestId = action.approvalRequestId;
        return { id, buildID, action, title: name.charAt(0).toUpperCase() + name.slice(1), body };
    },
};

export interface PipelineRequest {
    /** The `Idempotency-Key`. */
    id: string;
    projectID: string;
    branch: string;
    environment: string;
    /** `POST /v1/projects/{projectID}/deploy` body; a blank environment is left out. */
    body: { branch: string; environment?: string };
}

export const PipelineRequest = {
    make(projectID: string, branch: string, environment: string, id: string): PipelineRequest {
        const trimmedBranch = trimWhitespacesAndNewlines(branch);
        const trimmedEnvironment = trimWhitespacesAndNewlines(environment);
        const body: PipelineRequest["body"] = { branch: trimmedBranch };
        if (trimmedEnvironment !== "") body.environment = trimmedEnvironment;
        return { id, projectID, branch: trimmedBranch, environment: trimmedEnvironment, body };
    },
};

export interface ActionResponse {
    id: string;
    /** pending, succeeded, failed or uncertain. Kept as a string, as in Swift. */
    status: string;
    /** The provider's reason for rejecting the request, phrased by the server for the person who asked. */
    message?: string;
}

export const decodeActionResponse: Decoder<ActionResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return { id: f.string("id"), status: f.string("status"), message: f.optString("message") };
};

export const ActionResponse = {
    /** Throws for a request the provider has not confirmed or has refused. */
    requireSuccess(response: ActionResponse): void {
        if (response.status === "uncertain") {
            throw new APIError("action_uncertain", "The provider has not confirmed this request. Refresh build status before retrying. Retry uses the original request ID.", 202);
        }
        if (response.status === "failed") {
            throw new APIError("action_failed", response.message || "The provider rejected this request. Check the project permissions, branch, and environment before trying a new request.", 422);
        }
    },
};
