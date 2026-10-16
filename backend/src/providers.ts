import type { Build, Connection, Job, Project, Provider, ProviderBuild, Status } from './types.js';
import { ApiError, ProviderError, terminal } from './types.js';

export interface RemoteProject { remoteId: string; name: string; repository?: string; metadata: Record<string, string> }
export interface ProviderClient {
    validate(provider: Provider, token: string, scope?: string | null): Promise<string>;
    projects(connection: Connection, token: string): Promise<RemoteProject[]>;
    builds(project: Project, connection: Connection, token: string): Promise<ProviderBuild[]>;
    detail(build: { remote_id: string; data: Build }, project: Project, connection: Connection, token: string): Promise<ProviderBuild>;
    action(action: string, project: Project, connection: Connection, token: string, buildId?: string, input?: Record<string, string>): Promise<unknown>;
}
type Json = Record<string, any>;
export function normalizeStatus(value: string): Status {
    switch (value?.toLowerCase()) {
        case 'blocked': case 'queued': case 'not_run': case 'not_running': case 'on_hold': case 'created': return 'queued';
        case 'running': case 'building': case 'initializing': return 'running';
        case 'success': case 'ready': case 'fixed': return 'success';
        case 'failed': case 'error': case 'errored': case 'timedout': case 'infrastructure_fail': return 'failed';
        case 'on-hold': case 'approval': return 'approval';
        case 'canceled': case 'cancelled': case 'not_run_cancelled': return 'canceled';
        default: return 'unknown';
    }
}
export function circleJobs(data: Json[]): Job[] {
    return data.map(job => ({ id: job.id, name: job.name, status: job.type === 'approval' && job.status === 'on_hold' && !job.approved_by ? 'approval' : normalizeStatus(job.status),
        ...(job.type === 'approval' ? { approvalRequestId: job.approval_request_id ?? job.id } : {}) }));
}
const component = encodeURIComponent;
const slug = (value: string) => value.split('/').map(component).join('/');
const iso = (value: string | number | undefined): string | undefined => value == null ? undefined : new Date(value).toISOString();
const query = (params: Record<string, string | undefined | null>) => {
    const result = new URLSearchParams();
    Object.entries(params).forEach(([key, value]) => { if (value) result.set(key, value); });
    return `?${result}`;
};
export class HTTPProviders implements ProviderClient {
    constructor(private fetcher: typeof fetch = fetch, private deadline?: number) {}
    private async request(provider: Provider, token: string, path: string, method = 'GET', body?: unknown): Promise<any> {
        if (this.deadline && Date.now() >= this.deadline) throw new ProviderError(503);
        const origin = provider === 'circleci' ? 'https://circleci.com' : 'https://api.vercel.com';
        const response = await this.fetcher(`${origin}${path}`, {
            method, headers: { Accept: 'application/json', 'Content-Type': 'application/json',
                ...(provider === 'circleci' ? { 'Circle-Token': token } : { Authorization: `Bearer ${token}` }) },
            ...(body === undefined ? {} : { body: JSON.stringify(body) }), signal: AbortSignal.timeout(Math.max(1, Math.min(15000, this.deadline ? this.deadline - Date.now() : 15000))),
        });
        if (!response.ok) {
            const raw = response.headers.get('retry-after');
            const delay = raw ? (Number.isFinite(Number(raw)) ? Number(raw) : (Date.parse(raw) - Date.now()) / 1000) : 60;
            throw new ProviderError(response.status, Math.max(1, Math.min(3600, delay || 60)));
        }
        if (response.status === 204) return {};
        const content = await response.text();
        return content ? JSON.parse(content) : {};
    }
    async validate(provider: Provider, token: string, scope?: string | null) {
        if (provider === 'circleci') {
            const user = await this.request(provider, token, '/api/v1.1/me');
            if (!user.login) throw new ApiError(502, 'invalid_provider_response', 'CircleCI returned incomplete account information.');
            return user.login as string;
        }
        if (scope) {
            const team = await this.request(provider, token, `/v2/teams/${component(scope)}`);
            return (team.name ?? team.slug ?? scope) as string;
        }
        const { user } = await this.request(provider, token, '/v2/user');
        if (!user?.id) throw new ApiError(502, 'invalid_provider_response', 'Vercel returned incomplete account information.');
        return (user.name ?? user.username ?? user.id) as string;
    }
    async projects(connection: Connection, token: string): Promise<RemoteProject[]> {
        if (connection.provider === 'circleci') {
            const projects = await this.request('circleci', token, '/api/v1.1/projects') as Json[];
            return projects.map(project => ({ remoteId: `${project.vcs_type}/${project.username}/${project.reponame}`,
                name: project.reponame, repository: project.vcs_url, metadata: { slug: `${project.vcs_type === 'github' ? 'gh' : 'bb'}/${project.username}/${project.reponame}` } }));
        }
        let scopes: (string | undefined)[] = connection.scope_id ? [connection.scope_id] : [undefined];
        if (!connection.scope_id) {
            let next: string | undefined;
            for (let page = 0; page < 20; page++) {
                const result = await this.request('vercel', token, `/v2/teams${query({ limit: '100', until: next })}`);
                scopes.push(...result.teams.map((team: Json) => team.id));
                next = result.pagination?.next?.toString();
                if (!next) break;
                if (page === 19) throw new ApiError(422, 'too_many_teams', 'Use a Vercel token scoped to a team.');
            }
        }
        const projects: RemoteProject[] = [];
        for (const teamId of scopes) {
            let next: string | undefined;
            for (let page = 0; page < 20; page++) {
                const result = await this.request('vercel', token, `/v9/projects${query({ limit: '100', teamId, from: next })}`);
                projects.push(...result.projects.map((project: Json) => ({ remoteId: project.id, name: project.name,
                    repository: project.link?.repo ? `https://${project.link.type === 'gitlab' ? 'gitlab.com' : project.link.type === 'bitbucket' ? 'bitbucket.org' : 'github.com'}/${project.link.org ?? project.link.repoOwner}/${project.link.repo}` : undefined,
                    metadata: { ...(teamId ? { teamId } : {}), ...(project.link?.type ? { gitType: project.link.type, gitRepoId: String(project.link.repoId ?? '') } : {}) } })));
                next = result.pagination?.next?.toString();
                if (!next) break;
                if (page === 19) throw new ApiError(422, 'too_many_projects', 'Use a Vercel token with fewer projects.');
            }
        }
        return projects;
    }
    private async workflow(remoteId: string, project: Project, token: string, pipeline?: Json, summary?: Json): Promise<ProviderBuild> {
        const workflow = summary ?? await this.request('circleci', token, `/api/v2/workflow/${component(remoteId)}`);
        pipeline ??= await this.request('circleci', token, `/api/v2/pipeline/${component(workflow.pipeline_id)}`);
        const jobs = summary && terminal(normalizeStatus(workflow.status)) ? [] : circleJobs((await this.request('circleci', token, `/api/v2/workflow/${component(remoteId)}/job`)).items);
        const baseStatus = normalizeStatus(workflow.status);
        const status = !terminal(baseStatus) && jobs.some(job => job.status === 'approval') ? 'approval' : baseStatus;
        const actions = [...(status === 'approval' ? ['approve'] : []), ...(['running', 'queued', 'approval'].includes(status) ? ['cancel'] : []), ...(terminal(status) ? ['retry'] : [])];
        return { remoteId, projectId: project.id, provider: 'circleci', projectName: project.name,
            branch: pipeline!.vcs?.branch ?? 'unknown', status, commit: pipeline!.vcs?.revision,
            author: pipeline!.trigger?.actor?.login, startedAt: iso(workflow.created_at), finishedAt: iso(workflow.stopped_at),
            updatedAt: iso(workflow.stopped_at ?? workflow.created_at)!, jobs, availableActions: actions,
            url: `https://app.circleci.com/pipelines/${slug(project.metadata.slug ?? project.remote_id)}/${workflow.pipeline_number ?? pipeline!.number}/workflows/${component(remoteId)}`,
            metadata: { pipelineId: workflow.pipeline_id } };
    }
    private deployment(deployment: Json, project: Project): ProviderBuild {
        const meta = deployment.meta ?? {};
        const status = normalizeStatus(deployment.readyState ?? deployment.state);
        return { remoteId: deployment.uid ?? deployment.id, projectId: project.id, provider: 'vercel', projectName: project.name,
            branch: meta.githubCommitRef ?? meta.gitlabCommitRef ?? meta.bitbucketCommitRef ?? 'unknown', status,
            commit: meta.githubCommitSha ?? meta.gitlabCommitSha ?? meta.bitbucketCommitSha,
            author: meta.githubCommitAuthorLogin ?? meta.gitlabCommitAuthorLogin ?? meta.bitbucketCommitAuthorName,
            startedAt: iso(deployment.createdAt ?? deployment.created), finishedAt: terminal(status) ? iso(deployment.ready ?? deployment.buildingAt ?? deployment.createdAt ?? deployment.created) : undefined,
            updatedAt: iso(deployment.ready ?? deployment.buildingAt ?? deployment.createdAt ?? deployment.created)!,
            ...(deployment.url ? { url: `https://${deployment.url}` } : {}), environment: deployment.target ?? 'preview', jobs: [], availableActions: [] };
    }
    async builds(project: Project, connection: Connection, token: string) {
        if (connection.provider === 'vercel') {
            const result = await this.request('vercel', token, `/v6/deployments${query({ projectId: project.remote_id, teamId: project.metadata.teamId, limit: '20' })}`);
            return result.deployments.map((deployment: Json) => this.deployment(deployment, project));
        }
        const pipelines = await this.request('circleci', token, `/api/v2/project/${slug(project.metadata.slug ?? project.remote_id)}/pipeline`);
        const builds: ProviderBuild[] = [];
        // Bound each poll; running builds outside the recent window are refreshed separately by the worker.
        for (const pipeline of pipelines.items.slice(0, 5)) {
            const workflows = await this.request('circleci', token, `/api/v2/pipeline/${component(pipeline.id)}/workflow`);
            for (const workflow of workflows.items.slice(0, 4)) builds.push(await this.workflow(workflow.id, project, token, pipeline, workflow));
        }
        return builds;
    }
    async detail(build: { remote_id: string; data: Build }, project: Project, connection: Connection, token: string) {
        if (connection.provider === 'circleci') return this.workflow(build.remote_id, project, token);
        const deployment = await this.request('vercel', token, `/v13/deployments/${component(build.remote_id)}${query({ teamId: project.metadata.teamId })}`);
        return this.deployment(deployment, project);
    }
    async action(action: string, project: Project, connection: Connection, token: string, buildId?: string, input: Record<string, string> = {}) {
        if (connection.provider !== 'circleci') throw new ApiError(422, 'unsupported_action', 'Open the Vercel dashboard to manage this deployment.');
        if (action === 'deploy') return this.request('circleci', token, `/api/v2/project/${slug(project.metadata.slug ?? project.remote_id)}/pipeline`, 'POST',
            { branch: input.branch, ...(input.environment ? { parameters: { env: input.environment } } : {}) });
        if (!buildId) throw new ApiError(422, 'invalid_action', 'A workflow is required.');
        const suffix = action === 'approve' ? `approve/${component(input.approvalRequestId ?? '')}` : action === 'retry' ? 'rerun' : 'cancel';
        return this.request('circleci', token, `/api/v2/workflow/${component(buildId)}/${suffix}`, 'POST', {});
    }
}
