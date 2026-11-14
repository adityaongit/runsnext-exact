import { database } from '../src/db.js';
import { migrations } from '../src/migrations.js';

const db = database();
await db.query('CREATE TABLE IF NOT EXISTS schema_migrations(name text PRIMARY KEY, applied_at timestamptz DEFAULT now())');
for (const migration of await migrations()) {
    await db.transaction(async tx => {
        await tx.query('LOCK TABLE schema_migrations IN EXCLUSIVE MODE');
        if ((await tx.query('SELECT name FROM schema_migrations WHERE name=$1', [migration.name])).rows.length) return;
        await tx.query(migration.sql);
        await tx.query('INSERT INTO schema_migrations(name) VALUES($1)', [migration.name]);
        console.info(`Applied ${migration.name}`);
    });
}
process.exit(0);
