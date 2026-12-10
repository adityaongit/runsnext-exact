// runsnext data module: demo data only. fixtures/demo-workspace.json is a GET /v1/workspace reply in
// wire format (tools/demo-fixture.mjs writes it); the ported Swift policies in domain/ decode it and
// shape it into the view models app.contract declares. Phase 4 swaps the fixture for the /v1 API.
import type { Answer, Result, Sources } from './app.contract.d.ts';
import demo from './fixtures/demo-workspace.json';
import {
  ActionPromptCopy, BuildDuration, BuildStatus, BuildSummary, DeployEnvironment, MonitoringMode, Provider, RunCopy, RunSpan,
  WorkspacePresentation, WorkspaceResponse, decodeWorkspaceResponse,
  type BuildJob, type DeployHoldModel, type MergedBranchRow, type MergedRepoCardModel,
} from './domain/src/index.ts';

export const grants = '';

type Home = Result<'loadHome'>;
type Run = Home['runs'][number];
type Branch = Home['cards'][number]['branches'][number];
type Settings = Result<'loadSettings'>;

// The demo's clock: fixtures are written relative to it, so "4m ago" stays true. The data module
// may not read the device clock; a live build passes the time in as an argument.
const NOW = new Date('2026-12-10T09:41:00Z');

// One tone per status family; the view maps a tone to its colour roles and icon.
const tone = (s: BuildStatus): string =>
  BuildStatus.isSuccess(s) ? 'ok' : BuildStatus.isFailure(s) ? 'fail' : BuildStatus.isPending(s) ? 'hold'
    : BuildStatus.isRunning(s) ? 'run' : 'idle';

const slug = (id: string) => id.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

// Times are shown in UTC so the demo reads the same on every device and in tests.
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const clock = (d: Date) => {
  const h = d.getUTCHours();
  return `${h % 12 === 0 ? 12 : h % 12}:${String(d.getUTCMinutes()).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`;
};
const dayKey = (d: Date) => Math.floor(d.getTime() / 86_400_000);
const dayTitle = (d: Date) => {
  const diff = dayKey(NOW) - dayKey(d);
  return diff === 0 ? 'Today' : diff === 1 ? 'Yesterday' : `${DAYS[d.getUTCDay()]}, ${MONTHS[d.getUTCMonth()]} ${d.getUTCDate()}`;
};
const stamp = (d: Date) => `${dayKey(NOW) === dayKey(d) ? 'Today' : `${MONTHS[d.getUTCMonth()]} ${d.getUTCDate()}`} at ${clock(d)}`;

function workspace(): WorkspaceResponse {
  return decodeWorkspaceResponse(demo, '$');
}

/** What the run lets a person do, in the order the screen offers them (CircleCI only, as on iOS). */
function actions(b: BuildSummary, isHold: boolean): string[] {
  if (b.provider !== 'circleci') return [];
  const s = BuildSummary.normalizedStatus(b);
  if (BuildStatus.isPending(s)) return [isHold ? 'deploy' : 'approve', 'reject', 'cancel'];
  if (BuildStatus.isRunning(s)) return ['cancel'];
  return ['retry'];
}

/** The confirm dialog's words for each action that asks first, worded as iOS's ActionPromptCopy. */
function prompts(b: BuildSummary, hold: DeployHoldModel | undefined): Run['prompts'] {
  if (!actions(b, hold !== undefined).includes('reject')) return [];
  const gate = BuildSummary.openApprovalJob(b)?.name ?? null;
  const pick = (verb: string, c: ActionPromptCopy) =>
    ({ verb, title: c.title, message: c.message, confirm: c.confirmTitle, destructive: c.isDestructive });
  return hold
    ? [pick('deploy', ActionPromptCopy.deployHold(hold, gate)), pick('reject', ActionPromptCopy.rejectHold(hold))]
    : [pick('approve', ActionPromptCopy.approve(b, gate)), pick('reject', ActionPromptCopy.reject(b))];
}

function run(b: BuildSummary, card: MergedRepoCardModel | undefined, w: WorkspaceResponse, holds: Map<string, DeployHoldModel>): Run {
  const production = WorkspaceResponse.productionBranches(w);
  const s = BuildSummary.normalizedStatus(b);
  const duration = BuildDuration.of(b);
  const env = BuildSummary.deployEnvironment(b, production);
  const logins = WorkspaceResponse.viewerLogins(w);
  return {
    id: b.id,
    cardId: card ? slug(card.id) : '',
    projectName: b.projectName,
    provider: b.provider,
    providerLabel: Provider.title(b.provider),
    branch: b.branch,
    tone: tone(s),
    statusTitle: RunCopy.statusTitle(s),
    subject: b.pullRequestTitle ?? b.commitMessage ?? RunCopy.noCommitMessage,
    author: b.author ?? '',
    mine: b.author !== undefined && logins.has(b.author.toLowerCase()),
    workflow: b.workflowName ?? '',
    number: b.buildNumber === undefined ? '' : `#${b.buildNumber}`,
    commit: (b.commit ?? '').slice(0, 7),
    prNumber: b.pullRequestNumber === undefined ? '' : `#${b.pullRequestNumber}`,
    prTitle: b.pullRequestTitle ?? '',
    prUrl: BuildSummary.safePullRequestURL(b) ?? '',
    previewUrl: BuildSummary.safePreviewURL(b) ?? '',
    url: BuildSummary.safeURL(b) ?? '',
    environment: b.environment ?? '',
    span: RunSpan.label(b, b.updatedAt, NOW),
    time: clock(b.updatedAt),
    started: b.startedAt ? stamp(b.startedAt) : '',
    duration: duration.kind === 'completed' ? BuildDuration.formatted(duration.seconds)
      : duration.kind === 'elapsed' ? BuildDuration.formatted((NOW.getTime() - duration.since.getTime()) / 1000) : '',
    durationLabel: duration.kind === 'completed' ? 'Took' : duration.kind !== 'elapsed' ? ''
      : BuildStatus.isPending(s) ? 'Waiting for' : 'Running for',
    gate: BuildSummary.openApprovalJob(b)?.name ?? '',
    deployEnv: env === undefined ? '' : DeployEnvironment.label(env),
    armed: b.autoApproveArmed === true,
    superseded: holds.get(b.id)?.isSuperseded ?? false,
    jobs: (b.jobs ?? []).map((j: BuildJob) => {
      const js = BuildStatus.from(j.status);
      return { id: j.id, name: j.name, tone: tone(js), statusTitle: RunCopy.statusTitle(js), gate: j.approvalRequestId !== undefined };
    }),
    actions: actions(b, holds.has(b.id)),
    prompts: prompts(b, holds.get(b.id)),
  };
}

