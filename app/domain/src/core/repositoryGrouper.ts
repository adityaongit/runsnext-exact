// RepositoryGrouper.swift: groups provider builds and deployments into repository cards.
import type { Build } from "./build.ts";
import { Build as BuildOps } from "./build.ts";
import { DeployEnvironment } from "./deployEnvironment.ts";
import type { WatchedProject } from "./project.ts";
import { WatchedProject as WatchedProjectOps } from "./project.ts";
import { WorkflowSpan, type BranchActivity, type BranchDeployment, type RepoCard } from "./repoCard.ts";
import { VercelDeployment as DeploymentOps, type VercelDeployment, type WatchedVercelProject } from "./vercel.ts";
import { by, maxBy, own } from "../text.ts";

export interface RepositoryGrouperInput {
    watchedProjects: readonly WatchedProject[];
    watchedVercelProjects: readonly WatchedVercelProject[];
    /** CircleCI builds by `WatchedProject.slug`. */
    buildsByProject: Readonly<Record<string, readonly Build[]>>;
    /** Vercel deployments by project id. */
    deploymentsByProject: Readonly<Record<string, readonly VercelDeployment[]>>;
    /** Per environment, the branch live on it by project slug. */
    deployedBranchBySlugByEnv?: Partial<Record<DeployEnvironment, Readonly<Record<string, string>>>>;
    /** Per environment, the branch deploying to it by project slug. */
    deployingBranchBySlugByEnv?: Partial<Record<DeployEnvironment, Readonly<Record<string, string>>>>;
    maxBranchesPerProject?: number;
}

const activity = (b: Build) => BuildOps.activityDate(b)?.getTime() ?? -Infinity;

export const RepositoryGrouper = {
    /** Cards that have at least one branch, most recent activity first. */
    cards(input: RepositoryGrouperInput): RepoCard[] {
        const maxBranches = Math.max(0, input.maxBranchesPerProject ?? 5);
        const vercelByRepoSlug = new Map<string, WatchedVercelProject[]>();
        const unlinkedVercel: WatchedVercelProject[] = [];
        for (const project of input.watchedVercelProjects) {
            if (project.repoSlug == null) {
                unlinkedVercel.push(project);
                continue;
            }
            const slug = project.repoSlug.toLowerCase();
            vercelByRepoSlug.set(slug, [...(vercelByRepoSlug.get(slug) ?? []), project]);
        }

        const result: { card: RepoCard; latest: number }[] = [];
        for (const project of input.watchedProjects) {
            const key = WatchedProjectOps.slug(project).toLowerCase();
            const vercel = vercelByRepoSlug.get(key) ?? [];
            vercelByRepoSlug.delete(key);
            result.push(makeCard(input, maxBranches, project.id, project.repoName, project, vercel));
        }
        for (const slug of [...vercelByRepoSlug.keys()].sort()) {
            const projects = vercelByRepoSlug.get(slug) ?? [];
            const first = projects[0];
            if (!first) continue;
            const title = slug.split("/").filter((piece) => piece !== "").pop() ?? slug;
            result.push(makeCard(input, maxBranches, `vercel:${first.id}`, title, undefined, projects));
        }
        for (const project of unlinkedVercel) {
            result.push(makeCard(input, maxBranches, `vercel:${project.id}`, project.projectName, undefined, [project]));
        }

        return result
            .filter((entry) => entry.card.branches.length > 0)
            .sort(by((l, r) => {
                if (l.latest !== r.latest) return l.latest > r.latest;
                if (l.card.title !== r.card.title) return l.card.title.toLowerCase() < r.card.title.toLowerCase();
                return l.card.id < r.card.id;
            }))
            .map((entry) => entry.card);
    },
};

