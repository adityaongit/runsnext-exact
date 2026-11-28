import RunsnextCore
import RunsnextDesign
import XCTest

final class RowStatusTests: XCTestCase {
    func testBackendStatusesMapToOneGlyphEach() {
        XCTAssertEqual(RowStatus(status: "success"), .success)
        XCTAssertEqual(RowStatus(status: "failed"), .failed)
        XCTAssertEqual(RowStatus(status: "approval"), .onHold)
        XCTAssertEqual(RowStatus(status: "running"), .running)
        XCTAssertEqual(RowStatus(status: "queued"), .queued)
        XCTAssertEqual(RowStatus(status: "canceled"), .canceled)
        XCTAssertEqual(RowStatus(status: "something-new"), .neutral)
    }

    func testInProgressCoversRunningAndQueuedOnly() {
        XCTAssertTrue(RowStatus.running.isInProgress)
        XCTAssertTrue(RowStatus.queued.isInProgress)
        XCTAssertFalse(RowStatus.onHold.isInProgress)
    }
}