function branch(row: MergedBranchRow, runs: Map<string, Run>): Branch {
  const primary = row.primaryBuild as BuildSummary;
  const r = runs.get(primary.id) as Run;
  return {
    branch: row.branch,
    runId: primary.id,
    tone: tone(row.aggregateStatus),
    statusTitle: RunCopy.statusTitle(row.aggregateStatus),
    subject: row.commitSubject ?? RunCopy.noCommitMessage,
    author: row.author ?? '',
    mine: r.mine,
    prNumber: row.pullRequestNumber === undefined ? '' : `#${row.pullRequestNumber}`,
    span: RunSpan.label(primary, row.lastRunAt, NOW),
    preview: row.previewURL !== undefined,
    armed: row.isAutoApproveArmed,
    badges: row.deployBadges.map((d) => ({ env: DeployEnvironment.label(d.environment), deploying: d.isDeploying })),
    providers: [...new Set(row.allBuilds.map((b) => b.provider))],
  };
}

function home(): Home {
  const w = workspace();
  const builds = w.repositories.items.flatMap((r) => r.builds);
  const p = WorkspacePresentation.build({
    projects: w.projects, builds, armedBuildIDs: WorkspaceResponse.armedBuildIDSet(w),
    productionBranches: WorkspaceResponse.productionBranches(w),
  });
  const holds = new Map(p.deployHolds.map((h) => [h.build.id, h] as const));
  const cardOf = new Map(p.repoCards.flatMap((c) => c.builds.map((b) => [b.id, c] as const)));
  const runs = builds.map((b) => run(b, cardOf.get(b.id), w, holds));
  const byId = new Map(runs.map((r) => [r.id, r] as const));
  const newest = [...builds].sort((l, r) => r.updatedAt.getTime() - l.updatedAt.getTime());
  const days = new Map<number, { id: string; title: string; runIds: string[] }>();
  for (const b of newest) {
    const key = dayKey(b.updatedAt);
    const day = days.get(key) ?? { id: `day-${key}`, title: dayTitle(b.updatedAt), runIds: [] };
    day.runIds.push(b.id);
    days.set(key, day);
  }
  return {
    cards: p.repoCards.map((c) => ({
      id: slug(c.id),
      title: c.title,
      repository: (c.repository ?? '').replace(/^https?:\/\/(www\.)?github\.com\//, ''),
      providers: c.projects.map((x) => x.provider).filter((x, i, all) => all.indexOf(x) === i),
      providersLabel: c.providersLabel,
      tone: tone(c.aggregateStatus),
      statusTitle: RunCopy.statusTitle(c.aggregateStatus),
      monitoring: MonitoringMode.title(c.primaryProject.monitoringMode ?? 'legacy'),
      canRunPipeline: c.circleCIProject !== undefined,
      branches: c.branches.map((row) => branch(row, byId)),
      runIds: c.builds.map((b) => b.id),
    })),
    attention: [
      ...p.deployHolds.map((h) => ({ runId: h.build.id, kind: 'deploy' })),
      ...p.attentionRuns.map((b) => ({ runId: b.id, kind: BuildStatus.isPending(BuildSummary.normalizedStatus(b)) ? 'approve' : 'failed' })),
    ],
    runs,
    days: [...days.values()],
    updated: `Updated ${clock(w.repositories.updatedAt)}`,
  };
}

function settings(): Settings {
  const w = workspace();
  const connection = new Map(w.connections.map((c) => [c.id, c] as const));
  return {
    account: [...WorkspaceResponse.viewerLogins(w)][0] ?? '',
    connections: w.connections.map((c) => ({
      id: c.id,
      provider: c.provider,
      providerLabel: Provider.title(c.provider),
      label: c.label,
      healthy: !c.needsReconnect,
      projects: w.projects.filter((p) => p.connectionId === c.id && p.isWatched).length,
    })),
    projects: w.projects.filter((p) => p.isWatched).map((p) => ({
      id: p.id,
      name: p.name,
      provider: p.provider,
      follow: p.followMode ?? 'all',
      monitoring: MonitoringMode.title(p.monitoringMode ?? 'legacy'),
      healthy: !(connection.get(p.connectionId)?.needsReconnect ?? false),
    })),
    productionBranches: WorkspaceResponse.productionBranches(w).join(', '),
    approval: w.preferences.approval,
    failure: w.preferences.failure,
    success: w.preferences.success,
    started: w.preferences.started,
  };
}

const sources: Sources = {
  loadHome: (): Home => home(),
  loadSettings: (): Settings => settings(),
};
export const answer: Answer = (source, args, store, storage, native) => sources[source](args, store, storage, native);
