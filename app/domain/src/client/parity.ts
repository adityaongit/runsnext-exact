// ParityPresentation.swift: the merged repository cards, deploy badges and deploy holds both apps show.
// The view models are plain objects with their computed values filled in, ready for the UI.
import { BuildStatus } from "../core/buildStatus.ts";
import { DeployEnvironment } from "../core/deployEnvironment.ts";
import { BuildSummary, Provider, type ProjectSummary } from "./api.ts";
import { BuildFilter } from "./projectPresentation.ts";
import { by, groupBy, localizedCaseInsensitiveCompare, localizedCaseInsensitiveContains, trimWhitespacesAndNewlines } from "../text.ts";

export interface DeployBadgeModel {
    /** Also the id. */
    environment: DeployEnvironment;
    isDeploying: boolean;
}

export interface DeployHoldModel {
    /** `build.id` is the id. */
    build: BuildSummary;
    environment: DeployEnvironment;
    isSuperseded: boolean;
}

/** One branch of a repository card. */
export interface MergedBranchRow {
    /** Also the id. */
    branch: string;
    circleCIBuild?: BuildSummary;
    vercelDeployments: BuildSummary[];
    deployBadges: DeployBadgeModel[];
    isAutoApproveArmed: boolean;
    // Computed:
    primaryBuild?: BuildSummary;
    allBuilds: BuildSummary[];
    lastRunAt: Date;
    pullRequestNumber?: number;
    pullRequestTitle?: string;
    pullRequestURL?: string;
    commitSubject?: string;
    author?: string;
    previewURL?: string;
    aggregateStatus: BuildStatus;
}

export interface MergedRepoCardModel {
    id: string;
    title: string;
    repository?: string;
    circleCIProject?: ProjectSummary;
    vercelProjects: ProjectSummary[];
    builds: BuildSummary[];
    branches: MergedBranchRow[];
    // Computed:
    projects: ProjectSummary[];
    primaryProject: ProjectSummary;
    sortOrder?: number;
    providersLabel: string;
    aggregateStatus: BuildStatus;
}

export interface WorkspacePresentation {
    repoCards: MergedRepoCardModel[];
    deployHolds: DeployHoldModel[];
    attentionRuns: BuildSummary[];
    recentRuns: BuildSummary[];
    // Computed:
    hasPendingApproval: boolean;
    hasActiveBuilds: boolean;
}

/** Swift's `Date.distantPast` (year 1 in Foundation's Julian-before-1582 calendar), for a row with no runs. */
export const DISTANT_PAST = new Date(-62135769600000);

const firstDefined = <T, U>(items: readonly T[], read: (item: T) => U | undefined): U | undefined => {
    for (const item of items) {
        const value = read(item);
        if (value !== undefined) return value;
    }
    return undefined;
};

const runTime = (b: BuildSummary) => (b.startedAt ?? b.updatedAt).getTime();
const latestFirst = by<BuildSummary>((l, r) => (runTime(l) === runTime(r) ? l.id < r.id : runTime(l) > runTime(r)));
const attentionPriority = (status: BuildStatus) => (BuildStatus.isPending(status) ? 0 : BuildStatus.isRunning(status) ? 1 : 2);

export const MergedBranchRow = {
    make(row: {
        branch: string;
        circleCIBuild?: BuildSummary;
        vercelDeployments: BuildSummary[];
        deployBadges: DeployBadgeModel[];
        isAutoApproveArmed: boolean;
    }): MergedBranchRow {
        const circle = row.circleCIBuild;
        const vercel = row.vercelDeployments;
        const allBuilds = (circle ? [circle] : []).concat(vercel);
        const lastRunAt = allBuilds.length === 0 ? DISTANT_PAST : new Date(Math.max(...allBuilds.map(runTime)));
        const pullRequestTitle = circle?.pullRequestTitle ?? firstDefined(vercel, (b) => b.pullRequestTitle);
        const author = circle?.author ?? firstDefined(vercel, (b) => b.author);
        return {
            ...row,
            primaryBuild: circle ?? vercel[0],
            allBuilds,
            lastRunAt,
            pullRequestNumber: circle?.pullRequestNumber ?? firstDefined(vercel, (b) => b.pullRequestNumber),
            pullRequestTitle,
            pullRequestURL: (circle && BuildSummary.safePullRequestURL(circle)) ?? firstDefined(vercel, BuildSummary.safePullRequestURL),
            commitSubject: pullRequestTitle ?? circle?.commitMessage ?? firstDefined(vercel, (b) => b.commitMessage),
            author,
            previewURL: firstDefined(vercel, BuildSummary.safePreviewURL),
            aggregateStatus: BuildStatus.aggregate(allBuilds.map(BuildSummary.normalizedStatus)),
        };
    },

    /** The author, unless it is one of the viewer's own logins. */
    authorExcluding: (row: MergedBranchRow, logins: ReadonlySet<string>): string | undefined =>
        row.author === undefined || logins.has(row.author.toLowerCase()) ? undefined : row.author,
};

