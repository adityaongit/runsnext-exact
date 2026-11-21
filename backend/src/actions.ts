import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import type { Database, Query } from './storage.js';
import { one } from './storage.js';
import { hash } from './crypto.js';
import { Connections, providerProject, type OwnedBuild, type OwnedProject } from './connections.js';
import type { ProviderAccess, ProviderClient, ProviderCommand } from './providers/contracts.js';
import { ApiError, ProviderError, type Build, type WorkflowAction } from './types.js';

export interface ActionResult { id: string; status: string }
interface StoredAction extends ActionResult { request_hash: string }
interface WorkflowRequest { action: WorkflowAction; approvalRequestId?: string }
interface PipelineRequest { branch: string; environment?: string }
type ActionIntent =
    | { kind: 'deploy'; owned: OwnedProject; input: PipelineRequest }
    | { kind: WorkflowAction; owned: OwnedBuild; input: { approvalRequestId?: string } };

export class Actions {
    constructor(private db: Database, private connections: Connections, private providers: ProviderClient) {}

    async workflow(accountId: string, buildId: string, input: WorkflowRequest, key: string) {
        const owned = await this.connections.ownedBuild(accountId, buildId);
        return this.execute(accountId, key, { kind: input.action, owned, input: input.approvalRequestId ? { approvalRequestId: input.approvalRequestId } : {} });
    }

    async pipeline(accountId: string, projectId: string, input: PipelineRequest, key: string) {
        const owned = await this.connections.ownedProject(accountId, projectId);
        return this.execute(accountId, key, { kind: 'deploy', owned, input: { branch: input.branch, ...(input.environment ? { environment: input.environment } : {}) } });
    }

    private async execute(accountId: string, key: string, intent: ActionIntent): Promise<{ result: ActionResult; accepted: boolean }> {
        z.string().min(8).max(128).parse(key);
        const { kind, input } = intent;
        const { project, connection } = intent.owned;
        const buildId = intent.kind === 'deploy' ? undefined : intent.owned.build.id;
        const requestHash = hash(JSON.stringify({ kind, projectId: project.id, buildId, input }));
        const existing = await this.find(accountId, key);
        if (existing) return { result: this.repeated(existing, requestHash), accepted: false };

        const command = await this.connections.request(connection, access => this.prepare(intent, access));
        const actionId = randomUUID();
        const inserted = await this.db.query(`INSERT INTO actions(id,account_id,project_id,build_id,idempotency_key,request_hash,kind,request) VALUES($1,$2,$3,$4,$5,$6,$7,$8)
            ON CONFLICT(account_id,idempotency_key) DO NOTHING RETURNING id`, [actionId, accountId, project.id, buildId ?? null, key, requestHash, kind, JSON.stringify(input)]);
        if (!inserted.rows.length) {
            return { result: this.repeated((await this.find(accountId, key))!, requestHash), accepted: false };
        }
        try {
            const result = await this.connections.request(connection, access => this.providers.action(command, providerProject(project), access));
            await this.db.query("UPDATE actions SET status='succeeded',provider_response=$2 WHERE id=$1", [actionId, JSON.stringify(result)]);
            await this.db.query('UPDATE projects SET next_poll_at=now() WHERE id=$1', [project.id]);
            return { result: { id: actionId, status: 'succeeded' }, accepted: true };
        } catch (error) {
            const certain = error instanceof ProviderError && error.status >= 400 && error.status < 500;
            const status = certain ? 'failed' : 'uncertain';
            await this.db.query('UPDATE actions SET status=$2,error=$3 WHERE id=$1', [actionId, status, certain ? 'Provider rejected the action.' : 'Provider outcome is unknown; check the provider before trying again.']);
            return { result: { id: actionId, status }, accepted: true };
        }
    }

    private async prepare(intent: ActionIntent, access: ProviderAccess): Promise<ProviderCommand> {
        const { project, connection } = intent.owned;
        if (intent.kind === 'deploy') {
            if (connection.provider !== 'circleci') throw new ApiError(422, 'unsupported_action', 'Branch deployment is available for CircleCI projects.');
            const accessible = await this.providers.projects(access);
            if (!accessible.some(candidate => candidate.remoteId === project.remote_id)) throw new ApiError(403, 'provider_permission', 'This project is no longer available to your provider account.');
            return { kind: 'deploy', ...intent.input };
        }
        const workflowId = intent.owned.build.remote_id;
        const fresh = await this.providers.detail(workflowId, providerProject(project), access);
        if (!fresh.availableActions.includes(intent.kind)) throw new ApiError(409, 'action_unavailable', 'This action is no longer available. Refresh the build.');
        if (intent.kind === 'approve') {
            const approvalRequestId = intent.input.approvalRequestId;
            if (!approvalRequestId || !fresh.jobs.some(job => job.status === 'approval' && job.approvalRequestId === approvalRequestId)) throw new ApiError(409, 'approval_unavailable', 'This approval is no longer pending.');
            return { kind: 'approve', workflowId, approvalRequestId };
        }
        return { kind: intent.kind, workflowId };
    }

    private find(accountId: string, key: string) {
        return one<StoredAction>(this.db, `SELECT id,request_hash,
            CASE WHEN status='pending' AND created_at<now()-interval '5 minutes' THEN 'uncertain' ELSE status END AS status
            FROM actions WHERE account_id=$1 AND idempotency_key=$2`, [accountId, key]);
    }

    private repeated(action: StoredAction, requestHash: string): ActionResult {
        if (action.request_hash !== requestHash) throw new ApiError(409, 'idempotency_conflict', 'This request key was already used for another action.');
        return { id: action.id, status: action.status };
    }
}

export async function reconcileActions(tx: Query, build: Build) {
    // A retry or deployment has no reliable provider-side idempotency lookup.
    await tx.query(`UPDATE actions SET status='succeeded',error=NULL WHERE build_id=$1 AND status IN ('pending','uncertain') AND
        ((kind='cancel' AND $2='canceled') OR (kind='approve' AND request->>'approvalRequestId'=ANY($3::text[])))`,
        [build.id, build.status, build.jobs.filter(job => job.status === 'success' && job.approvalRequestId).map(job => job.approvalRequestId)]);
}

export async function expireInterruptedActions(db: Query) {
    await db.query("UPDATE actions SET status='uncertain',error='Worker interrupted; verify the provider outcome before retrying.' WHERE status='pending' AND created_at<now()-interval '5 minutes'");
}
