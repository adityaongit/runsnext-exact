import RunsnextDesign
import XCTest

final class RunTextTests: XCTestCase {
    func testSubjectIsTheCommitMessagesFirstLine() {
        XCTAssertEqual(RunText.subject(of: "Bump version\n\nLonger body"), "Bump version")
        XCTAssertEqual(RunText.subject(of: "  Trim me  "), "Trim me")
        XCTAssertNil(RunText.subject(of: ""))
        XCTAssertNil(RunText.subject(of: nil))
    }
}