const matchesRepo = (card: MergedRepoCardModel, search: string): boolean => {
    const query = trimWhitespacesAndNewlines(search);
    if (query === "") return true;
    return [card.title, card.repository ?? "", card.providersLabel, ...card.projects.map((p) => p.name)]
        .some((field) => localizedCaseInsensitiveContains(field, query));
};

export const MergedRepoCardModel = {
    make(card: {
        id: string;
        title: string;
        repository?: string;
        circleCIProject?: ProjectSummary;
        vercelProjects: ProjectSummary[];
        builds: BuildSummary[];
        branches: MergedBranchRow[];
    }): MergedRepoCardModel {
        const projects = (card.circleCIProject ? [card.circleCIProject] : []).concat(card.vercelProjects);
        const orders = projects.map((p) => p.sortOrder).filter((o): o is number => o !== undefined);
        const names: string[] = [];
        if (card.circleCIProject) names.push(Provider.title("circleci"));
        if (card.vercelProjects.length > 0) names.push(Provider.title("vercel"));
        return {
            ...card,
            projects,
            primaryProject: (card.circleCIProject ?? card.vercelProjects[0]) as ProjectSummary,
            sortOrder: orders.length === 0 ? undefined : Math.min(...orders),
            providersLabel: names.join(" + "),
            aggregateStatus: BuildStatus.aggregate(card.branches.map((row) => row.aggregateStatus)),
        };
    },

    matches(card: MergedRepoCardModel, search: string, filter: BuildFilter = "all"): boolean {
        if (card.branches.length === 0) return filter === "all" && matchesRepo(card, search);
        return MergedRepoCardModel.matchingBranches(card, search, filter).length > 0;
    },

    matchingBranches(card: MergedRepoCardModel, search: string, filter: BuildFilter = "all"): MergedBranchRow[] {
        const query = trimWhitespacesAndNewlines(search);
        const repoMatches = matchesRepo(card, query);
        return card.branches.filter((row) => {
            if (!(filter === "all" || row.allBuilds.some((b) => BuildFilter.includes(filter, b)))) return false;
            if (repoMatches) return true;
            return localizedCaseInsensitiveContains(row.branch, query)
                || (row.commitSubject !== undefined && localizedCaseInsensitiveContains(row.commitSubject, query))
                || (row.author !== undefined && localizedCaseInsensitiveContains(row.author, query));
        });
    },
};

/** Manual order first (lower first), then title in collation order, then id. */
const cardOrder = by<{ sortOrder?: number; title: string; id: string }>((l, r) => {
    if (l.sortOrder !== undefined && r.sortOrder !== undefined && l.sortOrder !== r.sortOrder) return l.sortOrder < r.sortOrder;
    if (l.sortOrder !== undefined && r.sortOrder === undefined) return true;
    if (l.sortOrder === undefined && r.sortOrder !== undefined) return false;
    const comparison = localizedCaseInsensitiveCompare(l.title, r.title);
    return comparison === 0 ? l.id < r.id : comparison < 0;
});

function deduplicateVercel(deployments: BuildSummary[]): BuildSummary[] {
    const seen = new Set<string>();
    return [...deployments].sort(latestFirst).filter((d) => {
        const key = `${d.projectId}#${d.environment ?? "preview"}`;
        if (seen.has(key)) return false;
        seen.add(key);
        return true;
    });
}

/** The newest hold per (project, branch, environment), newest first. */
function deduplicateDeployHolds(holds: DeployHoldModel[]): DeployHoldModel[] {
    const newestByKey = new Map<string, DeployHoldModel>();
    for (const hold of holds) {
        const key = `${hold.build.projectId}#${hold.build.branch}#${hold.environment}`;
        const existing = newestByKey.get(key);
        if (existing) {
            const lhs = runTime(hold.build);
            const rhs = runTime(existing.build);
            if (lhs > rhs || (lhs === rhs && hold.build.id > existing.build.id)) newestByKey.set(key, hold);
        } else {
            newestByKey.set(key, hold);
        }
    }
    return [...newestByKey.values()].sort(by((l, r) => latestFirst(l.build, r.build) < 0));
}

