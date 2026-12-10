import { readFile, readdir } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';

// Vercel serves backend/public as static output, so these pages never reach the Hono app.
// The tests check the routing that Vercel applies and pin the privacy page to the code it describes.
const backend = new URL('../', import.meta.url);
const read = (path: string) => readFile(new URL(path, backend), 'utf8');
type Rewrite = { source: string; destination: string };
const matches = (source: string, path: string) =>
    new RegExp(`^${source.replace(/:[a-z]+\*/gi, '.*').replace(/:[a-z]+/gi, '[^/]+')}$`, 'i').test(path);

describe('public pages', () => {
    it('rewrites /privacy and /support to static HTML ahead of no API route', async () => {
        const { rewrites } = JSON.parse(await read('vercel.json')) as { rewrites: Rewrite[] };
        for (const page of ['privacy', 'support']) {
            const first = rewrites.find(rewrite => matches(rewrite.source, `/${page}`));
            expect(first, page).toEqual({ source: `/${page}`, destination: `/${page}.html` });
            const html = await read(`public/${page}.html`);
            expect(html.startsWith('<!doctype html>')).toBe(true);
            expect(html).toContain('<html lang="en">');
            expect(html).toContain('name="viewport"');
            expect(html).toMatch(/<title>runsnext [a-z ]+<\/title>/);
            expect(html).toContain('color-scheme:light dark');
            expect(html).toContain('prefers-color-scheme:dark');
            expect(html).toContain('system-ui');
            expect(html).toMatch(/Last updated \d{1,2} [A-Z][a-z]+ \d{4}\./);
            expect(html).not.toMatch(/[\w.+-]+@[\w-]+\.[\w.]+/);
            expect(html).not.toMatch(/<(script|link|img|iframe)\b/i);
            expect(html).toContain('href="/privacy"');
            expect(html).toContain('href="/support"');
        }
        expect(await read('public/index.html')).toContain('href="/privacy"');
    });

    it('names every provider the server reaches', async () => {
        const providers: Record<string, string> = {
            'api.vercel.com': 'Vercel', 'vercel.com': 'Vercel', '@vercel/queue': 'Vercel',
            'circleci.com': 'CircleCI', 'app.circleci.com': 'CircleCI',
            'appleid.apple.com': 'Apple', 'api.appstoreconnect.apple.com': 'Apple', 'api.push.apple.com': 'Apple Push Notification service', 'api.sandbox.push.apple.com': 'Apple Push Notification service',
            'accounts.google.com': 'Google', 'www.googleapis.com': 'Google',
            'oauth2.googleapis.com': 'Firebase Cloud Messaging', 'fcm.googleapis.com': 'Firebase Cloud Messaging',
            '@neondatabase/serverless': 'Neon',
        };
        const directory = new URL('src/', backend);
        const files = (await readdir(directory, { recursive: true })).filter(name => name.endsWith('.ts'));
        const reached = new Set<string>();
        for (const name of files) {
            const source = await readFile(new URL(name, directory), 'utf8');
            for (const [, host] of source.matchAll(/https:\/\/([a-z0-9.-]+\.[a-z]+)/gi)) reached.add(host!);
            for (const [, host] of source.matchAll(/['"`]((?:[a-z0-9-]+\.)+apple\.com)['"`]/gi)) reached.add(host!);
            for (const [, pkg] of source.matchAll(/from '(@[^/']+\/[^']+)'/g)) if (!pkg!.startsWith('@hono/')) reached.add(pkg!);
        }
        expect(reached.size).toBeGreaterThan(0);
        const privacy = await read('public/privacy.html');
        for (const target of reached) {
            expect(providers[target], `${target} is reached by backend/src; name its provider on public/privacy.html and here`).toBeDefined();
            expect(privacy, target).toContain(providers[target]);
        }
        expect(privacy).toContain('Sentry');
    });

    it('states the retention periods that the code enforces', async () => {
        const [privacy, jobs, initial, auth, registrations] = await Promise.all([
            read('public/privacy.html'), read('src/jobs.ts'), read('migrations/001_initial.sql'), read('src/auth.ts'), read('src/registrations.ts'),
        ]);
        expect(jobs).toContain("interval '30 days'");
        for (const table of ['outbox', 'events', 'actions', 'builds', 'webhook_events', 'live_activities', 'sessions', 'widget_tokens', 'rate_limits']) {
            expect(jobs, table).toContain(table);
        }
        expect(privacy).toContain('30 days, then deleted by a daily clean-up job');
        expect(initial).toContain("interval '8 hours'");
        expect(privacy).toContain('at most 8 hours');
        expect(auth).toContain('30 * 86400000');
        expect(privacy).toContain('30 days after the last refresh');
        expect(registrations).toContain("interval '90 days'");
        expect(privacy).toContain('<td>90 days</td>');
    });
});
