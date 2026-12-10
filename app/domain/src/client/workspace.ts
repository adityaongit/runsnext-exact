// Workspace.swift and WatchlistPolicy.swift: the workspace and monitoring wire types, their decoders,
// and the monitoring screen's states.
import {
    NotificationPreferences,
    decodeConnection,
    decodeNotificationPreferences,
    decodeProjectSummary,
    decodeRepositoriesResponse,
    readMonitoringMode,
    type Connection,
    type MonitoringMode,
    type ProjectSummary,
    type RepositoriesResponse,
} from "./api.ts";
import { MonitoringMode as MonitoringModeOps } from "./api.ts";
import { RunCopy } from "./runCopy.ts";
import { Fields, readArray, readBool, readOneOf, readString, type Decoder } from "../json.ts";

export type HookKind = "provider" | "circleci-signal";
const readHookKind = readOneOf<HookKind>(["provider", "circleci-signal"]);

/** Unknown outcomes read as `error`, as in Swift. */
export type WebhookSwitchOutcome = "switched" | "pending" | "setup_required" | "error";

export interface WorkspaceResponse {
    connections: Connection[];
    projects: ProjectSummary[];
    preferences: NotificationPreferences;
    watchLimit: number;
    repositories: RepositoriesResponse;
    armedBuildIds?: string[];
}

export const decodeWorkspaceResponse: Decoder<WorkspaceResponse> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        connections: f.req("connections", readArray(decodeConnection)),
        projects: f.req("projects", readArray(decodeProjectSummary)),
        preferences: f.req("preferences", decodeNotificationPreferences),
        watchLimit: f.int("watchLimit"),
        repositories: f.req("repositories", decodeRepositoriesResponse),
        armedBuildIds: f.opt("armedBuildIds", readArray(readString)),
    };
};

/** What `GET /v1/workspace` with `If-None-Match` returned. */
export type WorkspaceRead = { kind: "unchanged" } | { kind: "updated"; workspace: WorkspaceResponse; etag?: string };

/** The saved workspace. Store `JSON.stringify(snapshot)`; dates serialize as ISO 8601 and read back here. */
export interface CachedWorkspaceSnapshot {
    workspace: WorkspaceResponse;
    etag?: string;
}

export const CachedWorkspaceSnapshot = { key: "workspace-v2" };

export const decodeCachedWorkspaceSnapshot: Decoder<CachedWorkspaceSnapshot> = (json, path) => {
    const f = Fields.of(json, path);
    return { workspace: f.req("workspace", decodeWorkspaceResponse), etag: f.optString("etag") };
};

/** A project's subscription to a webhook source. One source serves everyone watching the same remote
 *  project, so the id, and the delivery URL made from it, can be a teammate's. */
export interface ProjectHook {
    id: string;
    kind: HookKind;
    configured: boolean;
    verified: boolean;
    lastDeliveryAt?: Date;
    /** Optional, so servers that predate shared sources still decode. */
    automatic?: boolean;
    pending?: boolean;
    shared?: boolean;
    setupError?: string;
}

export interface ProjectMonitoring {
    mode: MonitoringMode;
    hooks: ProjectHook[];
    /** Webhooks were asked for and polling continues until the first verified delivery.
     *  Servers that predate shared webhook sources leave it out. */
    pending?: boolean;
}

export interface HookConfiguration {
    id: string;
    kind: HookKind;
    secret?: string;
    lastDeliveryAt?: Date;
    /** The source was already set up, so the server keeps its signing key to itself. */
    shared?: boolean;
}

export interface WebhookSwitchResult {
    projectId: string;
    outcome: WebhookSwitchOutcome;
    message?: string;
}

export const decodeProjectHook: Decoder<ProjectHook> = (json, path) => {
    const f = Fields.of(json, path);
    return {
        id: f.string("id"),
        kind: f.req("kind", readHookKind),
        configured: f.bool("configured"),
        verified: f.bool("verified"),
        lastDeliveryAt: f.optDate("lastDeliveryAt"),
        automatic: f.optBool("automatic"),
        pending: f.optBool("pending"),
        shared: f.optBool("shared"),
        setupError: f.optString("setupError"),
    };
};

export const decodeProjectMonitoring: Decoder<ProjectMonitoring> = (json, path) => {
    const f = Fields.of(json, path);
    return { mode: f.req("mode", readMonitoringMode), hooks: f.req("hooks", readArray(decodeProjectHook)), pending: f.opt("pending", readBool) };
};

export const decodeHookConfiguration: Decoder<HookConfiguration> = (json, path) => {
    const f = Fields.of(json, path);
    return { id: f.string("id"), kind: f.req("kind", readHookKind), secret: f.optString("secret"), lastDeliveryAt: f.optDate("lastDeliveryAt"), shared: f.optBool("shared") };
};

const OUTCOMES: readonly string[] = ["switched", "pending", "setup_required", "error"];

export const decodeWebhookSwitchResult: Decoder<WebhookSwitchResult> = (json, path) => {
    const f = Fields.of(json, path);
    const outcome = f.string("outcome");
    return {
        projectId: f.string("projectId"),
        outcome: OUTCOMES.includes(outcome) ? (outcome as WebhookSwitchOutcome) : "error",
        message: f.optString("message"),
    };
};

