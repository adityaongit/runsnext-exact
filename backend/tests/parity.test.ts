import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { authenticate, login } from '../src/auth.js';
import { sealProviderCredential } from '../src/connections.js';
import { migrations } from '../src/migrations.js';
import { pollProject } from '../src/monitor.js';
import { HTTPProviders } from '../src/providers.js';
import type { ProviderClient, ProviderCommand, ProviderProject, RemoteProject } from '../src/providers/contracts.js';
import { one, type Database } from '../src/storage.js';
import type { ProviderBuild } from '../src/types.js';
import { parseHookEvent } from '../src/webhook-payload.js';

let pg: PGlite;
let db: Database;

beforeAll(async () => {
    process.env.CREDENTIAL_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');
    process.env.SESSION_SIGNING_KEY = Buffer.alloc(32, 9).toString('base64');
    pg = new PGlite();
    for (const migration of await migrations()) await pg.exec(migration.sql);
    db = {
        query: (sql, values) => pg.query(sql, values),
        transaction: body => pg.transaction(tx => body({ query: (sql, values) => tx.query(sql, values) })),
    };
});
afterAll(async () => pg.close());

async function createAccount() {
    const token = (await login(db, randomUUID(), { subject: randomUUID(), expiresAt: new Date(Date.now() + 600000) }, 'apple-refresh')).accessToken;
    return { id: await authenticate(db, token), token };
}

async function seedProject(accountId: string, opts: { provider?: 'circleci' | 'vercel'; label?: string; followMode?: 'all' | 'mine' } = {}) {
    const connectionId = randomUUID();
    const projectId = randomUUID();
    const provider = opts.provider ?? 'circleci';
    await db.query('INSERT INTO connections(id,account_id,provider,label,credential) VALUES($1,$2,$3,$4,$5)',
        [connectionId, accountId, provider, opts.label ?? 'octocat', sealProviderCredential('secret-token', accountId, connectionId)]);
    await db.query(`INSERT INTO projects(id,connection_id,remote_id,name,repository,watched,follow_mode,baseline_at,monitoring_mode)
        VALUES($1,$2,$3,$4,$5,true,$6,now()-interval '1 hour','legacy')`,
        [projectId, connectionId, `github/org/${projectId.slice(0, 8)}`, 'api', 'https://github.com/org/api', opts.followMode ?? 'all']);
    await db.query("INSERT INTO devices(id,account_id,token,environment) VALUES($1,$2,$3,'sandbox')",
        ['mac-1', accountId, randomUUID().replace(/-/g, '') + randomUUID().replace(/-/g, '')]);
    return { connectionId, projectId };
}

