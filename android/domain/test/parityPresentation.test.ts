// ios/RunsnextTests/ParityPresentationTests.swift
import { describe, expect, test } from "bun:test";
import { BuildSummary, ProductionBranches, SafeLink, WorkspacePresentation, type ProjectFollowMode, type ProjectSummary, type Provider } from "../src/index.ts";
import { at } from "./support.ts";

const project = (p: { id: string; provider?: Provider; name: string; repository?: string; watched?: boolean; followMode?: ProjectFollowMode }): ProjectSummary => ({
    id: p.id, connectionId: `conn-${p.provider ?? "circleci"}`, provider: p.provider ?? "circleci",
    name: p.name, repository: "repository" in p ? p.repository : "https://github.com/org/app", isWatched: p.watched ?? true,
    monitoringMode: "webhook", followMode: p.followMode ?? "all",
});

const build = (b: {
    id: string; projectId: string; provider?: Provider; projectName?: string; branch?: string; status?: string;
    started?: number; updated?: number; workflowName?: string; environment?: string; commitMessage?: string;
    prNumber?: number; prURL?: string; previewURL?: string;
}): BuildSummary => ({
    id: b.id, projectId: b.projectId, provider: b.provider ?? "circleci", projectName: b.projectName ?? "app",
    branch: b.branch ?? "main", status: b.status ?? "success", commit: "abc1234", author: "octocat",
    startedAt: at(b.started ?? 100), finishedAt: undefined, updatedAt: at(b.updated ?? b.started ?? 100),
    url: "https://app.circleci.com/pipelines/gh/org/app/1", environment: b.environment, commitMessage: b.commitMessage,
    workflowName: b.workflowName, pullRequestNumber: b.prNumber, pullRequestUrl: b.prURL, previewUrl: b.previewURL,
});

