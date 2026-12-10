// runsnext data module: static demo data from copies of contracts/examples/*.json.
// Phase 4 replaces these sources with the /v1 API (fetch grants, session in secrets, SQLite cache).
import type { Answer, Result, Sources } from './app.contract.d.ts';
import repositories from './fixtures/repositories.json';
import buildDetail from './fixtures/build-detail.json';
import workspace from './fixtures/workspace.json';

export const grants = '';

type Project = Result<'loadProjects'>[number];
type Build = Project['builds'][number];
// The wire build, loosely: only the fields this skeleton reads.
type RawBuild = Omit<Build, 'projectId' | 'commit' | 'commitMessage' | 'author' | 'environment'> &
  Partial<Pick<Build, 'commit' | 'commitMessage' | 'author' | 'environment'>>;

// Repository ids look like `github.com/example/mobile-api`; a route segment needs no slashes.
const slug = (id: string) => id.replace(/[^a-z0-9]+/gi, '-');

// The data module must answer exactly the declared shape, so every optional wire field gets a default
// and extras (approvalRequestId, url, ...) are dropped.
const toBuild = (raw: RawBuild, projectId: string): Build => {
  const b: RawBuild = raw.id === buildDetail.id ? { ...raw, ...buildDetail } : raw;
  return {
    id: b.id,
    projectId,
    projectName: b.projectName,
    provider: b.provider,
    branch: b.branch,
    status: b.status,
    commit: b.commit ?? '',
    commitMessage: b.commitMessage ?? '',
    author: b.author ?? '',
    environment: b.environment ?? '',
    updatedAt: b.updatedAt,
    jobs: b.jobs.map((j) => ({ id: j.id, name: j.name, status: j.status })),
    availableActions: b.availableActions,
  };
};

const sources: Sources = {
  loadProjects: (): Project[] =>
    repositories.items.map((r) => ({
      id: slug(r.id),
      name: r.name,
      builds: r.builds.map((b) => toBuild(b, slug(r.id))),
    })),
  loadPreferences: (): Result<'loadPreferences'> => {
    const { success, failure, approval, started } = workspace.preferences;
    return { success, failure, approval, started };
  },
};
export const answer: Answer = (source, args, store, storage, native) => sources[source](args, store, storage, native);
