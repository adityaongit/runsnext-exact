export type Provider = 'circleci' | 'vercel';
export type Status = 'queued' | 'running' | 'success' | 'failed' | 'approval' | 'canceled' | 'unknown';
export interface Job { id: string; name: string; status: Status; approvalRequestId?: string }
export interface Build {
    id: string; projectId: string; provider: Provider; projectName: string; branch: string;
    status: Status; commit?: string; author?: string; startedAt?: string; finishedAt?: string;
    updatedAt: string; url?: string; environment?: string; jobs: Job[]; availableActions: string[];
}
export interface ProviderBuild extends Omit<Build, 'id'> { remoteId: string; metadata?: Record<string, unknown> }
export interface Connection {
    id: string; account_id: string; provider: Provider; label: string;
    credential: string; scope_id: string | null; needs_reconnect: boolean;
}
export interface Project {
    id: string; connection_id: string; remote_id: string; name: string; repository: string | null;
    metadata: Record<string, string>; watched: boolean; baseline_at: Date | null;
    last_polled_at: Date | null; failure_count: number;
}
export interface StoredBuild { id: string; project_id: string; remote_id: string; status: Status; data: Build; observed_at: Date }
export interface Preferences { success: boolean; failure: boolean; approval: boolean; started: boolean }
export const terminal = (status: Status) => ['success', 'failed', 'canceled'].includes(status);
export class ApiError extends Error {
    constructor(public status: number, public code: string, message: string) { super(message); }
}
export class ProviderError extends Error {
    constructor(public status: number, public retryAfter = 60) { super(`Provider request failed (${status})`); }
}
