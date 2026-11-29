import RunsnextClient
import RunsnextCore
import XCTest
@testable import RunsnextDesign

final class RunTrackTests: XCTestCase {
    private let passed: [RowStatus] = [.success, .success, .success]

    func testFinishedRunEndsOnItsGlyph() {
        let track = RunTrackModel(status: .success, jobs: passed + [.success, .success])
        XCTAssertEqual(track.headIndex, 4)
        XCTAssertEqual(track.before, [.init(status: .success, count: 4)])
        XCTAssertEqual(track.after, [])
        XCTAssertEqual(track.summary, "Job 5 of 5, Succeeded")
    }

    func testFailedRunStopsAtTheFailedJob() {
        let track = RunTrackModel(status: .failed, jobs: [.success, .success, .failed, .neutral, .neutral])
        XCTAssertEqual(track.headIndex, 2)
        XCTAssertEqual(track.before, [.init(status: .success, count: 2)])
        XCTAssertEqual(track.after, [.init(status: .neutral, count: 2)])
    }

    func testApprovalStopsAtTheGate() {
        let track = RunTrackModel(status: .onHold, jobs: [.success, .onHold, .neutral])
        XCTAssertEqual(track.headIndex, 1)
        XCTAssertEqual(track.summary, "Job 2 of 3, Needs approval")
    }

    func testRunningStopsAtTheFirstRunningJobAndKeepsParallelJobsColored() {
        let track = RunTrackModel(status: .running, jobs: [.success, .running, .running, .queued])
        XCTAssertEqual(track.headIndex, 1)
        XCTAssertEqual(track.after, [.init(status: .running, count: 1), .init(status: .queued, count: 1)])
    }

    func testRunningWithoutARunningJobStopsAtTheFirstUnfinishedOne() {
        let track = RunTrackModel(status: .queued, jobs: [.success, .neutral, .neutral])
        XCTAssertEqual(track.headIndex, 1)
    }

    func testRunWithoutJobsIsOneSegment() {
        let finished = RunTrackModel(status: .failed)
        XCTAssertEqual(finished.before, [.init(status: .failed, count: 1)])
        XCTAssertEqual(finished.after, [])
        XCTAssertEqual(finished.summary, "Failed")

        let going = RunTrackModel(status: .running)
        XCTAssertEqual(going.before, [])
        XCTAssertEqual(going.after, [.init(status: .running, count: 1)])
    }

    func testOneJobDrawsLikeNoJobs() {
        XCTAssertEqual(RunTrackModel(status: .success, jobs: [.success]).before, [.init(status: .success, count: 1)])
    }

    func testApprovalJobStatusReadsAsOnHold() {
        let build = BuildSummary(id: "b", projectId: "p", provider: .circleci, projectName: "API", branch: "main",
                                 status: "on_hold", commit: nil, author: nil, startedAt: nil, finishedAt: nil,
                                 updatedAt: Date(), url: nil, environment: nil, jobs: [
                                     BuildJob(id: "1", name: "Build", status: "success", approvalRequestId: nil),
                                     BuildJob(id: "2", name: "Hold", status: "approval", approvalRequestId: "r")
                                 ])
        XCTAssertEqual(RunTrackModel(build: build).headIndex, 1)
    }

    func testSegmentWidthsFillTheTrack() {
        let spans: [RunTrackModel.Span] = [.init(status: .success, count: 12), .init(status: .neutral, count: 17)]
        let widths = RunTrack.widths(for: spans, pieces: 2)
        let used = widths.reduce(0, +) + RunMetrics.statusColumn + RunMetrics.trackGap * 2
        XCTAssertEqual(used, RunMetrics.trackWidth, accuracy: 0.001)
        XCTAssertGreaterThan(widths[1], widths[0])
    }

    func testTallyCountsEachBranchOnceAndApprovalsFromTheirList() {
        XCTAssertTrue(RunTally().isEmpty)
        let tally = RunTally(needsYou: 1, running: 2, failing: 0, passing: 5)
        XCTAssertEqual(tally.spoken, "1 needs you, 2 running, 5 passing")
    }
}
