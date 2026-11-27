// Branch patterns whose build-and-deploy runs ship to production rather than devnet.
// The apps match them with ProductionBranchMatcher: case-insensitive, an exact name or
// one * standing for any run of characters (release/*, *-prod). Keep these rules and
// messages in step with ProductionBranches and RunCopy in Packages/RunsnextClient.
export const defaultProductionBranches = ['main', 'master'];
export const maxProductionBranches = 20;
export const maxProductionBranchLength = 250;

// Characters git refuses in a branch name, plus whitespace and control characters.
const forbidden = /[\s~^:?[\\\u0000-\u001f\u007f]/;

export function productionBranchProblem(patterns: readonly string[]): string | undefined {
    if (patterns.length === 0) return 'Add at least one production branch, such as main.';
    if (patterns.length > maxProductionBranches) return `Use ${maxProductionBranches} production branch patterns or fewer.`;
    const seen = new Set<string>();
    for (const pattern of patterns) {
        if (!pattern) return 'A production branch pattern is empty.';
        if (pattern.length > maxProductionBranchLength) {
            return `Keep each production branch pattern to ${maxProductionBranchLength} characters or fewer.`;
        }
        if (forbidden.test(pattern)) return `"${pattern}" can't contain spaces or any of these characters: ~ ^ : ? [ \\`;
        if (pattern.split('*').length > 2) return `"${pattern}" has more than one *. Use a single * per pattern.`;
        const key = pattern.toLowerCase();
        if (seen.has(key)) return `"${pattern}" is listed twice.`;
        seen.add(key);
    }
    return undefined;
}
