// ios/RunsnextTests/ClientTests.swift (ContractTests and the pure parts of APIClientTests)
// and ios/RunsnextTests/SharedContractTests.swift.
import { describe, expect, test } from "bun:test";
import {
    APIError,
    ActionPromptCopy,
    ActivityDay,
    BuildStatus,
    BuildSummary,
    DecodeError,
    Fields,
    MergedBranchRow,
    RunCopy,
    SafeLink,
    WidgetSnapshot,
    WorkspaceResponse,
    apiErrorFromResponse,
    decodeBuildDetail,
    decodeCachedWorkspaceSnapshot,
    decodeProjectListResponse,
    decodeRepositoriesResponse,
    decodeWorkspaceResponse,
    type ActivityEvent,
    type BuildJob,
    type ProjectSummary,
    type Provider,
} from "../src/index.ts";
import { at, fixture } from "./support.ts";

const run = (status: string, jobs: BuildJob[] | undefined, provider: Provider = "circleci"): BuildSummary => ({
    id: "run", projectId: "project", provider, projectName: "API", branch: "main", status, updatedAt: at(0), jobs,
});

describe("ContractTests", () => {
    test("repository contract decodes fractional and whole seconds with missing optional fields", () => {
        const response = decodeRepositoriesResponse(fixture("repositories"));
        expect(response.items.length).toBe(1);
        const builds = response.items[0]!.builds;
        expect(builds.length).toBe(2);
        expect(BuildStatus.isPending(BuildSummary.normalizedStatus(builds[0]!))).toBe(true);
        expect(builds[1]!.author).toBeUndefined();
        expect(builds[1]!.provider).toBe("vercel");
        expect(BuildStatus.isSuccess(BuildSummary.normalizedStatus(builds[1]!))).toBe(true);
    });

    test("repository contract names the open approval gate", () => {
        const builds = decodeRepositoriesResponse(fixture("repositories")).items[0]!.builds;
        expect(BuildSummary.openApprovalJob(builds[0]!)?.name).toBe("hold-for-deploy");
        expect(BuildSummary.openApprovalJob(builds[0]!)?.approvalRequestId).toBe("approval-42");
        expect(BuildSummary.canArmAutoApprove(builds[0]!)).toBe(true);
        expect(builds[1]!.jobs).toEqual([]);
        expect(BuildSummary.openApprovalJob(builds[1]!)).toBeUndefined();
        expect(BuildSummary.canArmAutoApprove(builds[1]!)).toBe(false);
    });

    test("auto-approve is offered only while a gate is still ahead", () => {
        const job: BuildJob = { id: "1", name: "build", status: "running" };
        const gate = (status: string): BuildJob => ({ id: "2", name: "hold", status, approvalRequestId: "request" });
        expect(BuildSummary.canArmAutoApprove(run("running", [job, gate("queued")]))).toBe(true); // a gate the run has not reached yet
        expect(BuildSummary.canArmAutoApprove(run("approval", [job, gate("approval")]))).toBe(true); // the gate the run is stopped at
        expect(BuildSummary.canArmAutoApprove(run("running", [job, gate("success")]))).toBe(false); // the gate was already approved
        expect(BuildSummary.canArmAutoApprove(run("running", [job]))).toBe(false); // the workflow has no gate
        expect(BuildSummary.canArmAutoApprove(run("success", [gate("approval")]))).toBe(false); // the run has finished
        expect(BuildSummary.canArmAutoApprove(run("running", [], "vercel"))).toBe(false); // Vercel has no gates
        expect(BuildSummary.canArmAutoApprove(run("running", undefined))).toBe(true); // unknown jobs keep the earlier behaviour
        expect(BuildSummary.openApprovalJob(run("running", [job, gate("queued")]))).toBeUndefined(); // not stopped at the gate yet
    });

    test("build summary keeps jobs when cached", () => {
        const response = decodeRepositoriesResponse(fixture("repositories"));
        const cached = decodeRepositoriesResponse(JSON.parse(JSON.stringify(response)));
        expect(cached).toEqual(response);
        expect(BuildSummary.openApprovalJob(cached.items[0]!.builds[0]!)?.name).toBe("hold-for-deploy");
    });

    test("both apps name the gate and warn when a hold is superseded", () => {
        const build: BuildSummary = {
            id: "b1", projectId: "p1", provider: "circleci", projectName: "payments-api", branch: "develop",
            status: "approval", updatedAt: at(0), workflowName: "devnet-manual-deploy",
        };
        const copy = ActionPromptCopy.deployHold({ build, environment: "devnet", isSuperseded: true }, "approve-devnet-deploy");
        expect(copy.title).toBe("Deploy develop to devnet?");
        expect(copy.message.startsWith("This approves approve-devnet-deploy for develop in payments-api.")).toBe(true);
        expect(copy.message.includes("ships older code")).toBe(true);
        expect(ActionPromptCopy.approve(build, undefined).title).toBe("Approve devnet-manual-deploy?");
        expect(RunCopy.approvalSubtitle(build)).toBe("develop • devnet-manual-deploy");
    });

    test("both apps spell statuses, days and pipelines the same way", () => {
        expect(RunCopy.statusTitle("success")).toBe("Succeeded");
        expect(RunCopy.statusTitle("approval")).toBe("Needs approval");
        expect(RunCopy.statusTitle("infrastructure_fail")).toBe("Infrastructure failed");
        expect(RunCopy.statusTitle("not_run")).toBe("Not run");
        expect(RunCopy.statusTitle("something-new")).toBe("Unknown status");
        expect(RunCopy.openPullRequest(1207)).toBe("Open pull request #1207");
        expect(RunCopy.openPullRequest(undefined)).toBe("Open pull request");

        const now = new Date();
        expect(RunCopy.dayTitle(now, now)).toBe("Today");
        expect(RunCopy.dayTitle(new Date(now.getTime() - 86_400_000), now)).toBe("Yesterday");

        const project: ProjectSummary = { id: "circleci:api", connectionId: "c", provider: "circleci", name: "API", repository: "example/api", isWatched: true };
        const copy = ActionPromptCopy.runPipeline(project, "example", "main", "");
        expect(copy.title).toBe("Run this pipeline?");
        expect(copy.confirmTitle).toBe("Run pipeline");
        expect(copy.message).toBe("Project: API\nRepository: example/api\nConnection: example\nBranch: main\nEnvironment: provider default");
    });

    test("activity groups by day, newest first", () => {
        const noon = new Date(2026, 10, 27, 12);
        const event = (id: string, date: Date): ActivityEvent => ({ id, buildId: id, projectName: "API", branch: "main", status: "success", occurredAt: date });
        const days = ActivityDay.group([
            event("a", new Date(noon.getTime() - 86_400_000)),
            event("b", noon),
            event("c", new Date(noon.getTime() + 3_600_000)),
        ]);
        expect(days.map((d) => d.events.map((e) => e.id))).toEqual([["c", "b"], ["a"]]);
    });

    test("viewer logins come from CircleCI connections and hide the viewer's own name", () => {
        const workspace = decodeWorkspaceResponse(fixture("workspace"));
        expect(WorkspaceResponse.viewerLogins(workspace)).toEqual(new Set(["example"]));

        const mine: BuildSummary = { id: "run", projectId: "project", provider: "circleci", projectName: "API", branch: "main", status: "success", author: "Example", updatedAt: at(0) };
        const row = MergedBranchRow.make({ branch: "main", circleCIBuild: mine, vercelDeployments: [], deployBadges: [], isAutoApproveArmed: false });
        expect(MergedBranchRow.authorExcluding(row, WorkspaceResponse.viewerLogins(workspace))).toBeUndefined();
        expect(MergedBranchRow.authorExcluding(row, new Set(["someone-else"]))).toBe("Example");
        expect(BuildSummary.authorExcluding(mine, WorkspaceResponse.viewerLogins(workspace))).toBeUndefined();
    });

    test("build contract includes the action-scoped approval identifier", () => {
        const detail = decodeBuildDetail(fixture("build-detail"));
        expect(detail.jobs[1]?.approvalRequestId).toBe("approval-42");
        expect(detail.environment).toBe("devnet");
        expect(detail.finishedAt).toBeUndefined();
        expect(detail.id).toBe("00000000-0000-4000-8000-000000000003");
        expect(detail.branch).toBe("feature/checkout");
        expect(detail.availableActions).toEqual(["approve", "cancel"]);
    });

    test("workspace reads a watched project without run history", () => {
        const workspace = decodeWorkspaceResponse(fixture("workspace"));
        const project = workspace.projects[0]!;
        expect(project.connectionId).toBe(workspace.connections[0]!.id);
        expect(project.isWatched).toBe(true);
        expect(project.monitoringMode).toBe("webhook");
        expect(workspace.preferences.approval).toBe(true);
        expect(WorkspaceResponse.productionBranches(workspace)).toEqual(["main", "release/*"]);
        expect(WorkspaceResponse.supportsProductionBranches(workspace)).toBe(true);
        expect(workspace.watchLimit).toBe(10);
        expect(workspace.repositories.items[0]?.builds).toEqual([]);
    });

    test("build detail keeps the flat wire format when cached", () => {
        const detail = decodeBuildDetail(fixture("build-detail"));
        const object = JSON.parse(JSON.stringify(detail));
        expect(object.summary).toBeUndefined();
        expect(object.id).toBe("00000000-0000-4000-8000-000000000003");
        expect(object.status).toBe("approval");
        const cached = decodeBuildDetail(object);
        expect(cached).toEqual(detail);
        expect(cached.jobs[1]?.approvalRequestId).toBe("approval-42");
    });

    // testLiveActivityWireStateUsesEpochSeconds is not ported: Live Activities are Apple-only.

    test("widget projection uses the repository contract and credential identity", () => {
        const snapshot = WidgetSnapshot.fromRepositories(decodeRepositoriesResponse(fixture("repositories")), "credential-a");
        expect(snapshot.credentialFingerprint).toBe("credential-a");
        expect(snapshot.updatedAt).toEqual(at(1_792_137_721));
        expect(snapshot.builds.map((b) => b.repositoryID)).toEqual(["github.com/example/mobile-api", "github.com/example/mobile-api"]);
        expect(snapshot.builds.map((b) => b.projectName)).toEqual(["example/mobile-api", "mobile-api-preview"]);
        expect(snapshot.builds.map((b) => b.status)).toEqual(["approval", "success"]);
    });

    test("build deep link round-trips provider-qualified identifiers", () => {
        const identifier = "circleci:gh/fntune/api:run?x=1&y=2";
        expect(SafeLink.buildID(SafeLink.build(identifier))).toBe(identifier);
        expect(SafeLink.buildID("https://example.com/build?id=123")).toBeUndefined();
        expect(SafeLink.web("javascript:alert(1)")).toBeUndefined();
        expect(SafeLink.web("file:///tmp/private")).toBeUndefined();
        expect(SafeLink.web("https://app.circleci.com/pipelines")).toBeDefined();
    });

    test("unknown status is not actionable", () => {
        const text = JSON.stringify(decodeRepositoriesResponse(fixture("repositories"))).replace(/approval/g, "future_status");
        const decoded = decodeRepositoriesResponse(JSON.parse(text));
        expect(BuildSummary.isActive(decoded.items[0]!.builds[0]!)).toBe(false);
    });
});

