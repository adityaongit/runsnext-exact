// VercelDeployment.swift, VercelProject.swift and WatchedVercelProject.swift.
import type { FollowMode } from "./project.ts";
import { Fields, readArray, type Decoder } from "../json.ts";
import { characterCount, newline, trimWhitespaces } from "../text.ts";

export interface VercelDeploymentMeta {
    githubCommitRef?: string;
    githubCommitSha?: string;
    githubCommitMessage?: string;
    githubCommitAuthorName?: string;
    githubCommitAuthorLogin?: string;
    githubPrId?: string;
    gitBranch?: string;
    gitSha?: string;
    /** The host Vercel aliases to the newest deployment on this branch. Vercel truncates and hashes
     *  it past 63 characters, so it cannot be derived from the project, branch and scope names. */
    branchAlias?: string;
}

export interface VercelDeploymentCreator {
    uid?: string;
    username?: string;
    email?: string;
}

export interface VercelDeployment {
    uid: string;
    name: string;
    url?: string;
    state?: string;
    readyState?: string;
    /** Milliseconds since 1970. */
    createdAt: number;
    buildingAt?: number;
    ready?: number;
    meta?: VercelDeploymentMeta;
    creator?: VercelDeploymentCreator;
    target?: string;
}

const decodeMeta: Decoder<VercelDeploymentMeta> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        githubCommitRef: f.optString("githubCommitRef"),
        githubCommitSha: f.optString("githubCommitSha"),
        githubCommitMessage: f.optString("githubCommitMessage"),
        githubCommitAuthorName: f.optString("githubCommitAuthorName"),
        githubCommitAuthorLogin: f.optString("githubCommitAuthorLogin"),
        githubPrId: f.optString("githubPrId"),
        gitBranch: f.optString("gitBranch"),
        gitSha: f.optString("gitSha"),
        branchAlias: f.optString("branchAlias"),
    };
};

const decodeCreator: Decoder<VercelDeploymentCreator> = (json, path) => {
    const f = Fields.of(json, path);
    return { uid: f.optString("uid"), username: f.optString("username"), email: f.optString("email") };
};

export const decodeVercelDeployment: Decoder<VercelDeployment> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        uid: f.string("uid"),
        name: f.string("name"),
        url: f.optString("url"),
        state: f.optString("state"),
        readyState: f.optString("readyState"),
        createdAt: f.int("createdAt"),
        buildingAt: f.optInt("buildingAt"),
        ready: f.optInt("ready"),
        meta: f.opt("meta", decodeMeta),
        creator: f.opt("creator", decodeCreator),
        target: f.optString("target"),
    };
};

export const decodeVercelDeploymentsResponse: Decoder<{ deployments: VercelDeployment[] }> = (json, path) =>
    ({ deployments: Fields.of(json, path).req("deployments", readArray(decodeVercelDeployment)) });

export const VercelDeploymentMeta = {
    branch: (m: VercelDeploymentMeta) => m.githubCommitRef ?? m.gitBranch,
    commitSha: (m: VercelDeploymentMeta) => {
        const sha = m.githubCommitSha ?? m.gitSha;
        return sha === undefined ? undefined : Array.from(sha).slice(0, 7).join("");
    },
    prNumber: (m: VercelDeploymentMeta) => m.githubPrId,
    commitMessage: (m: VercelDeploymentMeta) => m.githubCommitMessage,
    authorName: (m: VercelDeploymentMeta) => m.githubCommitAuthorName,
    authorLogin: (m: VercelDeploymentMeta) => m.githubCommitAuthorLogin,
};

export type VercelDeploymentStatus = "BUILDING" | "QUEUED" | "READY" | "ERROR" | "CANCELED" | "INITIALIZING" | "unknown";

const VERCEL_NAMES: Record<VercelDeploymentStatus, string> = {
    BUILDING: "Building",
    QUEUED: "Queued",
    READY: "Ready",
    ERROR: "Error",
    CANCELED: "Canceled",
    INITIALIZING: "Initializing",
    unknown: "Unknown",
};

export const VercelDeploymentStatus = {
    from(state: string | null | undefined): VercelDeploymentStatus {
        if (state == null) return "unknown";
        const upper = state.toUpperCase();
        return upper !== "UNKNOWN" && Object.prototype.hasOwnProperty.call(VERCEL_NAMES, upper) ? (upper as VercelDeploymentStatus) : "unknown";
    },
    isSuccess: (s: VercelDeploymentStatus) => s === "READY",
    isFailure: (s: VercelDeploymentStatus) => s === "ERROR",
    isRunning: (s: VercelDeploymentStatus) => s === "BUILDING" || s === "QUEUED" || s === "INITIALIZING",
    displayName: (s: VercelDeploymentStatus) => VERCEL_NAMES[s],
    color(s: VercelDeploymentStatus): "green" | "red" | "gray" | "yellow" {
        if (s === "READY") return "green";
        if (s === "ERROR") return "red";
        return VercelDeploymentStatus.isRunning(s) ? "yellow" : "gray";
    },
};