describe("ParityPresentationTests", () => {
    test("merges CircleCI and Vercel by normalized repository and preserves the branch union", () => {
        const circle = project({ id: "c1", provider: "circleci", name: "app", repository: "https://github.com/org/app.git" });
        const vercel = project({ id: "v1", provider: "vercel", name: "app-web", repository: "https://github.com/org/app/" });
        const presentation = WorkspacePresentation.build({
            projects: [circle, vercel],
            builds: [
                build({ id: "b1", projectId: "c1", branch: "feat/pay", status: "running", started: 200, commitMessage: "Add payments", prNumber: 42, prURL: "https://github.com/org/app/pull/42" }),
                build({ id: "d1", projectId: "v1", provider: "vercel", projectName: "app-web", branch: "feat/pay", started: 210, environment: "preview", previewURL: "https://app-git-feat-pay.vercel.app" }),
                build({ id: "d2", projectId: "v1", provider: "vercel", projectName: "app-web", branch: "docs-only", started: 150, environment: "preview" }),
            ],
            armedBuildIDs: new Set(["b1"]),
            productionBranches: ProductionBranches.defaults,
        });

        expect(presentation.repoCards.length).toBe(1);
        const card = presentation.repoCards[0]!;
        expect(card.title).toBe("app");
        expect(card.providersLabel).toBe("CircleCI + Vercel");
        expect(card.branches.map((r) => r.branch)).toEqual(["feat/pay", "docs-only"]);
        expect(card.branches[0]?.circleCIBuild?.id).toBe("b1");
        expect(card.branches[0]?.vercelDeployments.map((b) => b.id)).toEqual(["d1"]);
        expect(card.branches[0]?.pullRequestNumber).toBe(42);
        expect(card.branches[0]?.previewURL).toBe("https://app-git-feat-pay.vercel.app");
        expect(card.branches[0]?.isAutoApproveArmed).toBe(true);
        expect(presentation.hasActiveBuilds).toBe(true);
    });

    test("separates deploy holds from regular attention and marks superseded holds", () => {
        const circle = project({ id: "c1", name: "api" });
        const presentation = WorkspacePresentation.build({
            projects: [circle],
            builds: [
                build({ id: "hold-old", projectId: "c1", branch: "feat/a", status: "approval", started: 100, workflowName: "devnet-manual-deploy" }),
                build({ id: "newer-on-a", projectId: "c1", branch: "feat/a", status: "running", started: 200, workflowName: "test" }),
                build({ id: "regular-approval", projectId: "c1", branch: "release", status: "approval", started: 150, workflowName: "release-pipeline" }),
                build({ id: "live-devnet", projectId: "c1", branch: "feat/live", status: "success", started: 300, workflowName: "devnet-manual-deploy" }),
            ],
            productionBranches: ProductionBranches.defaults,
        });

        expect(presentation.deployHolds.length).toBe(1);
        expect(presentation.deployHolds[0]?.build.id).toBe("hold-old");
        expect(presentation.deployHolds[0]?.environment).toBe("devnet");
        expect(presentation.deployHolds[0]?.isSuperseded).toBe(true);

        expect(presentation.attentionRuns.map((b) => b.id)).toEqual(["regular-approval"]);
        expect(presentation.hasPendingApproval).toBe(true);

        const liveRow = presentation.repoCards[0]?.branches.find((r) => r.branch === "feat/live");
        expect(liveRow?.deployBadges).toEqual([{ environment: "devnet", isDeploying: false }]);
    });

    test("build-and-deploy on a custom production branch is neither a devnet badge nor a hold", () => {
        const circle = project({ id: "c1", name: "api" });
        const builds = [
            build({ id: "release-hold", projectId: "c1", branch: "release/2.4", status: "approval", started: 400, workflowName: "build-and-deploy" }),
            build({ id: "trunk-live", projectId: "c1", branch: "Trunk", status: "success", started: 300, workflowName: "build-and-deploy" }),
            build({ id: "feature-live", projectId: "c1", branch: "feat/x", status: "success", started: 200, workflowName: "build-and-deploy" }),
            build({ id: "main-hold", projectId: "c1", branch: "main", status: "approval", started: 100, workflowName: "build-and-deploy" }),
        ];

        // With the defaults, release/2.4 and trunk are devnet deploys; main is production.
        const defaults = WorkspacePresentation.build({ projects: [circle], builds, productionBranches: ProductionBranches.defaults });
        expect(defaults.deployHolds.map((h) => h.build.id)).toEqual(["release-hold"]);
        expect(defaults.attentionRuns.map((b) => b.id)).toEqual(["main-hold"]);
        expect(defaults.repoCards[0]?.branches.find((r) => r.branch === "Trunk")?.deployBadges).toEqual([{ environment: "devnet", isDeploying: false }]);

        // With trunk and release/* as production, those runs ship to production and main is a devnet deploy.
        const custom = WorkspacePresentation.build({ projects: [circle], builds, productionBranches: ["trunk", "release/*"] });
        expect(custom.deployHolds.map((h) => h.build.id)).toEqual(["main-hold"]);
        expect(custom.deployHolds[0]?.environment).toBe("devnet");
        expect(custom.attentionRuns.map((b) => b.id)).toEqual(["release-hold"]);
        const badges = Object.fromEntries(custom.repoCards[0]!.branches.map((r) => [r.branch, r.deployBadges]));
        expect(badges["Trunk"]).toEqual([]);
        expect(badges["release/2.4"]).toEqual([]);
        expect(badges["feat/x"]).toEqual([{ environment: "devnet", isDeploying: false }]);
    });

    test("production branches only change build-and-deploy runs", () => {
        const manual = build({ id: "m", projectId: "c1", branch: "main", status: "approval", workflowName: "devnet-manual-deploy" });
        const sigma = build({ id: "s", projectId: "c1", branch: "release/1", status: "approval", workflowName: "sigma-manual-deploy" });
        const explicit = build({ id: "e", projectId: "c1", branch: "release/1", status: "approval", workflowName: "build-and-deploy", environment: "devnet" });
        const wildcard = ["*"];
        expect(BuildSummary.deployEnvironment(manual, wildcard)).toBe("devnet");
        expect(BuildSummary.deployEnvironment(sigma, wildcard)).toBe("sigma");
        expect(BuildSummary.deployEnvironment(explicit, ["release/*"])).toBeUndefined();
        expect(BuildSummary.isDeployHold(explicit, ["release/*"])).toBe(false);
        expect(BuildSummary.deployEnvironment(explicit, ["main"])).toBe("devnet");
        expect(BuildSummary.isDeployHold(explicit, ["main"])).toBe(true);
        expect(BuildSummary.deployEnvironment(build({ id: "v", projectId: "v1", provider: "vercel", branch: "feat", workflowName: "build-and-deploy" }), [])).toBeUndefined();
    });

    test("SafeLink accepts only the runsnext scheme", () => {
        expect(SafeLink.buildID("runsnext://build?id=abc-123")).toBe("abc-123");
        expect(SafeLink.buildID("buildnotifier://build?id=abc-123")).toBeUndefined();
        expect(SafeLink.build("abc-123").startsWith("runsnext:")).toBe(true);
    });

    test("workspace presentation honors sort order and the reorder helpers", () => {
        const projects: ProjectSummary[] = [
            { id: "p-alpha", connectionId: "c1", provider: "circleci", name: "alpha", repository: "https://github.com/org/alpha", isWatched: true, sortOrder: 2 },
            { id: "p-beta", connectionId: "c1", provider: "circleci", name: "beta", repository: "https://github.com/org/beta", isWatched: true, sortOrder: 0 },
            { id: "p-beta-v", connectionId: "c2", provider: "vercel", name: "beta-web", repository: "https://github.com/org/beta", isWatched: true, sortOrder: 1 },
            { id: "p-gamma", connectionId: "c1", provider: "circleci", name: "gamma", repository: "https://github.com/org/gamma", isWatched: true },
        ];
        const presentation = WorkspacePresentation.build({ projects, builds: [], productionBranches: ProductionBranches.defaults });
        expect(presentation.repoCards.map((c) => c.title)).toEqual(["beta", "alpha", "gamma"]);

        const movedTop = WorkspacePresentation.movingCardToTop(presentation.repoCards[2]!.id, presentation.repoCards);
        expect(movedTop.map((c) => c.title)).toEqual(["gamma", "beta", "alpha"]);

        const movedUp = WorkspacePresentation.movingCardBy(movedTop[2]!.id, -1, movedTop);
        expect(movedUp.map((c) => c.title)).toEqual(["gamma", "alpha", "beta"]);

        const ids = WorkspacePresentation.reorderedProjectIDs(movedUp);
        expect(ids).toEqual(["p-gamma", "p-alpha", "p-beta", "p-beta-v"]);

        const applied = WorkspacePresentation.applyingOrder(ids, projects);
        const rebuilt = WorkspacePresentation.build({ projects: applied, builds: [], productionBranches: ProductionBranches.defaults });
        expect(rebuilt.repoCards.map((c) => c.title)).toEqual(["gamma", "alpha", "beta"]);
    });
});
