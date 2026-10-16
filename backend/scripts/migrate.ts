import { readFile, readdir } from 'node:fs/promises';
import { database } from '../src/db.js';
const db = database();
await db.query('CREATE TABLE IF NOT EXISTS schema_migrations(name text PRIMARY KEY, applied_at timestamptz DEFAULT now())');
for (const name of (await readdir(new URL('../migrations/', import.meta.url))).filter(name => name.endsWith('.sql')).sort()) {
    await db.transaction(async tx => {
        await tx.query('LOCK TABLE schema_migrations IN EXCLUSIVE MODE');
        if ((await tx.query('SELECT name FROM schema_migrations WHERE name=$1', [name])).rows.length) return;
        const sql = await readFile(new URL(`../migrations/${name}`, import.meta.url), 'utf8');
        await tx.query(sql);
        await tx.query('INSERT INTO schema_migrations(name) VALUES($1)', [name]);
        console.info(`Applied ${name}`);
    });
}
process.exit(0);