export const VercelDeployment = {
    /** Vercel marks production deployments with `target == "production"`. */
    isProduction: (d: VercelDeployment) => d.target === "production",
    deploymentStatus: (d: VercelDeployment) => VercelDeploymentStatus.from(d.readyState ?? d.state),
    projectName: (d: VercelDeployment) => d.name,
    deploymentUrl: (d: VercelDeployment) => (d.url === undefined ? undefined : `https://${d.url}`),
    vercelDashboardUrl: (d: VercelDeployment) => `https://vercel.com/deployments/${d.uid}`,

    /** The branch URL, which always serves the newest deployment on that branch. */
    branchPreviewUrl(d: VercelDeployment): string | undefined {
        const alias = d.meta?.branchAlias;
        return d.target === "production" || !alias ? undefined : `https://${alias}`;
    },

    authorDisplayName(d: VercelDeployment): string | undefined {
        for (const candidate of [d.meta?.githubCommitAuthorLogin, d.meta?.githubCommitAuthorName]) {
            const name = candidate === undefined ? "" : trimWhitespaces(candidate);
            if (name !== "") return name;
        }
        return undefined;
    },

    truncatedCommitMessage(d: VercelDeployment): string {
        const message = d.meta?.githubCommitMessage;
        if (message === undefined) return "No commit message";
        const firstLine = message.split(newline)[0] as string;
        return characterCount(firstLine) > 50 ? Array.from(firstLine).slice(0, 47).join("") + "..." : firstLine;
    },

    createdDate: (d: VercelDeployment) => new Date(d.createdAt),
    stateChangeDate: (d: VercelDeployment) => new Date(d.ready ?? d.createdAt),

    /** "just now", "5m ago", "3h ago", "2d ago". `now` replaces Swift's `Date()`. */
    relativeTime(d: VercelDeployment, now: Date): string {
        const interval = (now.getTime() - d.createdAt) / 1000;
        if (interval < 60) return "just now";
        if (interval < 3600) return `${Math.trunc(interval / 60)}m ago`;
        if (interval < 86400) return `${Math.trunc(interval / 3600)}h ago`;
        return `${Math.trunc(interval / 86400)}d ago`;
    },
};

/** The git repository a Vercel project deploys from. Only the GitHub shape is read. */
export interface VercelProjectLink {
    type?: string;
    org?: string;
    repo?: string;
    productionBranch?: string;
}

export interface VercelProject {
    id: string;
    name: string;
    accountId?: string;
    framework?: string;
    createdAt?: number;
    updatedAt?: number;
    link?: VercelProjectLink;
}

const decodeLink: Decoder<VercelProjectLink> = (json, path) => {
    const f = Fields.of(json, path);
    return { type: f.optString("type"), org: f.optString("org"), repo: f.optString("repo"), productionBranch: f.optString("productionBranch") };
};

export const decodeVercelProject: Decoder<VercelProject> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        id: f.string("id"),
        name: f.string("name"),
        accountId: f.optString("accountId"),
        framework: f.optString("framework"),
        createdAt: f.optInt("createdAt"),
        updatedAt: f.optInt("updatedAt"),
        link: f.opt("link", decodeLink),
    };
};

export const decodeVercelProjectsResponse: Decoder<{ projects: VercelProject[] }> = (json, path) =>
    ({ projects: Fields.of(json, path).req("projects", readArray(decodeVercelProject)) });

export const VercelProject = {
    displayName: (p: VercelProject) => p.name,
    /** `org/repo` lowercased for GitHub-linked projects; CLI-deployed projects have none. */
    repoSlug: (p: VercelProject): string | undefined => {
        const link = p.link;
        if (link?.type !== "github" || link.org === undefined || link.repo === undefined) return undefined;
        return `${link.org}/${link.repo}`.toLowerCase();
    },
};

/** A Vercel project the person watches. `repoSlug` (`org/repo` lowercased) merges its deployments
 *  into the repository's card; it comes from the git link, or from Settings when Vercel reports none. */
export interface WatchedVercelProject {
    id: string;
    teamId?: string;
    projectName: string;
    repoSlug?: string;
    followMode: FollowMode;
    isEnabled: boolean;
}

export const WatchedVercelProject = {
    make: (p: { id: string; teamId?: string; projectName: string; repoSlug?: string; followMode?: FollowMode; isEnabled?: boolean }): WatchedVercelProject =>
        ({ followMode: "all", isEnabled: true, ...p }),
    fromProject: (project: VercelProject, teamId: string | undefined, followMode: FollowMode = "all"): WatchedVercelProject =>
        ({ id: project.id, teamId, projectName: project.name, repoSlug: VercelProject.repoSlug(project), followMode, isEnabled: true }),
    displayName: (p: WatchedVercelProject) => p.projectName,
};
