import { createApp } from '../src/app.js';
import { database } from '../src/db.js';
// Lazy initialization allows build/inspection without production credentials.
export default { fetch: (request: Request) => createApp({ db: database() }).fetch(request) };
