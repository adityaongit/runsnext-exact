import { readFile } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';
import { topics } from '../src/queue.js';

type Trigger = { type: string; topic: string };
type Config = { functions: Record<string, { experimentalTriggers?: Trigger[] }> };
const config = async () => JSON.parse(await readFile(new URL('../vercel.json', import.meta.url), 'utf8')) as Config;

describe('vercel.json', () => {
    it('gives each function at most one queue trigger, as Vercel requires', async () => {
        for (const [path, fn] of Object.entries((await config()).functions)) {
            const queues = (fn.experimentalTriggers ?? []).filter(trigger => trigger.type.startsWith('queue/'));
            expect(queues.length, path).toBeLessThanOrEqual(1);
        }
    });

    it('consumes every published topic and still drains the pre-rename topics', async () => {
        const subscribed = Object.values((await config()).functions).flatMap(fn => (fn.experimentalTriggers ?? []).map(trigger => trigger.topic));
        for (const topic of [...Object.values(topics), 'build-notifier-polls', 'build-notifier-pushes']) expect(subscribed, topic).toContain(topic);
    });
});
