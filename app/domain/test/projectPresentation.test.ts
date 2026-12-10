// ios/RunsnextTests/ClientTests.swift (ProjectPresentationTests)
import { describe, expect, test } from "bun:test";
import { ProjectCardModel, type BuildStatus, type BuildSummary, type ProjectSummary, type Provider } from "../src/index.ts";
import { at } from "./support.ts";

const project = (p: { id?: string; provider?: Provider; name?: string; watched?: boolean } = {}): ProjectSummary => ({
    id: p.id ?? "project-1", connectionId: "connection-1", provider: p.provider ?? "circleci", name: p.name ?? "API",
    repository: "fntune/api", isWatched: p.watched ?? true,
});

const build = (id: string, b: { projectId?: string; provider?: Provider; branch?: string; status?: string; started?: number | null; updated?: number } = {}): BuildSummary => ({
    id, projectId: b.projectId ?? "project-1", provider: b.provider ?? "circleci", projectName: "API", branch: b.branch ?? "main",
    status: b.status ?? "success", startedAt: b.started === null ? undefined : at(b.started ?? 100), updatedAt: at(b.updated ?? 200),
});

describe("ProjectPresentationTests", () => {
    test("latest run uses start time instead of an older run's recent status update", () => {
        const model = ProjectCardModel.make(project(), [
            build("older-running", { status: "running", started: 100, updated: 500 }),
            build("latest-success", { started: 200, updated: 210 }),
        ]);
        expect(model.branches.length).toBe(1);
        expect(model.branches[0]?.latestBuild.id).toBe("latest-success");
        expect(model.builds.map((b) => b.id)).toEqual(["latest-success", "older-running"]);
        expect(model.aggregateStatus).toBe("success");
    });

    test("missing start uses update time and equal timestamps have a stable order", () => {
        const builds = [build("z", { started: 100 }), build("b", { started: null, updated: 200 }), build("a", { started: 200 })];
        const first = ProjectCardModel.make(project(), builds);
        const reversed = ProjectCardModel.make(project(), [...builds].reverse());
        expect(first.builds.map((b) => b.id)).toEqual(["a", "b", "z"]);
        expect(first.branches[0]?.latestBuild.id).toBe(reversed.branches[0]!.latestBuild.id);
    });

    test("project and provider identity both scope branches", () => {
        const builds = [build("matching"), build("other-project", { projectId: "project-2", branch: "develop" }),
            build("other-provider", { provider: "vercel", branch: "preview" })];
        const circle = ProjectCardModel.make(project(), builds);
        const vercel = ProjectCardModel.make(project({ provider: "vercel" }), builds);
        expect(circle.builds.map((b) => b.id)).toEqual(["matching"]);
        expect(vercel.builds.map((b) => b.id)).toEqual(["other-provider"]);
        expect(circle.id).not.toBe(vercel.id);
    });

    test("visible branches prioritize approvals, then active, then recent runs", () => {
        const model = ProjectCardModel.make(project(), [
            build("recent", { branch: "main", started: 500 }),
            build("failed", { branch: "fix", status: "failed", started: 400 }),
            build("running", { branch: "develop", status: "running", started: 300 }),
            build("queued", { branch: "release", status: "queued", started: 200 }),
            build("approval", { branch: "production", status: "approval", started: 100 }),
        ]);
        expect(model.branches.map((b) => b.name)).toEqual(["production", "develop", "release", "main", "fix"]);
        expect(ProjectCardModel.visibleBranches(model).map((b) => b.name)).toEqual(["production", "develop", "release"]);
        expect(model.aggregateStatus).toBe("on_hold");
    });

    test("aggregate status uses attention precedence across latest branch runs", () => {
        const candidates = [build("success", { branch: "main" }), build("failed", { branch: "fix", status: "infrastructure_fail" }),
            build("active", { branch: "develop", status: "queued" }), build("approval", { branch: "release", status: "approval" })];
        const expected: BuildStatus[] = ["success", "failed", "running", "on_hold"];
        for (let count = 1; count <= candidates.length; count++) {
            expect(ProjectCardModel.make(project(), candidates.slice(0, count)).aggregateStatus).toBe(expected[count - 1]!);
        }
    });

    test("workspace attention shows approvals before unresolved failures", () => {
        const cards = ProjectCardModel.watchedProjects([project(), project({ id: "unwatched", watched: false })], [
            build("old-failure", { status: "failed", started: 100, updated: 700 }),
            build("recovered", { started: 200 }),
            build("old-approval", { branch: "release", status: "approval", updated: 300 }),
            build("current-failure", { branch: "develop", status: "failed", updated: 500 }),
            build("queued", { branch: "preview", status: "queued", updated: 800 }),
            build("other-project", { projectId: "unwatched", status: "approval", updated: 900 }),
        ]);
        expect(ProjectCardModel.attentionRuns(cards).map((b) => b.id)).toEqual(["old-approval", "current-failure"]);
    });

    test("watched projects retain empty projects and exclude unwatched projects", () => {
        const projects = [project({ name: "Zulu" }), project({ id: "empty", name: "Alpha" }), project({ id: "hidden", name: "Hidden", watched: false })];
        const models = ProjectCardModel.watchedProjects(projects, [build("run")]);
        expect(models.map((m) => m.project.name)).toEqual(["Alpha", "Zulu"]);
        expect(models[0]?.branches).toEqual([]);
        expect(ProjectCardModel.visibleBranches(models[0]!)).toEqual([]);
        expect(models[0]?.aggregateStatus).toBe("unknown");
    });

    test("canceled latest runs keep their known aggregate status", () => {
        const model = ProjectCardModel.make(project(), [build("canceled-main", { branch: "main", status: "canceled" }),
            build("canceled-develop", { branch: "develop", status: "canceled" })]);
        expect(model.aggregateStatus).toBe("canceled");
    });

    test("search finds project, repository, provider and branches, including beyond the first three", () => {
        const model = ProjectCardModel.make(project(), [
            build("a", { branch: "main", started: 400 }), build("b", { branch: "develop", started: 300 }),
            build("c", { branch: "staging", started: 200 }), build("d", { branch: "feature/checkout", started: 100 }),
        ]);
        for (const query of ["api", "FNTUNE", "CircleCI", "CHECKOUT", "  develop\n", " \n"]) {
            expect(ProjectCardModel.matches(model, query)).toBe(true);
        }
        expect(ProjectCardModel.matches(model, "missing-project")).toBe(false);
        expect(ProjectCardModel.visibleBranches(model, "CHECKOUT").map((b) => b.name)).toEqual(["feature/checkout"]);
        expect(ProjectCardModel.visibleBranches(model, "api").length).toBe(3);
    });

    test("branch search and status filter must match the same latest run", () => {
        const model = ProjectCardModel.make(project(), [build("active", { branch: "develop", status: "running" }),
            build("finished", { branch: "main", status: "success" })]);
        expect(ProjectCardModel.matches(model, "develop", "running")).toBe(true);
        expect(ProjectCardModel.matches(model, "main", "running")).toBe(false);
        expect(ProjectCardModel.visibleBranches(model, "api", "running").map((b) => b.name)).toEqual(["develop"]);
        expect(ProjectCardModel.visibleBranches(model, "missing", "all")).toEqual([]);
    });
});
