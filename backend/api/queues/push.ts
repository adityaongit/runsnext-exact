import { database } from '../../src/db.js';
import { deliverPush } from '../../src/notifications.js';
import { sendAPNs } from '../../src/apns.js';
import { workCallback } from '../../src/queue.js';

export const POST = workCallback(id => deliverPush(database(), id, sendAPNs));
export default { fetch: POST };
