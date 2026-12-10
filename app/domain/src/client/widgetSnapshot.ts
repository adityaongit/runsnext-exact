// WidgetSnapshot.swift: what the home-screen widget draws, projected from the repositories response.
import type { RepositoriesResponse } from "./api.ts";
import { DISTANT_PAST } from "./parity.ts";

export interface WidgetBuild {
    id: string;
    repositoryID: string;
    projectName: string;
    branch: string;
    status: string;
}

export interface WidgetSnapshot {
    updatedAt: Date;
    builds: WidgetBuild[];
    credentialFingerprint?: string;
}

export const WidgetSnapshot = {
    empty: { updatedAt: DISTANT_PAST, builds: [] } as WidgetSnapshot,

    fromRepositories: (repositories: RepositoriesResponse, credentialFingerprint?: string): WidgetSnapshot => ({
        updatedAt: repositories.updatedAt,
        builds: repositories.items.flatMap((repository) =>
            repository.builds.map((build) => ({ id: build.id, repositoryID: repository.id, projectName: build.projectName, branch: build.branch, status: build.status }))),
        credentialFingerprint,
    }),
};
