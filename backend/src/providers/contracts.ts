import type { Provider, ProviderBuild } from '../types.js';

export interface ProviderAccess { provider: Provider; token: string; scopeId?: string | null }
export interface RemoteProject { remoteId: string; name: string; repository?: string; metadata: Record<string, string> }
export interface ProviderProject extends RemoteProject { id: string }
export type ProviderCommand =
    | { kind: 'deploy'; branch: string; environment?: string }
    | { kind: 'approve'; workflowId: string; approvalRequestId: string }
    | { kind: 'cancel' | 'retry'; workflowId: string };
export interface ProviderClient {
    validate(provider: Provider, token: string, scope?: string | null): Promise<string>;
    projects(access: ProviderAccess): Promise<RemoteProject[]>;
    builds(project: ProviderProject, access: ProviderAccess): Promise<ProviderBuild[]>;
    detail(remoteId: string, project: ProviderProject, access: ProviderAccess): Promise<ProviderBuild>;
    webhookDetail?(remoteId: string, project: ProviderProject, access: ProviderAccess): Promise<ProviderBuild>;
    action(command: ProviderCommand, project: ProviderProject, access: ProviderAccess): Promise<unknown>;
}

// CircleCI accepts github/ and gh/ (bitbucket/ and bb/) for one project, and matches those slugs without case.
export function normalizeCircleSlug(value: string) {
    const slug = value.replace(/^github\//i, 'gh/').replace(/^bitbucket\//i, 'bb/');
    return /^(gh|bb)\//i.test(slug) ? slug.toLowerCase() : slug;
}

export function circleProjectMatches(actual: unknown, expected: string) {
    return typeof actual === 'string' && normalizeCircleSlug(actual) === normalizeCircleSlug(expected);
}
