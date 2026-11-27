// Drains messages published to the pre-rename build-notifier-polls topic. Vercel allows one queue trigger per function.
// Remove one day after the rename deploys, once the longest message retention (push, 24 hours) has passed.
export { POST, default } from './poll.js';
