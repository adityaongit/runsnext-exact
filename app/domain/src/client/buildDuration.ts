// BuildDuration.swift: how long a run took, or has been running.
import { BuildSummary } from "./api.ts";

export type BuildDuration =
    | { kind: "notStarted" }
    | { kind: "elapsed"; since: Date }
    | { kind: "completed"; seconds: number }
    | { kind: "unavailable" };

export const BuildDuration = {
    /** Swift's `BuildSummary.duration`. */
    of(build: BuildSummary): BuildDuration {
        if (build.startedAt === undefined) return { kind: "notStarted" };
        if (build.finishedAt !== undefined) {
            return { kind: "completed", seconds: Math.max(0, (build.finishedAt.getTime() - build.startedAt.getTime()) / 1000) };
        }
        return BuildSummary.isActive(build) ? { kind: "elapsed", since: build.startedAt } : { kind: "unavailable" };
    },

    /** `TimeInterval.formattedDuration`: "1h 2m" from an hour, otherwise "3m 7s". */
    formatted(seconds: number): string {
        const whole = Math.max(0, Math.trunc(seconds));
        return whole >= 3600
            ? `${Math.trunc(whole / 3600)}h ${Math.trunc((whole % 3600) / 60)}m`
            : `${Math.trunc(whole / 60)}m ${whole % 60}s`;
    },
};
