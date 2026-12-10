// Wire types and decoders for the /v1 API (APIModels.swift), checked against backend/openapi.yaml and
// contracts/examples/*.json. The workspace and monitoring types are in workspace.ts and ActionResponse
// is in buildAction.ts, next to the Swift logic that reads them. Decoding rules are in ../json.ts.
import { BuildStatus } from "../core/buildStatus.ts";
import { DeployEnvironment, ProductionBranchMatcher } from "../core/deployEnvironment.ts";
import { Fields, readArray, readOneOf, readString, type Decoder } from "../json.ts";
import { ProductionBranches } from "./productionBranches.ts";
import { SafeLink } from "./safeLink.ts";

// MARK: Enums. An unknown value fails the whole response, as Swift's synthesized decoding does.

export type Provider = "circleci" | "vercel";
export const Provider = {
    allCases: ["circleci", "vercel"] as readonly Provider[],
    title: (p: Provider) => (p === "circleci" ? "CircleCI" : "Vercel"),
};

export type ProjectFollowMode = "all" | "mine";
export const ProjectFollowMode = {
    allCases: ["all", "mine"] as readonly ProjectFollowMode[],
    title: (m: ProjectFollowMode) => (m === "all" ? "All builds" : "My builds only"),
};

export type MonitoringMode = "legacy" | "webhook" | "manual";
export const MonitoringMode = {
    allCases: ["legacy", "webhook", "manual"] as readonly MonitoringMode[],
    title: (m: MonitoringMode) => ({ legacy: "Scheduled checks", webhook: "Webhooks", manual: "Manual refresh" })[m],
};

const readProvider = readOneOf(Provider.allCases);
const readFollowMode = readOneOf(ProjectFollowMode.allCases);
export const readMonitoringMode = readOneOf(MonitoringMode.allCases);

// MARK: Builds

export interface BuildJob {
    id: string;
    name: string;
    status: string;
    approvalRequestId?: string;
}

export interface BuildSummary {
    id: string;
    projectId: string;
    provider: Provider;
    projectName: string;
    branch: string;
    status: string;
    commit?: string;
    commitMessage?: string;
    author?: string;
    workflowName?: string;
    buildNumber?: number;
    pullRequestNumber?: number;
    pullRequestTitle?: string;
    pullRequestUrl?: string;
    previewUrl?: string;
    startedAt?: Date;
    finishedAt?: Date;
    updatedAt: Date;
    url?: string;
    environment?: string;
    autoApproveArmed?: boolean;
    /** The workflow's jobs as the server last read them. CircleCI runs carry them, Vercel
     *  deployments send an empty list, and older caches have none. */
    jobs?: BuildJob[];
}

/** `GET /v1/builds/{id}`. Swift nests the summary; here the detail is its own summary, flat as on the wire. */
export interface BuildDetail extends BuildSummary {
    jobs: BuildJob[];
    availableActions: string[];
}

export interface RepositorySummary {
    id: string;
    name: string;
    repository?: string;
    builds: BuildSummary[];
}

export interface RepositoriesResponse {
    items: RepositorySummary[];
    updatedAt: Date;
}

export const decodeBuildJob: Decoder<BuildJob> = (json, path) => {
    const f = Fields.of(json, path);
    return { id: f.string("id"), name: f.string("name"), status: f.string("status"), approvalRequestId: f.optString("approvalRequestId") };
};

export const decodeBuildSummary: Decoder<BuildSummary> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        id: f.string("id"),
        projectId: f.string("projectId"),
        provider: f.req("provider", readProvider),
        projectName: f.string("projectName"),
        branch: f.string("branch"),
        status: f.string("status"),
        commit: f.optString("commit"),
        commitMessage: f.optString("commitMessage"),
        author: f.optString("author"),
        workflowName: f.optString("workflowName"),
        buildNumber: f.optInt("buildNumber"),
        pullRequestNumber: f.optInt("pullRequestNumber"),
        pullRequestTitle: f.optString("pullRequestTitle"),
        pullRequestUrl: f.optString("pullRequestUrl"),
        previewUrl: f.optString("previewUrl"),
        startedAt: f.optDate("startedAt"),
        finishedAt: f.optDate("finishedAt"),
        updatedAt: f.date("updatedAt"),
        url: f.optString("url"),
        environment: f.optString("environment"),
        autoApproveArmed: f.optBool("autoApproveArmed"),
        jobs: f.opt("jobs", readArray(decodeBuildJob)),
    };
};

export const decodeBuildDetail: Decoder<BuildDetail> = (json, path) => {
    const f = Fields.of(json, path);
    return { ...decodeBuildSummary(json, path), jobs: f.req("jobs", readArray(decodeBuildJob)), availableActions: f.req("availableActions", readArray(readString)) };
};

