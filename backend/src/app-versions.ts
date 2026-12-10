import { importPKCS8, SignJWT } from 'jose';
import released from '../app-versions.json' with { type: 'json' };
import type { Database } from './storage.js';
import { one } from './storage.js';

export interface ReleasedVersions {
    appStoreID: string;
    ios: string;
    macos: string;
    testFlight: { ios: string | null; macos: string | null };
}

export interface AppVersionsPayload {
    appStoreID: string;
    ios: { latestVersion: string; testFlightVersion?: string };
    macos: { latestVersion: string; testFlightVersion?: string };
}

export type TestFlightChannel = 'external' | 'internal' | 'any';

export interface AppStoreConnectConfig {
    issuerId: string;
    keyId: string;
    privateKey: string;
    channel: TestFlightChannel;
}

export type FetchAppVersions = (appStoreID: string, config: AppStoreConnectConfig) => Promise<ReleasedVersions>;

const ASC_BASE = 'https://api.appstoreconnect.apple.com/v1';
const CACHE_TTL_MS = 5 * 60 * 1000;
const numericVersion = /^\d+(\.\d+)*$/;

function platformVersions(latestVersion: string, testFlightVersion: string | null) {
    return testFlightVersion === null ? { latestVersion } : { latestVersion, testFlightVersion };
}

// Publish each version after its distribution channel makes it available.
export function appVersions({ appStoreID, ios, macos, testFlight }: ReleasedVersions = released): AppVersionsPayload {
    return {
        appStoreID,
        ios: platformVersions(ios, testFlight.ios),
        macos: platformVersions(macos, testFlight.macos),
    };
}

export function compareVersions(a: string, b: string): number {
    const left = a.split('.').map(Number);
    const right = b.split('.').map(Number);
    const length = Math.max(left.length, right.length);
    for (let index = 0; index < length; index += 1) {
        const diff = (left[index] ?? 0) - (right[index] ?? 0);
        if (diff !== 0) return diff;
    }
    return 0;
}

function highestVersion(versions: string[]): string | null {
    let best: string | null = null;
    for (const candidate of versions) {
        if (!numericVersion.test(candidate)) continue;
        if (best === null || compareVersions(candidate, best) > 0) best = candidate;
    }
    return best;
}

export function ascConfigFromEnv(env: NodeJS.ProcessEnv = process.env): AppStoreConnectConfig | null {
    const issuerId = env.ASC_ISSUER_ID?.trim();
    const keyId = env.ASC_KEY_ID?.trim();
    const privateKey = env.ASC_PRIVATE_KEY?.replace(/\\n/g, '\n').trim();
    if (!issuerId || !keyId || !privateKey) return null;
    const rawChannel = env.ASC_TESTFLIGHT_CHANNEL?.trim().toLowerCase();
    const channel: TestFlightChannel = rawChannel === 'internal' || rawChannel === 'any' ? rawChannel : 'external';
    return { issuerId, keyId, privateKey, channel };
}

async function ascToken(config: AppStoreConnectConfig) {
    const key = await importPKCS8(config.privateKey, 'ES256');
    return new SignJWT({})
        .setProtectedHeader({ alg: 'ES256', kid: config.keyId, typ: 'JWT' })
        .setIssuer(config.issuerId)
        .setAudience('appstoreconnect-v1')
        .setIssuedAt()
        .setExpirationTime('10m')
        .sign(key);
}

