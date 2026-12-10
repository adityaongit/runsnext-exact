// Every contracts/examples fixture the Android app reads, decoded and run through the merge.
// Expected values were printed by the Swift RunsnextClient on the same inputs (a scratch
// executable calling WorkspacePresentation.build, ProjectCardModel and RunSpan), not written by hand.
// live-activity.json is Apple-only and not read here.
import { describe, expect, test } from "bun:test";
import {
    BuildDuration,
    BuildSummary,
    ProjectCardModel,
    RunCopy,
    RunSpan,
    WorkspacePresentation,
    WorkspaceResponse,
    apiErrorFromResponse,
    decodeAppVersionsResponse,
    decodeBuildDetail,
    decodeRepositoriesResponse,
    decodeWorkspaceResponse,
    type BuildStatus,
    type ProjectSummary,
    type WorkspacePresentation as Presentation,
} from "../src/index.ts";
import { at, fixture } from "./support.ts";

const workspace = decodeWorkspaceResponse(fixture("workspace"));
const repositories = decodeRepositoriesResponse(fixture("repositories"));
const detail = decodeBuildDetail(fixture("build-detail"));
const productionBranches = WorkspaceResponse.productionBranches(workspace);
const run3 = "00000000-0000-4000-8000-000000000003";
const deploy5 = "00000000-0000-4000-8000-000000000005";

// The Vercel side of the same repository, so the CircleCI and Vercel runs merge into one card.
const vercelProject: ProjectSummary = {
    id: "00000000-0000-4000-8000-000000000004", connectionId: "c-vercel", provider: "vercel",
    name: "mobile-api-preview", repository: "https://github.com/example/mobile-api/", isWatched: true,
};

const summary = (p: Presentation) => ({
    cards: p.repoCards.map((c) => ({
        id: c.id, title: c.title, repository: c.repository, providers: c.providersLabel, aggregate: c.aggregateStatus,
        sortOrder: c.sortOrder, builds: c.builds.map((b) => b.id),
        rows: c.branches.map((r) => ({
            branch: r.branch, circle: r.circleCIBuild?.id, vercel: r.vercelDeployments.map((b) => b.id), badges: r.deployBadges,
            armed: r.isAutoApproveArmed, aggregate: r.aggregateStatus, pr: r.pullRequestNumber, subject: r.commitSubject,
            author: r.author, preview: r.previewURL, lastRunAt: r.lastRunAt.getTime() / 1000,
        })),
    })),
    holds: p.deployHolds.map((h) => `${h.build.id}:${h.environment}:${h.isSuperseded}`),
    attention: p.attentionRuns.map((b) => b.id),
    recent: p.recentRuns.map((b) => b.id),
    pending: p.hasPendingApproval,
    active: p.hasActiveBuilds,
});

const card = {
    id: "github.com/example/mobile-api", title: "example/mobile-api", repository: "https://github.com/example/mobile-api",
    providers: "CircleCI + Vercel", aggregate: "on_hold" as BuildStatus, sortOrder: undefined, builds: [deploy5, run3],
};
const row = {
    branch: "feature/checkout", circle: run3, vercel: [deploy5], badges: [], aggregate: "on_hold" as BuildStatus,
    author: "Example Developer", preview: "https://mobile-api-git-feature-checkout.vercel.app", lastRunAt: 1792137721,
};

describe("contracts/examples", () => {
    test("every fixture decodes", () => {
        expect(workspace.projects.length).toBe(1);
        expect(repositories.items[0]?.builds.length).toBe(2);
        expect(detail.jobs.length).toBe(2);
        expect(decodeAppVersionsResponse(fixture("app-versions"))).toEqual({
            appStoreID: "6840628596", ios: { latestVersion: "1.0.2", testFlightVersion: "1.0.3" }, macos: { latestVersion: "1.0.2", testFlightVersion: undefined },
        });
        expect(apiErrorFromResponse(429, JSON.stringify(fixture("rate-limited"))).code).toBe("rate_limited");
    });

    test("workspace.json alone: one watched project with no runs", () => {
        const p = WorkspacePresentation.build({
            projects: workspace.projects, builds: workspace.repositories.items.flatMap((r) => r.builds),
            armedBuildIDs: WorkspaceResponse.armedBuildIDSet(workspace), productionBranches,
        });
        expect(summary(p)).toEqual({
            cards: [{ ...card, providers: "CircleCI", aggregate: "unknown" as BuildStatus, builds: [], rows: [] }],
            holds: [], attention: [], recent: [], pending: false, active: false,
        });
    });

    test("repositories.json merged: an approval needing attention beside its Vercel preview", () => {
        const p = WorkspacePresentation.build({
            projects: [...workspace.projects, vercelProject], builds: repositories.items.flatMap((r) => r.builds),
            armedBuildIDs: WorkspaceResponse.armedBuildIDSet(workspace), productionBranches,
        });
        expect(summary(p)).toEqual({
            cards: [{ ...card, rows: [{ ...row, armed: false, pr: undefined, subject: undefined }] }],
            holds: [], attention: [run3], recent: [deploy5], pending: true, active: false,
        });
    });

    test("build-detail.json merged: a devnet deploy hold, armed for auto-approve", () => {
        const p = WorkspacePresentation.build({
            projects: [...workspace.projects, vercelProject], builds: [detail, repositories.items[0]!.builds[1]!],
            armedBuildIDs: new Set([detail.id]), productionBranches,
        });
        expect(summary(p)).toEqual({
            cards: [{ ...card, rows: [{ ...row, armed: true, pr: 128, subject: "Fix checkout retry backoff" }] }],
            holds: [`${run3}:devnet:false`], attention: [], recent: [deploy5], pending: false, active: false,
        });
    });

    test("build-detail.json: the policies one run screen reads", () => {
        expect(BuildSummary.deployEnvironment(detail, productionBranches)).toBe("devnet");
        expect(BuildSummary.isDeployHold(detail, productionBranches)).toBe(true);
        expect(BuildSummary.canArmAutoApprove(detail)).toBe(true);
        expect(BuildSummary.openApprovalJob(detail)?.name).toBe("Approve deployment");
        expect(RunCopy.approvalSubtitle(detail)).toBe("feature/checkout • Approve deployment");
        expect(RunCopy.branchWithNumber(detail)).toBe("feature/checkout #128");
        expect(BuildSummary.safePullRequestURL(detail)).toBe("https://github.com/example/mobile-api/pull/128");
        const now = at(1_792_137_720 + 600);
        expect(RunSpan.label(detail, at(0), now)).toBe("10m ago");
        expect(RunSpan.label(repositories.items[0]!.builds[1], at(0), now)).toBe("9m ago");
    });

    test("repositories.json: per-project cards, attention and durations", () => {
        const cards = ProjectCardModel.watchedProjects([...workspace.projects, vercelProject], repositories.items.flatMap((r) => r.builds));
        expect(cards.map((c) => `${c.id}:${c.aggregateStatus}:${c.branches.map((b) => b.name)}`)).toEqual([
            "circleci:00000000-0000-4000-8000-000000000002:on_hold:feature/checkout",
            "vercel:00000000-0000-4000-8000-000000000004:success:feature/checkout",
        ]);
        expect(ProjectCardModel.attentionRuns(cards).map((b) => b.id)).toEqual([run3]);
        expect(repositories.items[0]!.builds.map(BuildDuration.of)).toEqual([
            { kind: "elapsed", since: at(1792137600) },
            { kind: "notStarted" },
        ]);
    });
});