export const WatchlistPolicy = { defaultLimit: 10 };

export const WorkspaceResponse = {
    armedBuildIDSet: (w: WorkspaceResponse) => new Set(w.armedBuildIds ?? []),
    productionBranches: (w: WorkspaceResponse) => NotificationPreferences.effectiveProductionBranches(w.preferences),
    /** Whether the server stores production branches. Older servers leave them out and reject them. */
    supportsProductionBranches: (w: WorkspaceResponse) => w.preferences.productionBranches !== undefined,
    replacingPreferences: (w: WorkspaceResponse, preferences: NotificationPreferences): WorkspaceResponse => ({ ...w, preferences }),
    replacingProjects: (w: WorkspaceResponse, projects: ProjectSummary[]): WorkspaceResponse => ({ ...w, projects }),
    /** The signed-in person's logins, lowercased. See `viewerLogins`. */
    viewerLogins: (w: WorkspaceResponse) => viewerLogins(w.connections),
};

/** A CircleCI connection's label is the login CircleCI returned for its token, the same value the server
 *  matches for "My builds only". CircleCI and Vercel both report GitHub logins, so one set covers both. */
export const viewerLogins = (connections: readonly Connection[]): Set<string> =>
    new Set(connections.filter((c) => c.provider === "circleci").map((c) => c.label.toLowerCase()));

const providerHook = (m: ProjectMonitoring) => m.hooks.find((hook) => hook.kind === "provider");
const isPending = (m: ProjectMonitoring) => m.mode !== "webhook" && (m.pending ?? providerHook(m)?.pending ?? false);
/** Whether the server can add the provider webhook itself. Older servers only offer the manual setup. */
const supportsAutomaticSetup = (m: ProjectMonitoring) => m.pending !== undefined;

export const ProjectMonitoring = {
    providerHook,
    isPending,
    supportsAutomaticSetup,

    /** "Use webhooks" is offered until the project is on webhooks or waiting for its first delivery.
     *  Older servers switch only after a verified delivery. */
    canRequestWebhooks: (m: ProjectMonitoring) =>
        m.mode !== "webhook" && !isPending(m) && (supportsAutomaticSetup(m) || providerHook(m)?.verified === true),

    /** The delivery URL and signing key are for setting the webhook up by hand: after the provider refused,
     *  on an older server, or when the webhook was set up by hand before. */
    showsManualSetup(m: ProjectMonitoring, state: MonitoringState): boolean {
        if (!supportsAutomaticSetup(m)) return true;
        if (state.kind === "setupRequired") return true;
        const hook = providerHook(m);
        return hook ? !(hook.automatic ?? false) : false;
    },
};

export const ProjectHook = {
    isAutomatic: (h: ProjectHook) => h.automatic ?? false,
    isShared: (h: ProjectHook) => h.shared ?? false,
    /** How the webhook was set up, only when the server says so. */
    setupMethod: (h: ProjectHook): string | undefined =>
        !h.configured || h.automatic === undefined ? undefined : h.automatic ? RunCopy.setUpAutomatically : RunCopy.setUpByHand,
    /** The server replaces a hand-made signing key only before the first verified delivery. Older servers
     *  replace it at any time. */
    canReplaceSecret: (h: ProjectHook) => (h.automatic === undefined ? true : !h.automatic && !h.verified),
};

export const HookConfiguration = {
    /** No signing key came back because the webhook was set up before, perhaps by a teammate. */
    secretWithheld: (c: HookConfiguration) => c.secret === undefined && c.shared === true,
};

/** What asking for webhooks led to. A refusal from the provider is an answer, not a failure. */
export type WebhookRequest = { kind: "updated"; monitoring: ProjectMonitoring } | { kind: "setupRequired"; message: string };

/** What one project's monitoring screen shows. */
export type MonitoringState =
    | { kind: "webhooks" }
    | { kind: "pending" }
    | { kind: "setupRequired"; message: string }
    | { kind: "polling"; mode: MonitoringMode };

export const MonitoringState = {
    resolve(status: ProjectMonitoring, setupMessage?: string): MonitoringState {
        if (status.mode === "webhook") return { kind: "webhooks" };
        if (isPending(status)) return { kind: "pending" };
        if (setupMessage !== undefined) return { kind: "setupRequired", message: setupMessage };
        const hook = providerHook(status);
        if (hook && !hook.configured && hook.setupError !== undefined) return { kind: "setupRequired", message: hook.setupError };
        return { kind: "polling", mode: status.mode };
    },

    /** The line under the mode: why polling continues, or why the webhook needs setting up by hand. */
    detail(state: MonitoringState): string | undefined {
        if (state.kind === "pending") return RunCopy.waitingForFirstDelivery;
        if (state.kind === "setupRequired") return state.message;
        return undefined;
    },
};

export const WebhookSwitchResult = {
    /** The line under the project's name, in the words the monitoring screen uses. */
    detail(r: WebhookSwitchResult): string {
        switch (r.outcome) {
            case "switched": return MonitoringModeOps.title("webhook");
            case "pending": return RunCopy.waitingForFirstDelivery;
            case "setup_required": return r.message ?? RunCopy.setUpByHand;
            case "error": return r.message ?? RunCopy.notSwitched;
        }
    },
};