function makeCard(
    input: RepositoryGrouperInput,
    maxBranches: number,
    id: string,
    title: string,
    circleCI: WatchedProject | undefined,
    vercel: WatchedVercelProject[],
): { card: RepoCard; latest: number } {
    const buildsByBranch = new Map<string, Build[]>();
    for (const build of circleCI ? own(input.buildsByProject, WatchedProjectOps.slug(circleCI)) ?? [] : []) {
        const branch = build.branch ?? "unknown";
        buildsByBranch.set(branch, [...(buildsByBranch.get(branch) ?? []), build]);
    }

    const deploymentsByBranch = new Map<string, BranchDeployment[]>();
    for (const project of vercel) {
        for (const deployment of own(input.deploymentsByProject, project.id) ?? []) {
            const branch = deployment.meta?.githubCommitRef ?? deployment.meta?.gitBranch ?? "unknown";
            deploymentsByBranch.set(branch, [...(deploymentsByBranch.get(branch) ?? []), { project, deployment }]);
        }
    }

    const latestByBranch = new Map<string, number>();
    for (const [branch, builds] of buildsByBranch) {
        latestByBranch.set(branch, Math.max(-Infinity, ...builds.map(activity)));
    }
    for (const [branch, deployments] of deploymentsByBranch) {
        const latest = Math.max(-Infinity, ...deployments.map((d) => d.deployment.createdAt));
        latestByBranch.set(branch, Math.max(latestByBranch.get(branch) ?? -Infinity, latest));
    }

    const branchesByRecency = [...latestByBranch.keys()].sort(by((b1, b2) => {
        const d1 = latestByBranch.get(b1) ?? -Infinity;
        const d2 = latestByBranch.get(b2) ?? -Infinity;
        return d1 !== d2 ? d1 > d2 : b1 < b2;
    }));

    const pinned = pinnedBranches(input, circleCI, vercel);
    const selected = branchesByRecency.slice(0, maxBranches);
    for (const branch of branchesByRecency) {
        if (pinned.has(branch) && !selected.includes(branch)) selected.push(branch);
    }

    const branches: BranchActivity[] = selected.map((branch) => {
        const jobs = buildsByBranch.get(branch) ?? [];
        const build = maxBy(jobs, activity);
        return {
            branch,
            build,
            span: build ? WorkflowSpan.of(siblings(build, jobs)) : undefined,
            deployments: newestPerTarget(deploymentsByBranch.get(branch) ?? [], vercel),
        };
    });

    return {
        card: { id, title, circleCI, vercel, branches },
        latest: Math.max(-Infinity, ...latestByBranch.values()),
    };
}

/** Branches that show even when older than the top N: the branch live (or mid-deploy) on each
 *  environment, and the branch in production on Vercel. Otherwise its badge would never render. */
function pinnedBranches(input: RepositoryGrouperInput, circleCI: WatchedProject | undefined, vercel: WatchedVercelProject[]): Set<string> {
    const pinned = new Set<string>();
    if (circleCI) {
        const slug = WatchedProjectOps.slug(circleCI);
        for (const env of DeployEnvironment.allCases) {
            const deployed = own(input.deployedBranchBySlugByEnv?.[env], slug);
            if (deployed !== undefined) pinned.add(deployed);
            const deploying = own(input.deployingBranchBySlugByEnv?.[env], slug);
            if (deploying !== undefined) pinned.add(deploying);
        }
    }
    for (const project of vercel) {
        const production = maxBy((own(input.deploymentsByProject, project.id) ?? []).filter(DeploymentOps.isProduction), (d) => d.createdAt);
        const branch = production?.meta?.githubCommitRef ?? production?.meta?.gitBranch;
        if (branch !== undefined) pinned.add(branch);
    }
    return pinned;
}

/** The newest deployment per (project, target), in the projects' order, production first. */
function newestPerTarget(deployments: BranchDeployment[], order: WatchedVercelProject[]): BranchDeployment[] {
    const newest = new Map<string, BranchDeployment>();
    for (const item of deployments) {
        const key = `${item.project.id}#${item.deployment.target ?? "preview"}`;
        const existing = newest.get(key);
        if (existing && existing.deployment.createdAt >= item.deployment.createdAt) continue;
        newest.set(key, item);
    }
    const rank = new Map(order.map((project, index) => [project.id, index] as const));
    return [...newest.values()].sort(by((l, r) => {
        const lRank = rank.get(l.project.id) ?? order.length;
        const rRank = rank.get(r.project.id) ?? order.length;
        if (lRank !== rRank) return lRank < rRank;
        const lProd = DeploymentOps.isProduction(l.deployment);
        if (lProd !== DeploymentOps.isProduction(r.deployment)) return lProd;
        return l.deployment.createdAt > r.deployment.createdAt;
    }));
}

function siblings(build: Build, jobs: Build[]): Build[] {
    const id = build.workflows?.workflowId;
    return id === undefined ? [build] : jobs.filter((job) => job.workflows?.workflowId === id);
}