async function ascGet<T>(path: string, token: string): Promise<T> {
    const response = await fetch(`${ASC_BASE}${path}`, {
        headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
        signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error(`App Store Connect responded with ${response.status}`);
    return await response.json() as T;
}

interface ASCVersionResource {
    attributes?: { platform?: string; versionString?: string };
}

interface ASCBuildResource {
    relationships?: {
        preReleaseVersion?: { data?: { id?: string } | null };
        buildBetaDetail?: { data?: { id?: string } | null };
    };
}

interface ASCIncludedResource {
    type: string;
    id: string;
    attributes?: {
        platform?: string;
        version?: string;
        externalBuildState?: string;
        internalBuildState?: string;
    };
}

function isLiveInChannel(
    detail: { externalBuildState?: string; internalBuildState?: string } | undefined,
    channel: TestFlightChannel,
): boolean {
    if (!detail) return false;
    if (channel === 'internal') return detail.internalBuildState === 'IN_BETA_TESTING';
    if (channel === 'any') {
        return detail.externalBuildState === 'IN_BETA_TESTING' || detail.internalBuildState === 'IN_BETA_TESTING';
    }
    return detail.externalBuildState === 'IN_BETA_TESTING';
}

export async function fetchFromAppStoreConnect(
    appStoreID: string,
    config: AppStoreConnectConfig,
    fallback: ReleasedVersions = released,
): Promise<ReleasedVersions> {
    const token = await ascToken(config);
    const [storeResponse, buildsResponse] = await Promise.all([
        ascGet<{ data?: ASCVersionResource[] }>(
            `/apps/${encodeURIComponent(appStoreID)}/appStoreVersions?filter[appStoreState]=READY_FOR_SALE&fields[appStoreVersions]=platform,versionString&limit=10`,
            token,
        ),
        ascGet<{ data?: ASCBuildResource[]; included?: ASCIncludedResource[] }>(
            `/builds?filter[app]=${encodeURIComponent(appStoreID)}&filter[processingState]=VALID&filter[expired]=false&sort=-uploadedDate&limit=25&include=preReleaseVersion,buildBetaDetail&fields[builds]=version,uploadedDate,preReleaseVersion,buildBetaDetail&fields[preReleaseVersions]=version,platform&fields[buildBetaDetails]=externalBuildState,internalBuildState`,
            token,
        ),
    ]);

    const storeByPlatform: Record<'ios' | 'macos', string[]> = { ios: [], macos: [] };
    for (const item of storeResponse.data ?? []) {
        const version = item.attributes?.versionString;
        if (!version) continue;
        if (item.attributes?.platform === 'IOS') storeByPlatform.ios.push(version);
        if (item.attributes?.platform === 'MAC_OS') storeByPlatform.macos.push(version);
    }

    const preReleases = new Map<string, { platform?: string; version?: string }>();
    const betaDetails = new Map<string, { externalBuildState?: string; internalBuildState?: string }>();
    for (const item of buildsResponse.included ?? []) {
        if (item.type === 'preReleaseVersions') preReleases.set(item.id, item.attributes ?? {});
        if (item.type === 'buildBetaDetails') betaDetails.set(item.id, item.attributes ?? {});
    }

    const betaByPlatform: Record<'ios' | 'macos', string[]> = { ios: [], macos: [] };
    for (const build of buildsResponse.data ?? []) {
        const detailId = build.relationships?.buildBetaDetail?.data?.id;
        const preReleaseId = build.relationships?.preReleaseVersion?.data?.id;
        if (!detailId || !preReleaseId) continue;
        if (!isLiveInChannel(betaDetails.get(detailId), config.channel)) continue;
        const preRelease = preReleases.get(preReleaseId);
        if (!preRelease?.version) continue;
        if (preRelease.platform === 'IOS') betaByPlatform.ios.push(preRelease.version);
        if (preRelease.platform === 'MAC_OS') betaByPlatform.macos.push(preRelease.version);
    }

    const iosStore = highestVersion(storeByPlatform.ios) ?? fallback.ios;
    const macStore = highestVersion(storeByPlatform.macos) ?? fallback.macos;
    const iosBeta = highestVersion(betaByPlatform.ios);
    const macBeta = highestVersion(betaByPlatform.macos);

    return {
        appStoreID,
        ios: iosStore,
        macos: macStore,
        testFlight: {
            ios: iosBeta && compareVersions(iosBeta, iosStore) > 0 ? iosBeta : null,
            macos: macBeta && compareVersions(macBeta, macStore) > 0 ? macBeta : null,
        },
    };
}

export async function resolveAppVersions(
    db: Database,
    options: {
        now?: () => number;
        config?: AppStoreConnectConfig | null;
        fetcher?: FetchAppVersions;
        fallback?: ReleasedVersions;
        forceRefresh?: boolean;
    } = {},
): Promise<AppVersionsPayload> {
    const fallback = options.fallback ?? released;
    const config = options.config === undefined ? ascConfigFromEnv() : options.config;
    if (!config) return appVersions(fallback);

    const nowMs = (options.now ?? Date.now)();
    const cached = await one<{ payload: AppVersionsPayload; fetched_at: Date | string }>(
        db,
        'SELECT payload, fetched_at FROM app_version_cache WHERE app_store_id=$1',
        [fallback.appStoreID],
    );
    if (cached && !options.forceRefresh) {
        const ageMs = nowMs - new Date(cached.fetched_at).getTime();
        if (Number.isFinite(ageMs) && ageMs < CACHE_TTL_MS) return cached.payload;
    }

    try {
        const fetcher = options.fetcher ?? ((id, cfg) => fetchFromAppStoreConnect(id, cfg, fallback));
        const live = appVersions(await fetcher(fallback.appStoreID, config));
        await db.query(
            `INSERT INTO app_version_cache(app_store_id, payload, fetched_at)
             VALUES($1, $2::jsonb, $3)
             ON CONFLICT(app_store_id) DO UPDATE SET payload=EXCLUDED.payload, fetched_at=EXCLUDED.fetched_at`,
            [fallback.appStoreID, JSON.stringify(live), new Date(nowMs)],
        );
        return live;
    } catch (error) {
        console.warn('app_versions_sync_failed', { kind: error instanceof Error ? error.name : 'unknown' });
        return cached?.payload ?? appVersions(fallback);
    }
}
