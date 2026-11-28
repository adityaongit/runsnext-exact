import XCTest

@MainActor
final class NativeFlowTests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app.terminate()
    }

    func testProjectNavigationAndSearchRecovery() {
        launch()
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: 60))
        let project = projectLink(named: "API")
        reveal(project)
        project.tap()
        XCTAssertTrue(app.navigationBars["Project details"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["runPipeline"].exists)
        attachScreenshot("Project details")

        app.navigationBars["Project details"].buttons["Projects"].tap()
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: 15))
        let search = app.searchFields.firstMatch
        if !search.exists || !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        search.typeText("no-project-matches-910f\n")
        XCTAssertTrue(app.staticTexts["No matching projects"].waitForExistence(timeout: 15))
        let clear = app.buttons["Clear search and filters"]
        reveal(clear)
        clear.tap()
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["No matching projects"].exists)
        attachScreenshot("Projects after clearing search")
    }

    func testDemoScenarioChangesRefreshDetailsAndResetInvalidRoutes() {
        launch(screen: "build-detail", controls: true)
        XCTAssertTrue(app.navigationBars["Run details"].waitForExistence(timeout: 60))
        let scenarios = app.segmentedControls.firstMatch
        XCTAssertTrue(scenarios.waitForExistence(timeout: 15))
        scenarios.buttons["Worst case"].tap()

        let finalJob = app.staticTexts["Validate post-deployment health checks for all merchant regions"]
        reveal(finalJob)
        XCTAssertTrue(finalJob.isHittable)
        attachScreenshot("Worst case workflow jobs")

        scenarios.buttons["Empty"].tap()
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["No watched projects"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.navigationBars["Run details"].exists)
        attachScreenshot("Empty scenario after route reset")

        scenarios.buttons["One"].tap()
        let project = projectLink(named: "API")
        reveal(project)
        XCTAssertFalse(app.staticTexts["No watched projects"].exists)
        project.tap()
        XCTAssertTrue(app.navigationBars["Project details"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["runPipeline"].exists)
        attachScreenshot("One project scenario")
    }

    func testDuplicateProjectSelectionKeepsRepositoryAndConnectionIdentity() {
        launch(scenario: "worst", screen: "deploy")
        XCTAssertTrue(app.navigationBars["Run pipeline"].waitForExistence(timeout: 60))
        let europeRepository = "northwind-financial-services / merchant-operations-console-europe"
        let europeConnection = "Northwind Financial Services — Platform Engineering"
        let asiaRepository = "northwind-asia-platform / merchant-operations-console"
        let asiaConnection = "Northwind Financial Services — Asia Pacific Engineering"

        openProjectPicker(repository: europeRepository, connection: europeConnection)
        let europe = projectOption(repository: europeRepository, connection: europeConnection)
        let asia = projectOption(repository: asiaRepository, connection: asiaConnection)
        europe.tap()
        XCTAssertTrue(app.navigationBars["Run pipeline"].waitForExistence(timeout: 15))

        openProjectPicker(repository: asiaRepository, connection: asiaConnection)
        asia.tap()
        XCTAssertTrue(app.navigationBars["Run pipeline"].waitForExistence(timeout: 15))
        let review = app.buttons["Review pipeline"]
        reveal(review)
        review.tap()
        let confirmation = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@",
            "Repository: \(asiaRepository)", "Connection: \(asiaConnection)"
        )).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 15))
        attachScreenshot("Duplicate project selection confirmation")
    }

    func testDashboardNamesTheGateBeforeApprovingOrDeploying() {
        launch(scenario: "team")
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: 60))

        let approve = app.buttons["Approve web-app release/web-3.8"]
        reveal(approve)
        approve.tap()
        XCTAssertTrue(app.staticTexts["Approve hold-for-release?"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.navigationBars["Run details"].exists, "the Approve button must not open the run")
        attachScreenshot("Approve confirmation")
        dismissDialog(titled: "Approve hold-for-release?")

        let deploy = app.buttons["Deploy release/2.15 to sigma"]
        reveal(deploy)
        deploy.tap()
        XCTAssertTrue(app.staticTexts["Deploy release/2.15 to sigma?"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.navigationBars["Run details"].exists, "the Deploy button must not open the run")
        attachScreenshot("Deploy hold confirmation")
        dismissDialog(titled: "Deploy release/2.15 to sigma?")

        let project = projectLink(named: "payments-api")
        reveal(project)
        attachScreenshot("Repository sections")
        project.tap()
        XCTAssertTrue(app.navigationBars["Project details"].waitForExistence(timeout: 15))
    }

    private func launch(scenario: String = "demo", screen: String? = nil, controls: Bool = false) {
        app.launchArguments = ["--demo", "--demo-data", scenario, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if let screen { app.launchArguments += ["--screenshot-screen", screen] }
        if controls { app.launchArguments.append("--demo-controls") }
        app.launch()
    }

    /// On iPhone a confirmation dialog is a popover with no Cancel button; tapping outside closes it.
    private func dismissDialog(titled title: String) {
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            let region = app.otherElements["PopoverDismissRegion"]
            if region.exists { region.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap() }
        }
        let gone = NSPredicate(format: "exists == false")
        let closed = expectation(for: gone, evaluatedWith: app.staticTexts[title])
        wait(for: [closed], timeout: 10)
        XCTAssertFalse(app.staticTexts[title].exists)
    }

    private func projectLink(named name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", name, "CircleCI")).firstMatch
    }

    private func openProjectPicker(repository: String, connection: String) {
        let picker = app.buttons.matching(NSPredicate(
            format: "label == %@ OR label BEGINSWITH %@", "Project", "Project,"
        )).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        picker.tap()
        attachScreenshot("Project picker after opening")
        reveal(projectOption(repository: repository, connection: connection))
    }

    private func projectOption(repository: String, connection: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@ AND label CONTAINS %@",
            "Operations", repository, connection
        )).firstMatch
    }

    private func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        let isReachable = element.exists && element.isHittable
        if !isReachable {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Unreachable content accessibility hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
        XCTAssertTrue(isReachable, "Expected content to be reachable by scrolling", file: file, line: line)
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
