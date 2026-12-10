// ios/RunsnextTests/BuildRequestTests.swift. The first Swift test sends the request through APIClient;
// here it checks the request's body and identity, which is what the transport sends.
import { describe, expect, test } from "bun:test";
import { APIError, ActionResponse, PipelineRequest, WorkflowAction, WorkflowActionRequest, decodeActionResponse } from "../src/index.ts";

const thrown = (f: () => void): APIError => {
    try {
        f();
    } catch (error) {
        return error as APIError;
    }
    throw new Error("expected a throw");
};

describe("BuildRequestTests", () => {
    test("approval sends the job approval identifier and keeps its request identity", () => {
        const request = WorkflowActionRequest.make("build-1", WorkflowAction.approve("approval-job-2"), "request-1");
        expect(request.id).toBe("request-1");
        expect(request.title).toBe("Approve");
        expect(request.body).toEqual({ action: "approve", approvalRequestId: "approval-job-2" });
        expect(() => ActionResponse.requireSuccess(decodeActionResponse({ id: "saved-request", status: "succeeded" }))).not.toThrow();
        expect(WorkflowActionRequest.make("b", WorkflowAction.retry, "r").body).toEqual({ action: "retry" });
    });

    test("unconfirmed or rejected provider results remain errors for the caller", () => {
        expect(thrown(() => ActionResponse.requireSuccess({ id: "request", status: "uncertain" })).code).toBe("action_uncertain");
        expect(thrown(() => ActionResponse.requireSuccess({ id: "request", status: "failed" })).code).toBe("action_failed");
        expect(() => ActionResponse.requireSuccess({ id: "request", status: "succeeded" })).not.toThrow();
    });

    test("a rejection shows the provider reason when the server sends one", () => {
        const decoded = decodeActionResponse(JSON.parse(`{"id":"request","status":"failed","message":"CircleCI rejected this request: Branch not found"}`));
        const error = thrown(() => ActionResponse.requireSuccess(decoded));
        expect(error.code).toBe("action_failed");
        expect(error.message).toBe("CircleCI rejected this request: Branch not found");
        const older = decodeActionResponse(JSON.parse(`{"id":"request","status":"failed"}`));
        expect(older.message).toBeUndefined();
        expect(thrown(() => ActionResponse.requireSuccess(older)).message).toBe(
            "The provider rejected this request. Check the project permissions, branch, and environment before trying a new request.");
    });

    test("pipeline request omits an unspecified environment and trims the branch", () => {
        expect(PipelineRequest.make("project", " feature/native\n", " \n", "r1").body).toEqual({ branch: "feature/native" });
        expect(PipelineRequest.make("project", "main", " staging ", "r2").body).toEqual({ branch: "main", environment: "staging" });
    });
});