export const decodeRepositorySummary: Decoder<RepositorySummary> = (json, path) => {
    const f = Fields.of(json, path);
    return { id: f.string("id"), name: f.string("name"), repository: f.optString("repository"), builds: f.req("builds", readArray(decodeBuildSummary)) };
};

export const decodeRepositoriesResponse: Decoder<RepositoriesResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return { items: f.req("items", readArray(decodeRepositorySummary)), updatedAt: f.date("updatedAt") };
};

export const BuildJob = {
    /** CircleCI approval jobs carry a request id whatever their state; other jobs never do. */
    isApprovalGate: (job: BuildJob) => job.approvalRequestId !== undefined,
};

const normalizedStatus = (b: BuildSummary) => BuildStatus.from(b.status);
const isActive = (b: BuildSummary) => BuildStatus.isRunning(normalizedStatus(b)) || BuildStatus.isPending(normalizedStatus(b));

/** BuildSummary's computed properties in APIModels.swift. Duration is in buildDuration.ts. */
export const BuildSummary = {
    normalizedStatus,
    isActive,
    safeURL: (b: BuildSummary) => SafeLink.web(b.url),
    safePullRequestURL: (b: BuildSummary) => SafeLink.web(b.pullRequestUrl),
    safePreviewURL: (b: BuildSummary) => SafeLink.web(b.previewUrl),

    /** The environment this run deploys to. `build-and-deploy` on a production branch ships to
     *  production, so it is not a devnet deploy whatever else the run says. */
    deployEnvironment(b: BuildSummary, productionBranches: readonly string[]): DeployEnvironment | undefined {
        if (b.provider !== "circleci") return undefined;
        const workflowName = b.workflowName?.toLowerCase();
        if (workflowName !== undefined) {
            if (workflowName === "build-and-deploy" && ProductionBranchMatcher.isProduction(b.branch, productionBranches)) return undefined;
            const env = DeployEnvironment.allCases.find((e) => DeployEnvironment.deployWorkflows(e).has(workflowName));
            if (env) return env;
        }
        return b.environment === undefined ? undefined : DeployEnvironment.from(b.environment.toLowerCase());
    },

    isDeployHold: (b: BuildSummary, productionBranches: readonly string[]) =>
        b.provider === "circleci" && BuildStatus.isPending(normalizedStatus(b)) && BuildSummary.deployEnvironment(b, productionBranches) !== undefined,

    /** The approval gate the run is stopped at. Its name is what a person approves or rejects. */
    openApprovalJob: (b: BuildSummary): BuildJob | undefined =>
        b.jobs?.find((job) => BuildJob.isApprovalGate(job) && BuildStatus.isPending(BuildStatus.from(job.status))),

    /** A CircleCI run in progress with an approval gate open or still ahead. Unknown jobs (an older cache)
     *  count any active CircleCI run, as before. */
    canArmAutoApprove(b: BuildSummary): boolean {
        if (b.provider !== "circleci" || !isActive(b)) return false;
        if (b.jobs === undefined) return true;
        return b.jobs.some((job) => BuildJob.isApprovalGate(job) && !BuildStatus.isTerminal(BuildStatus.from(job.status)));
    },

    /** The author, unless it is one of the viewer's own logins. */
    authorExcluding: (b: BuildSummary, logins: ReadonlySet<string>): string | undefined =>
        b.author === undefined || logins.has(b.author.toLowerCase()) ? undefined : b.author,
};

// MARK: Account, projects, activity, preferences

export interface Connection {
    id: string;
    provider: Provider;
    label: string;
    needsReconnect: boolean;
}

export interface ProjectSummary {
    id: string;
    connectionId: string;
    provider: Provider;
    name: string;
    repository?: string;
    isWatched: boolean;
    monitoringMode?: MonitoringMode;
    followMode?: ProjectFollowMode;
    sortOrder?: number;
}

export interface ProjectListResponse {
    items: ProjectSummary[];
    watchLimit?: number;
}

export interface ActivityEvent {
    id: string;
    buildId: string;
    projectName: string;
    branch: string;
    status: string;
    occurredAt: Date;
}

export interface ActivityResponse {
    items: ActivityEvent[];
    nextCursor?: string;
}

export interface NotificationPreferences {
    success: boolean;
    failure: boolean;
    approval: boolean;
    started: boolean;
    /** Absent from servers that predate the setting. */
    productionBranches?: string[];
}

export interface AutoApproveResponse {
    buildId: string;
    armed: boolean;
}

export const decodeConnection: Decoder<Connection> = (json, path) => {
    const f = Fields.of(json, path);
    return { id: f.string("id"), provider: f.req("provider", readProvider), label: f.string("label"), needsReconnect: f.bool("needsReconnect") };
};

