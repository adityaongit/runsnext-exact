// Project.swift and WatchedProject.swift: CircleCI v1.1 projects and users (snake_case JSON), and the watched project.
import { Fields, readArray, readString, type Decoder } from "../json.ts";

export interface LastBuildInfo {
    pushedAt?: string;
    vcsRevision?: string;
    buildNum?: number;
}

export interface BranchInfo {
    pusherLogins?: string[];
    lastNonSuccess?: LastBuildInfo;
    lastSuccess?: LastBuildInfo;
}

export interface Project {
    vcsUrl?: string;
    followed?: boolean;
    username: string;
    reponame: string;
    vcsType?: string;
    branches?: Record<string, BranchInfo>;
}

export interface User {
    name?: string;
    login?: string;
    avatarUrl?: string;
    selectedEmail?: string;
}

const decodeLastBuildInfo: Decoder<LastBuildInfo> = (json, path) => {
    const f = Fields.of(json, path);
    return { pushedAt: f.optString("pushed_at"), vcsRevision: f.optString("vcs_revision"), buildNum: f.optInt("build_num") };
};

const decodeBranchInfo: Decoder<BranchInfo> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        pusherLogins: f.opt("pusher_logins", readArray(readString)),
        lastNonSuccess: f.opt("last_non_success", decodeLastBuildInfo),
        lastSuccess: f.opt("last_success", decodeLastBuildInfo),
    };
};

export const decodeProject: Decoder<Project> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        vcsUrl: f.optString("vcs_url"),
        followed: f.optBool("followed"),
        username: f.string("username"),
        reponame: f.string("reponame"),
        vcsType: f.optString("vcs_type"),
        branches: f.opt("branches", (v, p) => {
            Fields.of(v, p); // must be an object
            const result: Record<string, BranchInfo> = {};
            for (const [name, info] of Object.entries(v as Record<string, unknown>)) result[name] = decodeBranchInfo(info, `${p}.${name}`);
            return result;
        }),
    };
};

export const decodeUser: Decoder<User> = (json, path) => {
    const f = Fields.of(json, path);
    return { name: f.optString("name"), login: f.optString("login"), avatarUrl: f.optString("avatar_url"), selectedEmail: f.optString("selected_email") };
};

const vcsTypePrefix = (p: Project): "gh" | "bb" =>
    p.vcsUrl !== undefined && !p.vcsUrl.includes("github.com") && p.vcsUrl.includes("bitbucket.org") ? "bb" : "gh";

export const Project = {
    id: (p: Project) => `${p.username}/${p.reponame}`,
    slug: (p: Project) => `${p.username}/${p.reponame}`,
    vcsTypePrefix,
    displayName: (p: Project) => `${p.username}/${p.reponame}`,
    externalUrl: (p: Project) => p.vcsUrl ?? `https://github.com/${p.username}/${p.reponame}`,
};

export const User = {
    /** Name, login and email, lowercased. */
    identities: (u: User): Set<string> =>
        new Set([u.name, u.login, u.selectedEmail].filter((s): s is string => s !== undefined).map((s) => s.toLowerCase())),
};

export type FollowMode = "all" | "mine";
export const FollowMode = {
    allCases: ["all", "mine"] as readonly FollowMode[],
    displayName: (m: FollowMode) => (m === "all" ? "All builds" : "My builds only"),
};

/** A CircleCI project the person watches. `id` is "gh/org/repo". */
export interface WatchedProject {
    id: string;
    vcsType: string;
    orgName: string;
    repoName: string;
    followMode: FollowMode;
    isEnabled: boolean;
}

export const WatchedProject = {
    make: (p: { id: string; vcsType: string; orgName: string; repoName: string; followMode?: FollowMode; isEnabled?: boolean }): WatchedProject =>
        ({ followMode: "all", isEnabled: true, ...p }),
    fromProject(project: Project, followMode: FollowMode = "all"): WatchedProject {
        const vcsType = vcsTypePrefix(project);
        return { id: `${vcsType}/${project.username}/${project.reponame}`, vcsType, orgName: project.username, repoName: project.reponame, followMode, isEnabled: true };
    },
    displayName: (p: WatchedProject) => `${p.orgName}/${p.repoName}`,
    slug: (p: WatchedProject) => `${p.orgName}/${p.repoName}`,
    /** Bitbucket for "bb", GitHub for anything else, as CircleCI defaults. */
    repositoryURL: (p: WatchedProject) => `https://${p.vcsType === "bb" ? "bitbucket.org" : "github.com"}/${p.orgName}/${p.repoName}`,
};
