import XCTest
@testable import RunsnextClient

final class ProductionBranchesTests: XCTestCase {
    func testPreferencesFromAnOlderServerFallBackToMainAndMasterAndStayOutOfTheCache() throws {
        let older = try APIJSON.decoder().decode(NotificationPreferences.self,
                                                 from: Data(#"{"success":true,"failure":true,"approval":false,"started":false}"#.utf8))
        XCTAssertNil(older.productionBranches)
        XCTAssertEqual(older.effectiveProductionBranches, ["main", "master"])
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: APIJSON.encoder().encode(older)) as? [String: Any])
        XCTAssertNil(encoded["productionBranches"])

        let current = try APIJSON.decoder().decode(NotificationPreferences.self,
                                                   from: Data(#"{"success":true,"failure":true,"approval":false,"started":false,"productionBranches":["trunk"]}"#.utf8))
        XCTAssertEqual(current.effectiveProductionBranches, ["trunk"])
        let cached = try APIJSON.decoder().decode(NotificationPreferences.self, from: APIJSON.encoder().encode(current))
        XCTAssertEqual(cached, current)
    }

    func testTypedTextSplitsOnCommasAndNewLinesAndShowsAsACommaList() {
        XCTAssertEqual(ProductionBranches.parse(" main, release/* ,\n*-prod,, "), ["main", "release/*", "*-prod"])
        XCTAssertEqual(ProductionBranches.parse("   "), [])
        XCTAssertEqual(ProductionBranches.text(["main", "release/*"]), "main, release/*")
    }

    func testRulesMatchTheServerAndNameThePattern() {
        let most = (0..<ProductionBranches.maxCount).map { "release-\($0)" }
        XCTAssertNil(ProductionBranches.problem(in: most))
        XCTAssertNil(ProductionBranches.problem(in: [String(repeating: "r", count: 250), "*", "release/*", "*-prod"]))

        let cases: [([String], String)] = [
            ([], "Add at least one production branch, such as main."),
            (most + ["one-more"], "Use 20 production branch patterns or fewer."),
            ([String(repeating: "r", count: 251)], "Keep each production branch pattern to 250 characters or fewer."),
            (["main", ""], "A production branch pattern is empty."),
            (["release/*/*"], "\"release/*/*\" has more than one *. Use a single * per pattern."),
            (["hot fix"], "\"hot fix\" can't contain spaces or any of these characters: ~ ^ : ? [ \\"),
            (["main~1"], "\"main~1\" can't contain spaces or any of these characters: ~ ^ : ? [ \\"),
            (["feature/[x]"], "\"feature/[x]\" can't contain spaces or any of these characters: ~ ^ : ? [ \\"),
            (["Main", "main"], "\"main\" is listed twice."),
        ]
        for (patterns, message) in cases {
            let problem = ProductionBranches.problem(in: patterns)
            XCTAssertEqual(problem.map(RunCopy.productionBranchProblem), message, "\(patterns)")
        }
    }

    func testWorkspaceSwapsPreferencesWithoutLosingTheRest() {
        let workspace = WorkspaceResponse(connections: [], projects: [], preferences: NotificationPreferences(), watchLimit: 7,
                                          repositories: RepositoriesResponse(items: [], updatedAt: .distantPast), armedBuildIds: ["b"])
        XCTAssertFalse(workspace.supportsProductionBranches)
        let replaced = workspace.replacing(preferences: NotificationPreferences(productionBranches: ["trunk"]))
        XCTAssertEqual(replaced.productionBranches, ["trunk"])
        XCTAssertTrue(replaced.supportsProductionBranches)
        XCTAssertEqual(replaced.watchLimit, 7)
        XCTAssertEqual(replaced.armedBuildIDSet, ["b"])
    }
}
