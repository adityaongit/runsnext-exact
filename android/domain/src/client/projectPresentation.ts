// ProjectPresentation.swift: one card per watched project, and the status filter both apps use.
import { BuildStatus } from "../core/buildStatus.ts";
import { BuildSummary, Provider, type ProjectSummary } from "./api.ts";
import { by, groupBy, localizedCaseInsensitiveCompare, localizedCaseInsensitiveContains, trimWhitespacesAndNewlines } from "../text.ts";

/** Swift's cases; `BuildFilter.title` gives the raw values ("All", "Running", "Failed", "Approvals"). */
export type BuildFilter = "all" | "running" | "failed" | "approval";

export const BuildFilter = {
    allCases: ["all", "running", "failed", "approval"] as readonly BuildFilter[],
    title: (f: BuildFilter) => ({ all: "All", running: "Running", failed: "Failed", approval: "Approvals" })[f],
    includes(f: BuildFilter, build: BuildSummary): boolean {
        const status = BuildSummary.normalizedStatus(build);
        switch (f) {
            case "all": return true;
            case "running": return BuildStatus.isRunning(status);
            case "failed": return BuildStatus.isFailure(status);
            case "approval": return BuildStatus.isPending(status);
        }
    },
};

export interface ProjectBranchModel {
    /** Also the id. */
    name: string;
    latestBuild: BuildSummary;
    lastRunAt: Date;
}

export interface ProjectCardModel {
    /** "provider:projectId". */
    id: string;
    project: ProjectSummary;
    builds: BuildSummary[];
    branches: ProjectBranchModel[];
    aggregateStatus: BuildStatus;
}

const runTime = (b: BuildSummary) => (b.startedAt ?? b.updatedAt).getTime();
const latestFirst = by<BuildSummary>((l, r) => (runTime(l) === runTime(r) ? l.id < r.id : runTime(l) > runTime(r)));
const attentionPriority = (b: BuildSummary) => {
    const status = BuildSummary.normalizedStatus(b);
    return BuildStatus.isPending(status) ? 0 : BuildStatus.isRunning(status) ? 1 : 2;
};

const matchesProject = (card: ProjectCardModel, search: string): boolean => {
    const query = trimWhitespacesAndNewlines(search);
    return query === "" || [card.project.name, card.project.repository ?? "", Provider.title(card.project.provider)]
        .some((field) => localizedCaseInsensitiveContains(field, query));
};

export const ProjectCardModel = {
    make(project: ProjectSummary, builds: readonly BuildSummary[]): ProjectCardModel {
        const own = builds.filter((b) => b.projectId === project.id && b.provider === project.provider).sort(latestFirst);
        const branches = [...groupBy(own, (b) => b.branch)]
            .map(([name, group]): ProjectBranchModel => {
                const latestBuild = group[0] as BuildSummary;
                return { name, latestBuild, lastRunAt: latestBuild.startedAt ?? latestBuild.updatedAt };
            })
            .sort(by((l, r) => {
                const lp = attentionPriority(l.latestBuild);
                const rp = attentionPriority(r.latestBuild);
                if (lp !== rp) return lp < rp;
                if (l.lastRunAt.getTime() !== r.lastRunAt.getTime()) return l.lastRunAt.getTime() > r.lastRunAt.getTime();
                return l.name < r.name;
            }));
        return {
            id: `${project.provider}:${project.id}`,
            project,
            builds: own,
            branches,
            aggregateStatus: BuildStatus.aggregate(branches.map((b) => BuildSummary.normalizedStatus(b.latestBuild))),
        };
    },

    visibleBranches: (card: ProjectCardModel, search = "", filter: BuildFilter = "all") =>
        ProjectCardModel.matchingBranches(card, search, filter).slice(0, 3),

    matches(card: ProjectCardModel, search: string, filter: BuildFilter = "all"): boolean {
        if (card.branches.length === 0) return filter === "all" && matchesProject(card, search);
        return ProjectCardModel.matchingBranches(card, search, filter).length > 0;
    },

    matchingBranches(card: ProjectCardModel, search: string, filter: BuildFilter): ProjectBranchModel[] {
        const query = trimWhitespacesAndNewlines(search);
        const projectMatches = matchesProject(card, query);
        return card.branches.filter((b) => BuildFilter.includes(filter, b.latestBuild) && (projectMatches || localizedCaseInsensitiveContains(b.name, query)));
    },

    watchedProjects(projects: readonly ProjectSummary[], builds: readonly BuildSummary[]): ProjectCardModel[] {
        const byProject = groupBy(builds, (b) => b.projectId);
        return projects
            .filter((p) => p.isWatched)
            .map((p) => ProjectCardModel.make(p, byProject.get(p.id) ?? []))
            .sort(by((l, r) => {
                const lo = l.project.sortOrder;
                const ro = r.project.sortOrder;
                if (lo !== undefined && ro !== undefined && lo !== ro) return lo < ro;
                if (lo !== undefined && ro === undefined) return true;
                if (lo === undefined && ro !== undefined) return false;
                const comparison = localizedCaseInsensitiveCompare(l.project.name, r.project.name);
                return comparison === 0 ? l.id < r.id : comparison < 0;
            }));
    },

    /** Approvals first, then failures; newest update first. */
    attentionRuns(cards: readonly ProjectCardModel[]): BuildSummary[] {
        const isPending = (b: BuildSummary) => BuildStatus.isPending(BuildSummary.normalizedStatus(b));
        return cards
            .flatMap((card) => card.branches.map((b) => b.latestBuild))
            .filter((b) => isPending(b) || BuildStatus.isFailure(BuildSummary.normalizedStatus(b)))
            .sort(by((l, r) => {
                if (isPending(l) !== isPending(r)) return isPending(l);
                return l.updatedAt.getTime() === r.updatedAt.getTime() ? l.id < r.id : l.updatedAt.getTime() > r.updatedAt.getTime();
            }));
    },
};
