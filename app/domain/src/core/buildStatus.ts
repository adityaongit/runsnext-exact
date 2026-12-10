// BuildStatus.swift. The union holds Swift's raw values (`on_hold`, not `onHold`).

export type BuildStatus =
    | "success" | "fixed" | "failed" | "timedout" | "infrastructure_fail" | "canceled" | "running"
    | "not_run" | "not_running" | "queued" | "scheduled" | "retried" | "no_tests" | "on_hold" | "unknown";

const DISPLAY_NAMES: Record<BuildStatus, string> = {
    success: "Success",
    fixed: "Fixed",
    failed: "Failed",
    timedout: "Timed Out",
    infrastructure_fail: "Infra Fail",
    canceled: "Canceled",
    running: "Running",
    not_run: "Not Run",
    not_running: "Pending",
    queued: "Queued",
    scheduled: "Scheduled",
    retried: "Retried",
    no_tests: "No Tests",
    on_hold: "On Hold",
    unknown: "Unknown",
};

const rawValue = (value: string): BuildStatus | undefined =>
    Object.prototype.hasOwnProperty.call(DISPLAY_NAMES, value) ? (value as BuildStatus) : undefined;

const normalize = (value: string | null | undefined): string => {
    const lowered = (value ?? "").toLowerCase().replace(/cancelled/g, "canceled");
    return lowered === "approval" ? "on_hold" : lowered;
};

export const BuildStatus = {
    /** `BuildStatus(from:)`. */
    from(status: string | null | undefined): BuildStatus {
        return rawValue(normalize(status)) ?? "unknown";
    },

    /** `BuildStatus(status:outcome:lifecycle:)`: a cancel or a known outcome wins over a stale status. */
    of(status: string | null | undefined, outcome: string | null | undefined, lifecycle: string | null | undefined): BuildStatus {
        const normalizedOutcome = normalize(outcome);
        if (normalizedOutcome === "canceled" || normalize(lifecycle) === "canceled") return "canceled";
        const outcomeStatus = rawValue(normalizedOutcome);
        if (outcomeStatus && outcomeStatus !== "unknown") return outcomeStatus;
        return rawValue(normalize(status)) ?? "unknown";
    },

    isSuccess: (s: BuildStatus) => s === "success" || s === "fixed",
    isFailure: (s: BuildStatus) => s === "failed" || s === "timedout" || s === "infrastructure_fail",
    isRunning: (s: BuildStatus) => s === "running" || s === "queued" || s === "scheduled" || s === "not_running",
    isPending: (s: BuildStatus) => s === "on_hold",
    isTerminal: (s: BuildStatus) =>
        ["success", "fixed", "failed", "timedout", "infrastructure_fail", "canceled", "retried", "no_tests"].includes(s),

    displayName: (s: BuildStatus) => DISPLAY_NAMES[s],

    color(s: BuildStatus): "green" | "red" | "gray" | "yellow" | "orange" {
        if (BuildStatus.isSuccess(s)) return "green";
        if (BuildStatus.isFailure(s)) return "red";
        if (BuildStatus.isRunning(s)) return "yellow";
        if (s === "on_hold") return "orange";
        return "gray";
    },

    /** The precedence every card and row uses: approval, then active, failed, succeeded, canceled. */
    aggregate(statuses: readonly BuildStatus[]): BuildStatus {
        if (statuses.some(BuildStatus.isPending)) return "on_hold";
        if (statuses.some(BuildStatus.isRunning)) return "running";
        if (statuses.some(BuildStatus.isFailure)) return "failed";
        if (statuses.some(BuildStatus.isSuccess)) return "success";
        if (statuses.includes("canceled")) return "canceled";
        return "unknown";
    },
};