export const WorkspacePresentation = {
    empty: { repoCards: [], deployHolds: [], attentionRuns: [], recentRuns: [], hasPendingApproval: false, hasActiveBuilds: false } as WorkspacePresentation,

    build(input: {
        projects: readonly ProjectSummary[];
        builds: readonly BuildSummary[];
        armedBuildIDs?: ReadonlySet<string>;
        productionBranches: readonly string[];
    }): WorkspacePresentation {
        const { productionBranches } = input;
        const armedBuildIDs = input.armedBuildIDs ?? new Set<string>();
        const buildsByProject = groupBy(input.builds, (b) => b.projectId);

        const groups = groupBy(input.projects.filter((p) => p.isWatched), (p) => WorkspacePresentation.normalizedRepoKey(p.repository) ?? `project:${p.id}`);

        const cards: MergedRepoCardModel[] = [];
        const rawHolds: DeployHoldModel[] = [];
        const latestBranchBuilds: BuildSummary[] = [];

        for (const [key, members] of groups) {
            const circleProjects = members.filter((p) => p.provider === "circleci");
            const vercelProjects = members.filter((p) => p.provider === "vercel");
            // Several CircleCI projects on one repository (separate connections) stay separate cards;
            // otherwise CircleCI and Vercel merge into one card.
            const clusters = circleProjects.length > 1
                ? circleProjects.map((circle, index) => ({ id: `${key}:${circle.id}`, circle, vercel: index === 0 ? vercelProjects : [] }))
                : [{ id: key, circle: circleProjects[0], vercel: vercelProjects }];

            for (const cluster of clusters) {
                const clusterProjects = (cluster.circle ? [cluster.circle] : []).concat(cluster.vercel);
                const clusterBuilds = clusterProjects
                    .flatMap((project) => (buildsByProject.get(project.id) ?? []).filter((b) => b.provider === project.provider))
                    .sort(latestFirst);
                const circleBuilds = clusterBuilds.filter((b) => b.provider === "circleci");
                const vercelBuilds = clusterBuilds.filter((b) => b.provider === "vercel");

                // The branch deploying to, or else live on, each environment.
                const badgesByBranch = new Map<string, DeployBadgeModel[]>();
                for (const environment of DeployEnvironment.allCases) {
                    const envBuilds = circleBuilds.filter((b) => BuildSummary.deployEnvironment(b, productionBranches) === environment);
                    const active = envBuilds.find((b) => BuildStatus.isRunning(BuildSummary.normalizedStatus(b)));
                    const live = active ? undefined : envBuilds.find((b) => BuildStatus.isSuccess(BuildSummary.normalizedStatus(b)));
                    const badgeBuild = active ?? live;
                    if (badgeBuild) {
                        badgesByBranch.set(badgeBuild.branch, [...(badgesByBranch.get(badgeBuild.branch) ?? []), { environment, isDeploying: active !== undefined }]);
                    }
                }

                // Quiet deploy holds, and whether a newer build exists on the same branch.
                const latestCircleByBranch = new Map([...groupBy(circleBuilds, (b) => b.branch)].map(([branch, builds]) => [branch, builds[0] as BuildSummary]));
                for (const build of circleBuilds) {
                    if (!BuildSummary.isDeployHold(build, productionBranches)) continue;
                    const environment = BuildSummary.deployEnvironment(build, productionBranches);
                    if (environment === undefined) continue;
                    const newest = latestCircleByBranch.get(build.branch);
                    const isSuperseded = newest !== undefined && newest.id !== build.id && runTime(newest) > runTime(build);
                    rawHolds.push({ build, environment, isSuperseded });
                }

                // Branches across both CircleCI and Vercel.
                const vercelByBranch = groupBy(vercelBuilds, (b) => b.branch);
                const branchNames = new Set([...circleBuilds, ...vercelBuilds].map((b) => b.branch));
                const rows = [...branchNames].map((branch) => {
                    const circleBuild = latestCircleByBranch.get(branch);
                    return MergedBranchRow.make({
                        branch,
                        circleCIBuild: circleBuild,
                        // The newest Vercel deployment per (project, environment) on this branch.
                        vercelDeployments: deduplicateVercel(vercelByBranch.get(branch) ?? []),
                        deployBadges: badgesByBranch.get(branch) ?? [],
                        isAutoApproveArmed: circleBuild ? armedBuildIDs.has(circleBuild.id) || circleBuild.autoApproveArmed === true : false,
                    });
                }).sort(by((l, r) => {
                    const lp = attentionPriority(l.aggregateStatus);
                    const rp = attentionPriority(r.aggregateStatus);
                    if (lp !== rp) return lp < rp;
                    if (l.lastRunAt.getTime() !== r.lastRunAt.getTime()) return l.lastRunAt.getTime() > r.lastRunAt.getTime();
                    return l.branch < r.branch;
                }));

                for (const row of rows) latestBranchBuilds.push(...row.allBuilds);

                cards.push(MergedRepoCardModel.make({
                    id: cluster.id,
                    title: cluster.circle?.name ?? cluster.vercel[0]?.name ?? "",
                    repository: cluster.circle?.repository ?? cluster.vercel[0]?.repository,
                    circleCIProject: cluster.circle,
                    vercelProjects: cluster.vercel,
                    builds: clusterBuilds,
                    branches: rows,
                }));
            }
        }

        cards.sort(cardOrder);

        const deployHolds = deduplicateDeployHolds(rawHolds);
        const holdIDs = new Set(deployHolds.map((hold) => hold.build.id));
        const isPending = (b: BuildSummary) => BuildStatus.isPending(BuildSummary.normalizedStatus(b));

        const attentionRuns = latestBranchBuilds
            .filter((b) => !holdIDs.has(b.id) && (isPending(b) || BuildStatus.isFailure(BuildSummary.normalizedStatus(b))))
            .sort(by((l, r) => {
                if (isPending(l) !== isPending(r)) return isPending(l);
                return l.updatedAt.getTime() === r.updatedAt.getTime() ? l.id < r.id : l.updatedAt.getTime() > r.updatedAt.getTime();
            }));

        const attentionIDs = new Set([...attentionRuns.map((b) => b.id), ...holdIDs]);
        const recentRuns = latestBranchBuilds
            .filter((b) => !attentionIDs.has(b.id))
            .sort(by((l, r) => (l.updatedAt.getTime() === r.updatedAt.getTime() ? l.id < r.id : l.updatedAt.getTime() > r.updatedAt.getTime())));

        return {
            repoCards: cards,
            deployHolds,
            attentionRuns,
            recentRuns,
            hasPendingApproval: attentionRuns.some(isPending),
            hasActiveBuilds: cards.some((card) => card.branches.some((row) => row.allBuilds.some((b) => BuildStatus.isRunning(BuildSummary.normalizedStatus(b))))),
        };
    },

    reorderedProjectIDs: (cards: readonly MergedRepoCardModel[]): string[] => cards.flatMap((card) => card.projects.map((p) => p.id)),

    /** Each listed project's `sortOrder` becomes its index in `projectIDs`. */
    applyingOrder(projectIDs: readonly string[], projects: readonly ProjectSummary[]): ProjectSummary[] {
        const rank = new Map(projectIDs.map((id, index) => [id, index] as const));
        return projects.map((project) => (rank.has(project.id) ? { ...project, sortOrder: rank.get(project.id) } : project));
    },

    /** Swift's `movingCard(_:to:in:)`. */
    movingCardTo(cardID: string, destinationID: string, cards: readonly MergedRepoCardModel[]): MergedRepoCardModel[] {
        const from = cards.findIndex((card) => card.id === cardID);
        const to = cards.findIndex((card) => card.id === destinationID);
        if (cardID === destinationID || from < 0 || to < 0) return [...cards];
        return move(cards, from, to);
    },

    /** Swift's `movingCard(_:by:in:)`. */
    movingCardBy(cardID: string, offset: number, cards: readonly MergedRepoCardModel[]): MergedRepoCardModel[] {
        const from = cards.findIndex((card) => card.id === cardID);
        const target = from + offset;
        if (offset === 0 || from < 0 || target < 0 || target >= cards.length) return [...cards];
        return move(cards, from, target);
    },

    movingCardToTop(cardID: string, cards: readonly MergedRepoCardModel[]): MergedRepoCardModel[] {
        const from = cards.findIndex((card) => card.id === cardID);
        return from > 0 ? move(cards, from, 0) : [...cards];
    },

    /** `https://github.com/Org/App.git` and `github.com/org/app/` both read `github.com/org/app`. */
    normalizedRepoKey(repository: string | null | undefined): string | undefined {
        if (repository == null) return undefined;
        let normalized = trimWhitespacesAndNewlines(repository).toLowerCase();
        if (normalized === "") return undefined;
        if (normalized.endsWith(".git")) normalized = normalized.slice(0, -4);
        while (normalized.endsWith("/")) normalized = normalized.slice(0, -1);
        const scheme = normalized.indexOf("://");
        if (scheme >= 0) normalized = normalized.slice(scheme + 3);
        return normalized === "" ? undefined : normalized;
    },
};

function move<T>(items: readonly T[], from: number, to: number): T[] {
    const updated = [...items];
    const [moved] = updated.splice(from, 1);
    updated.splice(to, 0, moved as T);
    return updated;
}
