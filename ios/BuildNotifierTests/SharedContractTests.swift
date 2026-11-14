import XCTest
import BuildNotifierCore
#if canImport(BuildNotifier)
@testable import BuildNotifier
#else
@testable import BuildNotifierClient
#endif

final class SharedContractTests: XCTestCase {
    func testCanonicalApprovalAndLegacyProviderStatesShareLifecycleSemantics() {
        XCTAssertTrue(BuildStatus(from: "approval").isPending)
        XCTAssertTrue(BuildStatus(from: "on_hold").isPending)
        XCTAssertFalse(BuildStatus(from: "approval").isTerminal)
        XCTAssertTrue(BuildStatus(from: "queued").isRunning)
        XCTAssertTrue(BuildStatus(from: "infrastructure_fail").isFailure)
        XCTAssertEqual(BuildStatus(from: "future_status"), .unknown)
    }

    func testProjectListReadsServerWatchLimitAndAcceptsOlderResponses() throws {
        let current = try APIJSON.decoder().decode(ProjectListResponse.self, from: Data(#"{"items":[],"watchLimit":7}"#.utf8))
        let previous = try APIJSON.decoder().decode(ProjectListResponse.self, from: Data(#"{"items":[]}"#.utf8))
        XCTAssertEqual(current.watchLimit, 7)
        XCTAssertNil(previous.watchLimit)
    }

    func testAPIDatesAcceptBothServerTimestampFormatsAndRejectInvalidValues() throws {
        struct Timestamp: Decodable { let date: Date }
        let fractional = try APIJSON.decoder().decode(Timestamp.self, from: Data(#"{"date":"2026-10-16T08:02:01.250Z"}"#.utf8))
        let whole = try APIJSON.decoder().decode(Timestamp.self, from: Data(#"{"date":"2026-10-16T08:02:01Z"}"#.utf8))
        XCTAssertEqual(fractional.date.timeIntervalSince(whole.date), 0.25, accuracy: 0.001)
        XCTAssertThrowsError(try APIJSON.decoder().decode(Timestamp.self, from: Data(#"{"date":"not-a-date"}"#.utf8)))
    }
}