export const decodeProjectSummary: Decoder<ProjectSummary> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        id: f.string("id"),
        connectionId: f.string("connectionId"),
        provider: f.req("provider", readProvider),
        name: f.string("name"),
        repository: f.optString("repository"),
        isWatched: f.bool("isWatched"),
        monitoringMode: f.opt("monitoringMode", readMonitoringMode),
        followMode: f.opt("followMode", readFollowMode),
        sortOrder: f.optInt("sortOrder"),
    };
};

export const decodeProjectListResponse: Decoder<ProjectListResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return { items: f.req("items", readArray(decodeProjectSummary)), watchLimit: f.optInt("watchLimit") };
};

export const decodeActivityEvent: Decoder<ActivityEvent> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        id: f.string("id"),
        buildId: f.string("buildId"),
        projectName: f.string("projectName"),
        branch: f.string("branch"),
        status: f.string("status"),
        occurredAt: f.date("occurredAt"),
    };
};

export const decodeActivityResponse: Decoder<ActivityResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return { items: f.req("items", readArray(decodeActivityEvent)), nextCursor: f.optString("nextCursor") };
};

/** All four switches are required, as Swift's synthesized decoding requires them. */
export const decodeNotificationPreferences: Decoder<NotificationPreferences> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        success: f.bool("success"),
        failure: f.bool("failure"),
        approval: f.bool("approval"),
        started: f.bool("started"),
        productionBranches: f.opt("productionBranches", readArray(readString)),
    };
};

export const NotificationPreferences = {
    defaults: (): NotificationPreferences => ({ success: true, failure: true, approval: true, started: false }),
    effectiveProductionBranches: (p: NotificationPreferences): readonly string[] => p.productionBranches ?? ProductionBranches.defaults,
};

export const ProjectSummary = {
    effectiveFollowMode: (p: ProjectSummary): ProjectFollowMode => p.followMode ?? "all",
};

export const decodeAutoApproveResponse: Decoder<AutoApproveResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return { buildId: f.string("buildId"), armed: f.bool("armed") };
};

/** `{ "items": [...] }`. */
export const decodeItemList = <T>(item: Decoder<T>): Decoder<{ items: T[] }> => (json, path) =>
    ({ items: Fields.of(json, path).req("items", readArray(item)) });

// MARK: Session, actions, registrations, app versions, errors

export interface SessionTokens {
    accessToken: string;
    refreshToken: string;
}

export const decodeSessionTokens: Decoder<SessionTokens> = (json, path) => {
    const f = Fields.of(json, path);
    return { accessToken: f.string("accessToken"), refreshToken: f.string("refreshToken") };
};

/** `POST /v1/connections/vercel/oauth`. Swift decodes a `URL`; this keeps the string. */
export const decodeOAuthResponse: Decoder<{ url: string }> = (json, path) => ({ url: Fields.of(json, path).string("url") });

/** `PUT /v1/devices` body. `fcm` arrives with the backend's Google sign-in and FCM phase. */
export interface DeviceRegistration {
    token: string;
    environment: "sandbox" | "production" | "fcm";
}

/** `GET /v1/app-versions`: the newest App Store and TestFlight versions for each Apple platform. */
export interface AppVersionsResponse {
    appStoreID: string;
    ios: { latestVersion: string; testFlightVersion?: string };
    macos: { latestVersion: string; testFlightVersion?: string };
}

const decodePlatformVersions: Decoder<AppVersionsResponse["ios"]> = (json, path) => {
    const f = Fields.of(json, path);
    return { latestVersion: f.string("latestVersion"), testFlightVersion: f.optString("testFlightVersion") };
};

export const decodeAppVersionsResponse: Decoder<AppVersionsResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return { appStoreID: f.string("appStoreID"), ios: f.req("ios", decodePlatformVersions), macos: f.req("macos", decodePlatformVersions) };
};

/** `{ "error": { "code", "message" } }`. */
export const decodeErrorEnvelope: Decoder<{ error: { code: string; message: string } }> = (json, path) => {
    const detail = Fields.of(json, path).req("error", (v, p) => {
        const f = Fields.of(v, p);
        return { code: f.string("code"), message: f.string("message") };
    });
    return { error: detail };
};

export class APIError extends Error {
    constructor(
        readonly code: string,
        message: string,
        readonly status: number,
        /** Seconds the server asked the app to wait (`Retry-After`), when it said. */
        readonly retryAfter?: number,
    ) {
        super(message);
        this.name = "APIError";
    }

    get requiresSignIn(): boolean {
        return this.status === 401;
    }

    /** The server refused the request for now. Show the message; the person decides when to try again. */
    get isRateLimited(): boolean {
        return this.status === 429;
    }

    /** The provider refused to add the webhook. The message says why; the manual setup still works. */
    get isWebhookSetupRequired(): boolean {
        return this.status === 409 && this.code === "webhook_setup_required";
    }
}
