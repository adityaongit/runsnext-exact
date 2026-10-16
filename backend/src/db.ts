import { neonConfig, Pool } from '@neondatabase/serverless';
import ws from 'ws';

export interface Query {
    query<T = Record<string, unknown>>(sql: string, values?: unknown[]): Promise<{ rows: T[] }>;
}
export interface Database extends Query {
    transaction<T>(body: (tx: Query) => Promise<T>): Promise<T>;
}
let pool: Pool | undefined;
export function database(): Database {
    if (!pool) {
        if (!process.env.DATABASE_URL) throw new Error('DATABASE_URL is required');
        neonConfig.webSocketConstructor = ws;
        pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 4 });
    }
    const current = pool;
    return {
        query: async <T>(sql: string, values?: unknown[]) => ({ rows: (await current.query(sql, values)).rows as T[] }),
        transaction: async body => {
            const client = await current.connect();
            try {
                await client.query('BEGIN');
                const result = await body(client);
                await client.query('COMMIT');
                return result;
            } catch (error) {
                await client.query('ROLLBACK');
                throw error;
            } finally { client.release(); }
        },
    };
}
export async function one<T>(db: Query, sql: string, values: unknown[] = []): Promise<T | undefined> {
    return (await db.query<T>(sql, values)).rows[0];
}
