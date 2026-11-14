import type { Query } from './storage.js';
import { hash } from './crypto.js';
import { activeStatuses, type Build, type Project } from './types.js';

export async function repositories(db: Query, accountId: string) {
    const projects = await db.query<Project>('SELECT p.* FROM projects p JOIN connections c ON c.id=p.connection_id WHERE c.account_id=$1 AND p.watched ORDER BY p.name', [accountId]);
    const groups = new Map<string, { id: string; name: string; repository: string | null; builds: Build[] }>();
    for (const project of projects.rows) {
        const key = project.repository?.replace(/\.git$/, '').replace(/\/$/, '').toLowerCase() ?? project.id;
        const group = groups.get(key) ?? { id: hash(key).slice(0, 32), name: project.name, repository: project.repository, builds: [] };
        const builds = await db.query<{ data: Build }>("SELECT data FROM builds WHERE project_id=$1 ORDER BY (status=ANY($2::text[])) DESC,(data->>'startedAt') DESC NULLS LAST,id DESC LIMIT 30", [project.id, activeStatuses]);
        group.builds.push(...builds.rows.map(row => row.data));
        groups.set(key, group);
    }
    const lastPolled = projects.rows.filter(project => project.last_polled_at).map(project => new Date(project.last_polled_at!).getTime());
    return { items: [...groups.values()], updatedAt: lastPolled.length === projects.rows.length && lastPolled.length ? new Date(Math.min(...lastPolled)).toISOString() : new Date(0).toISOString() };
}
