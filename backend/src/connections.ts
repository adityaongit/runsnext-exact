import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import type { Database } from './storage.js';
import { one } from './storage.js';
import { decrypt, encrypt } from './crypto.js';
import type { ProviderAccess, ProviderClient, ProviderProject } from './providers/contracts.js';
import { ApiError, ProviderError, type Connection, type Project, type Provider, type StoredBuild } from './types.js';

const uuid = z.string().uuid();
const credentialContext = (accountId: string, connectionId: string) => `provider:${accountId}:${connectionId}`;
export const sealProviderCredential = (token: string, accountId: string, connectionId: string) => encrypt(token, credentialContext(accountId, connectionId));
const connectionJSON = (connection: Connection) => ({ id: connection.id, provider: connection.provider, label: connection.label, needsReconnect: connection.needs_reconnect });
const projectJSON = (project: Project, provider: Provider) => ({ id: project.id, connectionId: project.connection_id, provider, name: project.name, repository: project.repository, isWatched: project.watched });
export const providerProject = (project: Project): ProviderProject => ({ id: project.id, remoteId: project.remote_id, name: project.name, metadata: project.metadata });
export const watchLimit = () => Number(process.env.MAX_WATCHED_PROJECTS ?? 10);

export interface OwnedProject { project: Project; connection: Connection }
export interface OwnedBuild extends OwnedProject { build: StoredBuild }

export class Connections {
    constructor(private db: Database, private providers: ProviderClient) {}

    async owned(accountId: string, connectionId: string) {
        const connection = await one<Connection>(this.db, 'SELECT * FROM connections WHERE id=$1 AND account_id=$2', [uuid.parse(connectionId), accountId]);
        if (!connection) throw new ApiError(404, 'not_found', 'Connection not found.');
        return connection;
    }

    async ownedProject(accountId: string, projectId: string): Promise<OwnedProject> {
        const project = await one<Project>(this.db, 'SELECT p.* FROM projects p JOIN connections c ON c.id=p.connection_id WHERE p.id=$1 AND c.account_id=$2', [uuid.parse(projectId), accountId]);
        if (!project) throw new ApiError(404, 'not_found', 'Project not found.');
        return { project, connection: await this.owned(accountId, project.connection_id) };
    }

    async ownedBuild(accountId: string, buildId: string): Promise<OwnedBuild> {
        const build = await one<StoredBuild>(this.db, 'SELECT b.* FROM builds b JOIN projects p ON p.id=b.project_id JOIN connections c ON c.id=p.connection_id WHERE b.id=$1 AND c.account_id=$2', [uuid.parse(buildId), accountId]);
        if (!build) throw new ApiError(404, 'not_found', 'Build not found.');
        return { build, ...await this.ownedProject(accountId, build.project_id) };
    }

    async list(accountId: string) {
        return (await this.db.query<Connection>('SELECT * FROM connections WHERE account_id=$1 ORDER BY created_at', [accountId])).rows.map(connectionJSON);
    }

    async add(accountId: string, provider: Provider, token: string, scope?: string) {
        const label = await this.providers.validate(provider, token, scope);
        const connectionId = randomUUID();
        const connection = await one<Connection>(this.db, 'INSERT INTO connections(id,account_id,provider,label,credential,scope_id) VALUES($1,$2,$3,$4,$5,$6) RETURNING *',
            [connectionId, accountId, provider, label, sealProviderCredential(token, accountId, connectionId), scope ?? null]);
        return connectionJSON(connection!);
    }

    async replace(accountId: string, connectionId: string, token: string) {
        const connection = await this.owned(accountId, connectionId);
        const label = await this.providers.validate(connection.provider, token, connection.scope_id);
        const replacement = await this.db.transaction(async tx => {
            const updated = await one<Connection>(tx, `UPDATE connections SET label=$3,credential=$4,needs_reconnect=false
                WHERE id=$1 AND account_id=$2 RETURNING *`,
                [connection.id, accountId, label, sealProviderCredential(token, accountId, connection.id)]);
            if (!updated) throw new ApiError(404, 'not_found', 'Connection not found.');
            await tx.query('UPDATE projects SET next_poll_at=now(),failure_count=0,last_error=NULL WHERE connection_id=$1 AND watched', [connection.id]);
            return updated;
        });
        return connectionJSON(replacement);
    }

    async remove(accountId: string, connectionId: string) {
        const connection = await this.owned(accountId, connectionId);
        await this.db.query('DELETE FROM connections WHERE id=$1 AND account_id=$2', [connection.id, accountId]);
    }

    async discoverProjects(accountId: string, connectionId: string) {
        const connection = await this.owned(accountId, connectionId);
        const remote = await this.request(connection, access => this.providers.projects(access));
        for (const project of remote) {
            await this.db.query(`INSERT INTO projects(id,connection_id,remote_id,name,repository,metadata) VALUES($1,$2,$3,$4,$5,$6)
                ON CONFLICT(connection_id,remote_id) DO UPDATE SET name=EXCLUDED.name,repository=EXCLUDED.repository,metadata=EXCLUDED.metadata`,
                [randomUUID(), connection.id, project.remoteId, project.name, project.repository ?? null, JSON.stringify(project.metadata)]);
        }
        const projects = await this.db.query<Project>('SELECT * FROM projects WHERE connection_id=$1 ORDER BY name', [connection.id]);
        return { items: projects.rows.map(project => projectJSON(project, connection.provider)), watchLimit: watchLimit() };
    }

    async setWatched(accountId: string, projectId: string, watched: boolean) {
        const { project, connection } = await this.ownedProject(accountId, projectId);
        await this.db.transaction(async tx => {
            await tx.query('SELECT id FROM accounts WHERE id=$1 FOR UPDATE', [accountId]);
            const count = await one<{ count: string }>(tx, 'SELECT count(*)::text AS count FROM projects p JOIN connections c ON c.id=p.connection_id WHERE c.account_id=$1 AND p.watched AND p.id<>$2', [accountId, project.id]);
            if (watched && Number(count?.count) >= watchLimit()) throw new ApiError(422, 'watch_limit', 'The watched project limit has been reached.');
            await tx.query('UPDATE projects SET watched=$2,baseline_at=CASE WHEN watched=$2 THEN baseline_at ELSE NULL END,next_poll_at=now() WHERE id=$1', [project.id, watched]);
            if (!watched) {
                await tx.query('DELETE FROM live_activities WHERE build_id IN (SELECT id FROM builds WHERE project_id=$1)', [project.id]);
                await tx.query('DELETE FROM outbox WHERE event_id IN (SELECT e.id FROM events e JOIN builds b ON b.id=e.build_id WHERE b.project_id=$1)', [project.id]);
            }
        });
        return projectJSON({ ...project, watched }, connection.provider);
    }

    async detail(owned: OwnedBuild) {
        return this.request(owned.connection, access => this.providers.detail(owned.build.remote_id, providerProject(owned.project), access));
    }

    async request<T>(connection: Connection, operation: (access: ProviderAccess) => Promise<T>): Promise<T> {
        const token = decrypt(connection.credential, credentialContext(connection.account_id, connection.id));
        try {
            return await operation({ provider: connection.provider, token, scopeId: connection.scope_id });
        } catch (error) {
            if (error instanceof ProviderError && error.requiresReconnect) {
                await this.db.query('UPDATE connections SET needs_reconnect=true WHERE id=$1 AND credential=$2 AND account_id=$3', [connection.id, connection.credential, connection.account_id]);
            }
            throw error;
        }
    }
}
