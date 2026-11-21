import { createApp } from '../src/app.js';
import { database } from '../src/db.js';
import { pollPolicy } from '../src/monitor.js';
import { HTTPProviders } from '../src/providers.js';
import { enqueue } from '../src/queue.js';
// Lazy initialization allows build/inspection without production credentials.
export default { fetch: (request: Request) => createApp({ db: database(), enqueue,
    providers: new HTTPProviders(fetch, Date.now() + pollPolicy.deadlineMilliseconds) }).fetch(request) };
