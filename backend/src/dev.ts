import { serve } from '@hono/node-server';
import { createApp } from './app.js';
import { database } from './db.js';
const app = createApp({ db: database() });
serve({ fetch: app.fetch, port: Number(process.env.PORT ?? 3000) });
