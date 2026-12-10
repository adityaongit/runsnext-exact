// RunSpan.swift: the time a branch row shows, "running 4m" while in progress, otherwise "3h ago".
// It is computed when the row renders from the `now` passed in, so nothing ticks between updates.
// DeployEnvironment.badgeIcon (SF Symbol names) is not ported.
import { BuildStatus } from "../core/buildStatus.ts";
import { BuildSummary } from "./api.ts";

export const RunSpan = {
    label(build: BuildSummary | undefined, fallback: Date, now: Date): string {
        if (build && BuildStatus.isRunning(BuildSummary.normalizedStatus(build)) && build.startedAt) {
            return `running ${RunSpan.short((now.getTime() - build.startedAt.getTime()) / 1000)}`;
        }
        const date = build ? build.finishedAt ?? build.updatedAt : fallback;
        const elapsed = (now.getTime() - date.getTime()) / 1000;
        return elapsed < 60 ? "just now" : `${RunSpan.short(elapsed)} ago`;
    },

    /** "45s", "4m", "3h", "2d", from seconds. */
    short(interval: number): string {
        const seconds = Math.max(0, Math.trunc(interval));
        if (seconds < 60) return `${seconds}s`;
        if (seconds < 3600) return `${Math.trunc(seconds / 60)}m`;
        if (seconds < 86_400) return `${Math.trunc(seconds / 3600)}h`;
        return `${Math.trunc(seconds / 86_400)}d`;
    },
};