describe("SharedContractTests", () => {
    test("canonical approval and legacy provider states share lifecycle semantics", () => {
        expect(BuildStatus.isPending(BuildStatus.from("approval"))).toBe(true);
        expect(BuildStatus.isPending(BuildStatus.from("on_hold"))).toBe(true);
        expect(BuildStatus.isTerminal(BuildStatus.from("approval"))).toBe(false);
        expect(BuildStatus.isRunning(BuildStatus.from("queued"))).toBe(true);
        expect(BuildStatus.isFailure(BuildStatus.from("infrastructure_fail"))).toBe(true);
        expect(BuildStatus.from("future_status")).toBe("unknown");
    });

    test("project list reads the server watch limit and accepts older responses", () => {
        expect(decodeProjectListResponse({ items: [], watchLimit: 7 }).watchLimit).toBe(7);
        expect(decodeProjectListResponse({ items: [] }).watchLimit).toBeUndefined();
    });

    test("API dates accept both server timestamp formats and reject invalid values", () => {
        const read = (date: string) => Fields.of({ date }).date("date");
        expect(read("2026-10-16T08:02:01.250Z").getTime() - read("2026-10-16T08:02:01Z").getTime()).toBe(250);
        expect(() => read("not-a-date")).toThrow(DecodeError);
    });
});