describe('parity features: metadata, follow mode, and auto-approve', () => {
    it('extracts rich CircleCI and Vercel metadata from API responses and webhooks', async () => {
        const fakeFetch = vi.fn(async (url: string | URL) => {
            const href = String(url);
            if (href.includes('/api/v2/workflow/wf-1/job')) {
                return new Response(JSON.stringify({ items: [{ id: 'job-1', name: 'approve-devnet', type: 'approval', status: 'on_hold', approval_request_id: 'req-1' }] }));
            }
            if (href.includes('/api/v2/workflow/wf-1')) {
                return new Response(JSON.stringify({ id: 'wf-1', name: 'devnet-manual-deploy', status: 'on_hold', pipeline_id: 'pipe-1', pipeline_number: 88, created_at: '2026-10-16T08:00:00Z' }));
            }
            if (href.includes('/api/v2/pipeline/pipe-1')) {
                return new Response(JSON.stringify({
                    id: 'pipe-1', number: 88,
                    trigger: { actor: { login: 'octocat' } },
                    vcs: {
                        branch: 'feat/payments', revision: 'abc1234',
                        commit: { subject: 'Fix retry backoff\nExtra details' },
                        pull_request_url: 'https://github.com/org/api/pull/412',
                    },
                }));
            }
            if (href.includes('/v13/deployments/dpl-1')) {
                return new Response(JSON.stringify({
                    uid: 'dpl-1', readyState: 'READY', target: 'preview', url: 'api-xyz.vercel.app',
                    createdAt: 1792137600000, ready: 1792137660000,
                    meta: {
                        githubCommitRef: 'feat/payments', githubCommitSha: 'abc1234',
                        githubCommitAuthorLogin: 'octocat', githubCommitMessage: 'Fix retry backoff\nLine 2',
                        githubPrId: '412', branchAlias: 'api-git-feat-payments.vercel.app',
                    },
                }));
            }
            return new Response('{}', { status: 404 });
        }) as unknown as typeof fetch;

        const http = new HTTPProviders(fakeFetch);
        const circleProject: ProviderProject = { id: 'p-1', remoteId: 'github/org/api', name: 'api', metadata: { slug: 'gh/org/api' } };
        const circleBuild = await http.detail('wf-1', circleProject, { provider: 'circleci', token: 'tok' });
        expect(circleBuild.workflowName).toBe('devnet-manual-deploy');
        expect(circleBuild.buildNumber).toBe(88);
        expect(circleBuild.commitMessage).toBe('Fix retry backoff');
        expect(circleBuild.pullRequestNumber).toBe(412);
        expect(circleBuild.pullRequestUrl).toBe('https://github.com/org/api/pull/412');
        expect(circleBuild.environment).toBe('devnet');
        expect(circleBuild.status).toBe('approval');

        const vercelProject: ProviderProject = { id: 'p-2', remoteId: 'prj_1', name: 'web', metadata: {} };
        const vercelBuild = await http.detail('dpl-1', vercelProject, { provider: 'vercel', token: 'tok' });
        expect(vercelBuild.commitMessage).toBe('Fix retry backoff');
        expect(vercelBuild.pullRequestNumber).toBe(412);
        expect(vercelBuild.previewUrl).toBe('https://api-git-feat-payments.vercel.app/');

        const vercelHook = parseHookEvent(Buffer.from(JSON.stringify({
            id: 'evt-1', type: 'deployment.succeeded', createdAt: '2026-10-16T08:05:00Z',
            payload: {
                project: { id: 'prj_1' },
                deployment: {
                    id: 'dpl-1', target: 'preview',
                    meta: { githubCommitRef: 'feat/payments', githubCommitMessage: 'Ship preview\nMore', githubPrId: '412', branchAlias: 'preview-branch.vercel.app' },
                },
            },
        })), { id: 'p-2', remote_id: 'prj_1', name: 'web', metadata: {} }, 'vercel', 'provider');
        expect(vercelHook && 'build' in vercelHook ? vercelHook.build.previewUrl : undefined).toBe('https://preview-branch.vercel.app/');
        expect(vercelHook && 'build' in vercelHook ? vercelHook.build.commitMessage : undefined).toBe('Ship preview');
    });

    it('updates project followMode via /v1/projects/:id/watch, bumps workspace ETag, and filters alerts in mine mode', async () => {
        const owner = await createAccount();
        const { projectId } = await seedProject(owner.id, { label: 'octocat', followMode: 'all' });
        let buildsToReturn: ProviderBuild[] = [];
        const providers: ProviderClient = {
            validate: async () => 'octocat', projects: async (): Promise<RemoteProject[]> => [],
            builds: async () => buildsToReturn, detail: vi.fn(), action: vi.fn(),
        };
        const { createApp } = await import('../src/app.js');
        const app = createApp({ db, providers });

        const firstWorkspace = await app.request('/v1/workspace', { headers: { Authorization: `Bearer ${owner.token}` } });
        const firstTag = firstWorkspace.headers.get('ETag')!;
        const firstBody = await firstWorkspace.json();
        expect(firstBody.projects[0].followMode).toBe('all');

        const updated = await app.request(`/v1/projects/${projectId}/watch`, {
            method: 'PUT',
            headers: { Authorization: `Bearer ${owner.token}`, 'Content-Type': 'application/json' },
            body: JSON.stringify({ followMode: 'mine' }),
        });
        expect(updated.status).toBe(200);
        expect((await updated.json()).followMode).toBe('mine');

        const secondWorkspace = await app.request('/v1/workspace', {
            headers: { Authorization: `Bearer ${owner.token}`, 'If-None-Match': firstTag },
        });
        expect(secondWorkspace.status).toBe(200);
        expect((await secondWorkspace.json()).projects[0].followMode).toBe('mine');

        const now = new Date().toISOString();
        buildsToReturn = [
            { remoteId: 'wf-other', projectId, provider: 'circleci', projectName: 'api', branch: 'other-branch', status: 'failed', author: 'teammate', startedAt: now, finishedAt: now, updatedAt: now, jobs: [], availableActions: ['retry'] },
            { remoteId: 'wf-mine', projectId, provider: 'circleci', projectName: 'api', branch: 'my-branch', status: 'failed', author: 'Octocat', startedAt: now, finishedAt: now, updatedAt: now, jobs: [], availableActions: ['retry'] },
        ];
        const pushes = await pollProject(db, providers, projectId);
        expect(pushes).toHaveLength(1);
        const outboxRow = await one<{ payload: { aps: { alert: { body: string } } } }>(db, 'SELECT payload FROM outbox WHERE id=$1', [pushes[0]]);
        expect(outboxRow?.payload.aps.alert.body).toBe('my-branch');
    });

    it('arms auto-approve, automatically approves pending gates once, exposes armedBuildIds, and disarms on completion', async () => {
        const owner = await createAccount();
        const { projectId } = await seedProject(owner.id, { label: 'octocat' });
        const now = new Date().toISOString();
        let currentBuild: ProviderBuild = {
            remoteId: 'wf-auto', projectId, provider: 'circleci', projectName: 'api', branch: 'feat/auto',
            status: 'running', workflowName: 'build-and-deploy', author: 'octocat',
            startedAt: now, updatedAt: now, jobs: [{ id: 'j1', name: 'test', status: 'running' }], availableActions: ['cancel'],
        };
        const approvedCalls: ProviderCommand[] = [];
        const providers: ProviderClient = {
            validate: async () => 'octocat', projects: async (): Promise<RemoteProject[]> => [],
            builds: async () => [currentBuild],
            detail: async () => currentBuild,
            action: async (command) => { approvedCalls.push(command); return {}; },
        };
        const { createApp } = await import('../src/app.js');
        const app = createApp({ db, providers });

        await pollProject(db, providers, projectId);
        const stored = await one<{ id: string }>(db, "SELECT id FROM builds WHERE project_id=$1 AND remote_id='wf-auto'", [projectId]);
        const buildId = stored!.id;

        const beforeTag = (await app.request('/v1/workspace', { headers: { Authorization: `Bearer ${owner.token}` } })).headers.get('ETag')!;
        const armRes = await app.request(`/v1/builds/${buildId}/auto-approve`, {
            method: 'POST', headers: { Authorization: `Bearer ${owner.token}` },
        });
        expect(armRes.status).toBe(200);
        expect(await armRes.json()).toEqual({ buildId, armed: true });

        const afterArmWorkspace = await app.request('/v1/workspace', {
            headers: { Authorization: `Bearer ${owner.token}`, 'If-None-Match': beforeTag },
        });
        expect(afterArmWorkspace.status).toBe(200);
        expect((await afterArmWorkspace.json()).armedBuildIds).toEqual([buildId]);

        const detailRes = await app.request(`/v1/builds/${buildId}`, { headers: { Authorization: `Bearer ${owner.token}` } });
        expect((await detailRes.json()).autoApproveArmed).toBe(true);

        // Next poll hits an approval gate: backend auto-approves it once.
        currentBuild = {
            ...currentBuild, status: 'approval',
            jobs: [
                { id: 'j1', name: 'test', status: 'success' },
                { id: 'j2', name: 'approve-deploy', status: 'approval', approvalRequestId: 'gate-99' },
            ],
            availableActions: ['approve', 'cancel'],
        };
        await pollProject(db, providers, projectId);
        expect(approvedCalls).toEqual([{ kind: 'approve', workflowId: 'wf-auto', approvalRequestId: 'gate-99' }]);

        // Polling again while CircleCI still reports on_hold does NOT approve the same gate twice.
        await pollProject(db, providers, projectId);
        expect(approvedCalls).toHaveLength(1);

        // Reaching terminal state automatically disarms auto-approve.
        currentBuild = {
            ...currentBuild, status: 'success', finishedAt: new Date().toISOString(),
            jobs: [
                { id: 'j1', name: 'test', status: 'success' },
                { id: 'j2', name: 'approve-deploy', status: 'success', approvalRequestId: 'gate-99' },
            ],
            availableActions: ['retry'],
        };
        await pollProject(db, providers, projectId);
        const finalWorkspace = await (await app.request('/v1/workspace', { headers: { Authorization: `Bearer ${owner.token}` } })).json();
        expect(finalWorkspace.armedBuildIds).toEqual([]);
    });
});
