import released from '../app-versions.json' with { type: 'json' };

interface ReleasedVersions {
    appStoreID: string;
    ios: string;
    macos: string;
    testFlight: { ios: string | null; macos: string | null };
}

function platformVersions(latestVersion: string, testFlightVersion: string | null) {
    return testFlightVersion === null ? { latestVersion } : { latestVersion, testFlightVersion };
}

// Publish each version after its distribution channel makes it available.
export function appVersions({ appStoreID, ios, macos, testFlight }: ReleasedVersions = released) {
    return {
        appStoreID,
        ios: platformVersions(ios, testFlight.ios),
        macos: platformVersions(macos, testFlight.macos),
    };
}