describe("APIClientTests, the error mapping", () => {
    test("a rate-limited response carries the server message", () => {
        const error = apiErrorFromResponse(429, JSON.stringify(fixture("rate-limited")), "30");
        expect(error).toBeInstanceOf(APIError);
        expect([error.code, error.message, error.status, error.retryAfter]).toEqual(["rate_limited", "Too many changes in a short time. Try again in 30 seconds.", 429, 30]);
        expect(error.isRateLimited).toBe(true);
        expect(error.requiresSignIn).toBe(false);
    });

    test("a rate limit without the server's message uses the shared words", () => {
        const error = apiErrorFromResponse(429, "Too Many Requests", null);
        expect([error.code, error.message, error.status, error.retryAfter]).toEqual(["http_429", RunCopy.rateLimited, 429, undefined]);
    });

    test("an unauthorized response requires sign-in", () => {
        expect(apiErrorFromResponse(401, `{"error":{"code":"expired","message":"Sign in again"}}`).requiresSignIn).toBe(true);
    });
});

describe("Saved workspace", () => {
    test("round-trips through JSON with its etag", () => {
        const snapshot = { workspace: decodeWorkspaceResponse(fixture("workspace")), etag: `"workspace-42"` };
        expect(decodeCachedWorkspaceSnapshot(JSON.parse(JSON.stringify(snapshot)))).toEqual(snapshot);
    });
});
