// DeployEnvironment.swift and ProductionBranchMatcher.swift.
import type { Build } from "./build.ts";
import { Build as BuildOps } from "./build.ts";
import { characterCount, trimWhitespacesAndNewlines } from "../text.ts";

export const ProductionBranchMatcher = {
    /** Case-insensitive; a pattern is an exact name or holds one `*` for any run of characters. */
    isProduction(branch: string | null | undefined, patterns: readonly string[]): boolean {
        if (branch == null) return false;
        const trimmed = trimWhitespacesAndNewlines(branch);
        if (trimmed === "") return false;
        const candidate = trimmed.toLowerCase();
        return patterns.some((pattern) => matches(candidate, pattern));
    },
};

function matches(candidate: string, rawPattern: string): boolean {
    const pattern = trimWhitespacesAndNewlines(rawPattern).toLowerCase();
    if (pattern === "") return false;
    const star = pattern.indexOf("*");
    if (star < 0) return candidate === pattern;
    const prefix = pattern.slice(0, star);
    const suffix = pattern.slice(star + 1); // A second `*` is a literal, as in Swift.
    if (characterCount(candidate) < characterCount(prefix) + characterCount(suffix)) return false;
    return candidate.startsWith(prefix) && candidate.endsWith(suffix);
}

export type DeployEnvironment = "devnet" | "sigma";

const WORKFLOWS: Record<DeployEnvironment, ReadonlySet<string>> = {
    // `devnet-manual-deploy` and `sigma-manual-deploy` deploy any branch on demand;
    // `build-and-deploy` continuously deploys non-production branches to devnet.
    devnet: new Set(["devnet-manual-deploy", "build-and-deploy"]),
    sigma: new Set(["sigma-manual-deploy"]),
};

export const DeployEnvironment = {
    allCases: ["devnet", "sigma"] as readonly DeployEnvironment[],

    /** `DeployEnvironment(rawValue:)`. */
    from: (raw: string): DeployEnvironment | undefined => (raw === "devnet" || raw === "sigma" ? raw : undefined),

    deployWorkflows: (env: DeployEnvironment): ReadonlySet<string> => WORKFLOWS[env],
    label: (env: DeployEnvironment): string => env,

    target(build: Build, productionBranches: readonly string[]): DeployEnvironment | undefined {
        return DeployEnvironment.allCases.find((env) => DeployEnvironment.isDeploy(env, build, productionBranches));
    },

    /** `build-and-deploy` also runs on production branches for prod, so those are excluded. */
    isDeploy(env: DeployEnvironment, build: Build, productionBranches: readonly string[]): boolean {
        const workflow = build.workflows?.workflowName?.toLowerCase();
        if (workflow === undefined || !WORKFLOWS[env].has(workflow)) return false;
        return !(workflow === "build-and-deploy" && ProductionBranchMatcher.isProduction(build.branch, productionBranches));
    },

    /** Unique deploy workflows for a project's builds, newest first. Equal dates keep first-seen order
     *  (Swift leaves it to dictionary order). */
    deployWorkflowsNewestFirst(
        env: DeployEnvironment,
        builds: readonly Build[],
        productionBranches: readonly string[],
    ): { workflowId: string; branch: string }[] {
        const date = (b: Build) => BuildOps.activityDate(b)?.getTime() ?? -Infinity;
        const latestByWorkflow = new Map<string, Build>();
        for (const build of builds) {
            if (!DeployEnvironment.isDeploy(env, build, productionBranches)) continue;
            const workflowId = build.workflows?.workflowId;
            if (workflowId === undefined) continue;
            const existing = latestByWorkflow.get(workflowId);
            if (existing && date(existing) >= date(build)) continue;
            latestByWorkflow.set(workflowId, build);
        }
        return [...latestByWorkflow]
            .sort((a, b) => date(b[1]) - date(a[1]) || 0)
            .flatMap(([workflowId, build]) => (build.branch === undefined ? [] : [{ workflowId, branch: build.branch }]));
    },
};
