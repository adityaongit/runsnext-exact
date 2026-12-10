import type { Query } from './storage.js';
import { hash } from './crypto.js';
import type { Build } from './types.js';

export interface RepositoryProjectRow {
    id: string;
    name: string;
    repository: string | null;
    sort_order: number | null;
    last_polled_at: Date | string | null;
    builds: Build[];
}

// Parameter $1 is the owning account.
export const repositoryProjectRows = `
    SELECT p.id,p.name,p.repository,p.sort_order,p.last_polled_at,COALESCE(b.builds,'[]'::jsonb) AS builds
    FROM connections c JOIN projects p ON p.connection_id=c.id
    LEFT JOIN LATERAL (
        SELECT jsonb_agg(data ORDER BY position) AS builds
        FROM project_dashboard_builds(p.id) WITH ORDINALITY AS recent(data,fingerprint,position)
    ) b ON true
    WHERE c.account_id=$1 AND p.watched
    ORDER BY p.sort_order NULLS LAST,p.name,p.id`;

export function repositorySnapshot(projects: RepositoryProjectRow[], freshness: 'poll' | 'build') {
    const groups = new Map<string, { id: string; name: string; repository: string | null; builds: Build[] }>();
    let oldestPoll = Infinity, latestBuild = 0;
    for (const project of projects) {
        const key = project.repository?.replace(/\.git$/, '').replace(/\/$/, '').toLowerCase() ?? project.id;
        const group = groups.get(key) ?? { id: hash(key).slice(0, 32), name: project.name, repository: project.repository, builds: [] };
        group.builds.push(...project.builds);
        groups.set(key, group);
        if (freshness === 'build') {
            for (const build of project.builds) {
                const updated = Date.parse(build.updatedAt);
                if (Number.isFinite(updated)) latestBuild = Math.max(latestBuild, updated);
            }
        } else {
            oldestPoll = Math.min(oldestPoll, project.last_polled_at ? new Date(project.last_polled_at).getTime() : 0);
        }
    }
    const timestamp = freshness === 'poll' ? oldestPoll : latestBuild;
    return { items: [...groups.values()], updatedAt: new Date(Number.isFinite(timestamp) ? timestamp : 0).toISOString() };
}

export async function repositories(db: Query, accountId: string) {
    return repositorySnapshot((await db.query<RepositoryProjectRow>(repositoryProjectRows, [accountId])).rows, 'poll');
}
