// SetupProgress.swift: whether an account finished onboarding. `UserDefaults` becomes any string
// key-value store; a `Map<string, string>` works, and so does a SQLite-backed one with the same methods.

export type SetupProgress = "inProgress" | "complete";

export interface KeyValueStore {
    get(key: string): string | null | undefined;
    set(key: string, value: string): unknown;
    delete(key: string): unknown;
}

/** The first iOS version's flag for an interrupted setup, migrated to the signed-in account. */
const LEGACY_KEY = "runsnext.setupInProgress";
const storageKey = (accountID: string) => `runsnext.setup.${accountID}`;

export class SetupProgressStore {
    constructor(readonly defaults: KeyValueStore) {}

    resolve(accountID: string | undefined, hasConnections: boolean, hasWatchedProjects: boolean): SetupProgress {
        if (accountID === undefined) return hasConnections && hasWatchedProjects ? "complete" : "inProgress";
        const key = storageKey(accountID);
        const stored = this.defaults.get(key);
        if (stored === "inProgress" || stored === "complete") return stored;
        const legacy = this.defaults.get(LEGACY_KEY);
        const wasInProgress = legacy === "true" || legacy === "1";
        const progress: SetupProgress = wasInProgress || !hasConnections || !hasWatchedProjects ? "inProgress" : "complete";
        this.defaults.set(key, progress);
        this.defaults.delete(LEGACY_KEY);
        return progress;
    }

    complete(accountID: string | undefined): void {
        if (accountID !== undefined) this.defaults.set(storageKey(accountID), "complete");
    }
}
