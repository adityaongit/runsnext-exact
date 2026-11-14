import { z } from 'zod';
import type { Database } from './storage.js';
import { one } from './storage.js';
import { hash, opaqueToken } from './crypto.js';
import { required } from './environment.js';
import { Connections } from './connections.js';
import { ApiError } from './types.js';

type Exchange = (code: string) => Promise<{ access_token: string; team_id?: string }>;
const callback = () => `${required('PUBLIC_BASE_URL')}/v1/connections/vercel/oauth/callback`;

async function exchangeCode(code: string) {
    const response = await fetch('https://api.vercel.com/v2/oauth/access_token', { method: 'POST',
        body: new URLSearchParams({ client_id: required('VERCEL_INTEGRATION_CLIENT_ID'), client_secret: required('VERCEL_INTEGRATION_CLIENT_SECRET'), code, redirect_uri: callback() }),
        signal: AbortSignal.timeout(15000) });
    if (!response.ok) throw new ApiError(502, 'oauth_failed', 'Vercel connection could not be completed.');
    return await response.json() as { access_token: string; team_id?: string };
}

export class VercelAuthorization {
    constructor(private db: Database, private connections: Connections, private exchange: Exchange = exchangeCode) {}

    async begin(accountId: string) {
        const state = opaqueToken();
        await this.db.query('INSERT INTO oauth_states(hash,account_id,expires_at) VALUES($1,$2,$3)', [hash(state), accountId, new Date(Date.now() + 600000)]);
        const url = new URL(`https://vercel.com/integrations/${encodeURIComponent(required('VERCEL_INTEGRATION_SLUG'))}/new`);
        url.searchParams.set('state', state);
        url.searchParams.set('redirect_uri', callback());
        return { url: url.toString() };
    }

    async complete(state: string, code: string | undefined, cancelled: boolean) {
        const owner = await one<{ account_id: string }>(this.db, 'DELETE FROM oauth_states WHERE hash=$1 AND expires_at>now() RETURNING account_id', [hash(state)]);
        if (!owner) throw new ApiError(400, 'invalid_oauth_state', 'This connection link expired. Start again in the app.');
        if (cancelled) return 'buildnotifier://oauth/complete?error=cancelled';
        const result = await this.exchange(z.string().min(1).max(4000).parse(code));
        if (!result.access_token) throw new ApiError(502, 'oauth_failed', 'Vercel did not provide an access token.');
        await this.connections.add(owner.account_id, 'vercel', result.access_token, result.team_id);
        return 'buildnotifier://oauth/complete';
    }
}
