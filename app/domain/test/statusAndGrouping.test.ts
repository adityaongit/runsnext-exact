// Packages/RunsnextCore/Tests/RunsnextCoreTests/StatusAndGroupingTests.swift
import { describe, expect, test } from "bun:test";
import {
    Build,
    BuildStatus,
    DeployEnvironment,
    ProductionBranchMatcher,
    RepositoryGrouper,
    VercelDeploymentStatus,
    WatchedProject,
    WatchedVercelProject,
    WorkflowJob,
    decodeBuild,
    decodeVercelDeployment,
    decodeWorkflowJob,
} from "../src/index.ts";

const makeBuild = (branch: string, number = 1, start = "2026-10-16T10:00:00Z") =>
    decodeBuild({
        build_num: number, branch, username: "Acme", reponame: "API",
        start_time: start, stop_time: start, status: "success",
        workflows: { workflow_id: `workflow-${number}` },
    });

const makeDeployment = (id: string, branch: string, createdAt = 1_792_145_000_000, target = "preview") =>
    decodeVercelDeployment({ uid: id, name: "web", createdAt, readyState: "READY", target, meta: { githubCommitRef: branch } });

describe("StatusAndGroupingTests", () => {
    test("terminal outcome wins over stale running status", () => {
        expect(BuildStatus.of("running", "success", "finished")).toBe("success");
        expect(BuildStatus.of("success", "cancelled", "finished")).toBe("canceled");
        expect(BuildStatus.of("running", null, "CANCELLED")).toBe("canceled");
        expect(BuildStatus.isFailure(BuildStatus.from("infrastructure_fail"))).toBe(true);
        expect(BuildStatus.isPending(BuildStatus.from("on_hold"))).toBe(true);
        expect(BuildStatus.isTerminal(BuildStatus.from("on_hold"))).toBe(false);
        expect(BuildStatus.from("future_provider_state")).toBe("unknown");
    });

    test("Vercel statuses accept provider casing", () => {
        expect(VercelDeploymentStatus.isSuccess(VercelDeploymentStatus.from("ready"))).toBe(true);
        expect(VercelDeploymentStatus.isFailure(VercelDeploymentStatus.from("ERROR"))).toBe(true);
        expect(VercelDeploymentStatus.isRunning(VercelDeploymentStatus.from("initializing"))).toBe(true);
        expect(VercelDeploymentStatus.isRunning(VercelDeploymentStatus.from("CANCELED"))).toBe(false);
        expect(VercelDeploymentStatus.from(null)).toBe("unknown");
    });

    test("approval waits for upstream jobs", () => {
        const blocked = decodeWorkflowJob(JSON.parse(`{"id":"hold","name":"Deploy","status":"blocked","type":"approval"}`));
        const held = decodeWorkflowJob(JSON.parse(`{"id":"hold","name":"Deploy","status":"on_hold","type":"approval"}`));
        expect(WorkflowJob.isPendingApproval(blocked)).toBe(false);
        expect(WorkflowJob.canStillRequireApproval(blocked)).toBe(true);
        expect(WorkflowJob.isPendingApproval(held)).toBe(true);
    });

    // Swift also round-trips the build through JSONEncoder; the port has no provider-format encoder.
    test("raw provider fixture keeps identity", () => {
        const build = makeBuild("main", 7);
        expect(Build.id(build)).toBe("Acme/API/7");
        expect(Build.buildStatus(build)).toBe("success");
        expect(build.workflows?.workflowId).toBe("workflow-7");
    });

    test("same repository merges across providers and preserves branch union", () => {
        const circle = WatchedProject.make({ id: "gh/Acme/API", vcsType: "gh", orgName: "Acme", repoName: "API" });
        const vercel = WatchedVercelProject.make({ id: "web", projectName: "web", repoSlug: "acme/api" });
        const cards = RepositoryGrouper.cards({
            watchedProjects: [circle],
            watchedVercelProjects: [vercel],
            buildsByProject: { [WatchedProject.slug(circle)]: [makeBuild("main")] },
            deploymentsByProject: { [vercel.id]: [makeDeployment("preview", "feature/ui")] },
        });
        expect(cards.length).toBe(1);
        expect(cards[0]?.title).toBe("API");
        expect(new Set(cards[0]?.branches.map((b) => b.branch))).toEqual(new Set(["main", "feature/ui"]));
        expect(cards[0]?.vercel.map((p) => p.id)).toEqual(["web"]);
        expect(cards[0]?.branches.find((b) => b.branch === "feature/ui")?.build).toBeUndefined();
    });

    test("Vercel projects share a card without CircleCI and keep the newest per target", () => {
        const web = WatchedVercelProject.make({ id: "web", projectName: "web", repoSlug: "acme/site" });
        const docs = WatchedVercelProject.make({ id: "docs", projectName: "docs", repoSlug: "ACME/SITE" });
        const cards = RepositoryGrouper.cards({
            watchedProjects: [], watchedVercelProjects: [web, docs], buildsByProject: {},
            deploymentsByProject: {
                web: [makeDeployment("old", "main", 1000), makeDeployment("new", "main", 3000), makeDeployment("prod", "main", 2000, "production")],
                docs: [makeDeployment("docs-new", "main")],
            },
        });
        expect(cards.length).toBe(1);
        expect(cards[0]?.branches[0]?.deployments.map((d) => d.deployment.uid)).toEqual(["prod", "new", "docs-new"]);
    });

    test("production branch remains visible beyond the recency limit", () => {
        const project = WatchedVercelProject.make({ id: "web", projectName: "web" });
        const cards = RepositoryGrouper.cards({
            watchedProjects: [], watchedVercelProjects: [project], buildsByProject: {},
            deploymentsByProject: { web: [
                makeDeployment("prod", "main", 1000, "production"),
                makeDeployment("new", "feature/one", 3000),
                makeDeployment("newer", "feature/two", 4000),
            ] },
            maxBranchesPerProject: 1,
        });
        expect(cards[0]?.branches.map((b) => b.branch)).toEqual(["feature/two", "main"]);
    });

    test("current deployment branch remains visible", () => {
        const circle = WatchedProject.make({ id: "gh/Acme/API", vcsType: "gh", orgName: "Acme", repoName: "API" });
        const cards = RepositoryGrouper.cards({
            watchedProjects: [circle], watchedVercelProjects: [],
            buildsByProject: { [WatchedProject.slug(circle)]: [
                makeBuild("deployed", 1, "2026-10-15T10:00:00Z"),
                makeBuild("latest", 2, "2026-10-16T10:00:00Z"),
            ] },
            deploymentsByProject: {},
            deployedBranchBySlugByEnv: { sigma: { [WatchedProject.slug(circle)]: "deployed" } },
            maxBranchesPerProject: 1,
        });
        expect(cards[0]?.branches.map((b) => b.branch)).toEqual(["latest", "deployed"]);
    });

    test("empty projects do not create empty cards", () => {
        const cards = RepositoryGrouper.cards({
            watchedProjects: [],
            watchedVercelProjects: [WatchedVercelProject.make({ id: "web", projectName: "web" })],
            buildsByProject: {}, deploymentsByProject: {},
        });
        expect(cards).toEqual([]);
    });

    test("production matcher retains wildcard behavior", () => {
        expect(ProductionBranchMatcher.isProduction(" RELEASE/v3 ", ["release/*"])).toBe(true);
        expect(ProductionBranchMatcher.isProduction("feature/release", ["release/*"])).toBe(false);
        expect(ProductionBranchMatcher.isProduction(null, ["*"])).toBe(false);
    });

    test("build-and-deploy follows the production patterns it is given", () => {
        const deploy = (branch: string, workflow = "build-and-deploy") => decodeBuild({
            build_num: 1, branch, username: "Acme", reponame: "API", status: "success",
            workflows: { workflow_id: "workflow-1", workflow_name: workflow },
        });
        expect(DeployEnvironment.target(deploy("main"), ["main", "master"])).toBeUndefined();
        expect(DeployEnvironment.target(deploy("main"), ["trunk", "release/*"])).toBe("devnet");
        expect(DeployEnvironment.target(deploy("Release/2.4"), ["trunk", "release/*"])).toBeUndefined();
        expect(DeployEnvironment.target(deploy("release/2.4", "sigma-manual-deploy"), ["release/*"])).toBe("sigma");
    });
});
