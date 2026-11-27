import Foundation

/// Branch patterns whose `build-and-deploy` runs ship to production, so the apps do not show
/// them as devnet deploys or holds. Matching is `ProductionBranchMatcher`'s: case-insensitive,
/// an exact name or one `*` for any run of characters. The server checks the same rules in
/// backend/src/production-branches.ts and words its errors the way `RunCopy` does.
public enum ProductionBranches {
    /// What a server without the setting, or an account that never changed it, uses.
    public static let defaults = ["main", "master"]
    public static let maxCount = 20
    public static let maxLength = 250

    private static let forbidden = CharacterSet.whitespacesAndNewlines
        .union(.controlCharacters)
        .union(CharacterSet(charactersIn: "~^:?[\\"))

    public enum Problem: Equatable, Sendable {
        case empty
        case tooMany
        case tooLong
        case blank
        case invalidCharacter(String)
        case multipleWildcards(String)
        case duplicate(String)
    }

    /// The patterns in what someone typed. Commas or new lines separate them, and the spaces
    /// around each one are not part of it.
    public static func parse(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The patterns as the settings field shows them.
    public static func text(_ patterns: [String]) -> String {
        patterns.joined(separator: ", ")
    }

    /// The first rule the patterns break, in the order the server checks them.
    public static func problem(in patterns: [String]) -> Problem? {
        if patterns.isEmpty { return .empty }
        if patterns.count > maxCount { return .tooMany }
        var seen = Set<String>()
        for pattern in patterns {
            if pattern.isEmpty { return .blank }
            if pattern.utf16.count > maxLength { return .tooLong }
            if pattern.unicodeScalars.contains(where: forbidden.contains) { return .invalidCharacter(pattern) }
            if pattern.filter({ $0 == "*" }).count > 1 { return .multipleWildcards(pattern) }
            if !seen.insert(pattern.lowercased()).inserted { return .duplicate(pattern) }
        }
        return nil
    }
}
