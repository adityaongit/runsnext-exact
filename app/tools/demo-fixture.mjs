// Writes fixtures/demo-workspace.json: a GET /v1/workspace reply in wire format, ported from the iOS
// "team workflow" demo (ios/Runsnext/App/DemoFixtures.swift). Times are fixed relative to DEMO_NOW,
// which app.ts also uses, so relative times ("4m ago") stay stable. Run: bun tools/demo-fixture.mjs
import { writeFileSync } from 'node:fs';
const NOW = Date.parse('2026-12-10T09:41:00Z');
const iso = (s) => new Date(NOW - s * 1000).toISOString();
const terminal = ['success', 'fixed', 'failed', 'timedout', 'infrastructure_fail', 'canceled'];
const repoOf = (p) => (p.includes('web') ? 'web-app' : 'payments-api');
function run(id, projectId, projectName, branch, status, age, o = {}) {
  const provider = o.provider ?? 'circleci';
  const repo = repoOf(projectId);
  const b = {
    id, projectId, provider, projectName, branch, status,
    commit: o.commit ?? '9f2c41ab77d0', commitMessage: o.message, author: o.author,
    workflowName: o.workflow, buildNumber: o.number,
    pullRequestNumber: o.pr, pullRequestTitle: o.title,
    pullRequestUrl: o.pr ? `https://github.com/example/${repo}/pull/${o.pr}` : undefined,
    previewUrl: o.preview, startedAt: iso(age),
    finishedAt: terminal.includes(status) ? iso(age - (o.took ?? 240)) : undefined,
    updatedAt: iso(Math.max(age - (o.took ?? 240), 0)),
    url: provider === 'circleci' ? `https://app.circleci.com/pipelines/github/example/${repo}` : `https://vercel.com/example/${repo}`,
    environment: o.environment, autoApproveArmed: o.armed,
    jobs: provider === 'vercel' ? [] : o.jobs ?? [{ id: `${id}-build`, name: 'build', status: status === 'approval' ? 'success' : status }],
  };
  return JSON.parse(JSON.stringify(b)); // drops undefined
}
const gate = (id, name, status) => ({ id: `${id}-gate`, name, status, approvalRequestId: `${id}-request` });
const job = (id, name, status) => ({ id, name, status });
const payments = 'https://github.com/example/payments-api';
const web = 'https://github.com/example/web-app';
const paymentsBuilds = [
  run('team:ledger', 'circleci:payments', 'payments-api', 'feat/ledger-export', 'running', 260, { workflow: 'build-and-deploy', number: 1874, pr: 482, title: 'Export ledger entries as CSV', message: 'Stream the export instead of buffering it', author: 'priya-raman',
    jobs: [job('l1', 'install', 'success'), job('l2', 'lint', 'success'), job('l3', 'unit-tests', 'running'), job('l4', 'deploy-devnet', 'queued')] }),
  run('team:ledger-docs', 'vercel:payments-docs', 'payments-docs', 'feat/ledger-export', 'success', 300, { provider: 'vercel', message: 'Document the CSV export', author: 'priya-raman', preview: 'https://payments-docs-git-feat-ledger-export.vercel.app', environment: 'preview', took: 58 }),
  run('team:release-hold', 'circleci:payments', 'payments-api', 'release/2.15', 'approval', 900, { workflow: 'sigma-manual-deploy', number: 1871, pr: 486, title: 'Release 2.15', message: 'Bump version to 2.15.0', author: 'mbianchi',
    jobs: [job('r1', 'install', 'success'), job('r2', 'unit-tests', 'success'), job('r3', 'build-image', 'success'), gate('team:release-hold', 'approve-sigma-deploy', 'approval'), job('r5', 'deploy-sigma', 'not_run')] }),
  run('team:release-live', 'circleci:payments', 'payments-api', 'release/2.14', 'success', 86400, { workflow: 'sigma-manual-deploy', number: 1802, message: 'Bump version to 2.14.0', author: 'mbianchi', took: 612 }),
  run('team:develop-hold', 'circleci:payments', 'payments-api', 'develop', 'approval', 5400, { workflow: 'devnet-manual-deploy', number: 1866, message: 'Merge pull request #480', author: 'lenafischer',
    jobs: [job('d1', 'build', 'success'), gate('team:develop-hold', 'approve-devnet-deploy', 'approval')] }),
  run('team:develop', 'circleci:payments', 'payments-api', 'develop', 'success', 1800, { workflow: 'build-and-test', number: 1869, message: 'Merge pull request #481', author: 'lenafischer', took: 318 }),
  run('team:webhooks', 'circleci:payments', 'payments-api', 'fix/webhook-retries', 'failed', 2700, { workflow: 'build-and-test', number: 1868, pr: 479, title: 'Retry webhooks with backoff', message: 'Cap retries at five attempts', author: 'tortega', took: 205,
    jobs: [job('w1', 'install', 'success'), job('w2', 'lint', 'success'), job('w3', 'integration-tests', 'failed'), job('w4', 'build-image', 'not_run')] }),
  run('team:main', 'circleci:payments', 'payments-api', 'main', 'success', 10800, { workflow: 'build-and-test', number: 1860, message: 'Release 2.14', author: 'mbianchi', took: 402 }),
];
const webBuilds = [
  run('team:web-release', 'circleci:web', 'web-app', 'release/web-3.8', 'approval', 600, { workflow: 'release', number: 905, pr: 1204, title: 'Web release 3.8', message: 'Bump web to 3.8.0', author: 'aiko-t',
    jobs: [job('a1', 'build', 'success'), job('a2', 'e2e', 'success'), gate('team:web-release', 'hold-for-release', 'approval'), job('a4', 'publish', 'not_run')] }),
  run('team:web-hotfix', 'circleci:web', 'web-app', 'hotfix/session-timeout', 'running', 180, { workflow: 'release', number: 906, pr: 1207, title: 'Extend idle session timeout', message: 'Read the timeout from config', author: 'samokafor', armed: true,
    jobs: [job('h1', 'build', 'running'), gate('team:web-hotfix', 'hold-for-release', 'queued')] }),
  run('team:web-deps', 'circleci:web', 'web-app', 'chore/bump-deps', 'canceled', 14400, { workflow: 'build-and-test', number: 899, message: 'Bump eslint to 9.12', author: 'samokafor', took: 75 }),
];
const workspace = {
  connections: [
    { id: 'demo-circle', provider: 'circleci', label: 'priya-raman', needsReconnect: false },
    { id: 'demo-vercel', provider: 'vercel', label: 'Example', needsReconnect: true },
  ],
  projects: [
    { id: 'circleci:payments', connectionId: 'demo-circle', provider: 'circleci', name: 'payments-api', repository: payments, isWatched: true, monitoringMode: 'webhook', followMode: 'all' },
    { id: 'vercel:payments-docs', connectionId: 'demo-vercel', provider: 'vercel', name: 'payments-docs', repository: payments, isWatched: true, monitoringMode: 'legacy', followMode: 'all' },
    { id: 'circleci:web', connectionId: 'demo-circle', provider: 'circleci', name: 'web-app', repository: web, isWatched: true, monitoringMode: 'legacy', followMode: 'mine' },
  ],
  preferences: { success: false, failure: true, approval: true, started: false, productionBranches: ['main', 'release/*'] },
  armedBuildIds: [],
  watchLimit: 10,
  repositories: {
    items: [
      { id: 'example/payments-api', name: 'payments-api', repository: payments, builds: paymentsBuilds },
      { id: 'example/web-app', name: 'web-app', repository: web, builds: webBuilds },
    ],
    updatedAt: new Date(NOW).toISOString(),
  },
};
writeFileSync(new URL('../fixtures/demo-workspace.json', import.meta.url), JSON.stringify(workspace, null, 2) + '\n');
