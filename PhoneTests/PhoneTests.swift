import XCTest

/// Opens the iPhone app the way a person would. Runs against the built-in debug sample
/// without needing a live Board; pass TEST_RUNNER_ORIV_BOARD_PAIR="<address>|<code>" to test a real Board.
@MainActor final class PhoneTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-lock", "NO"]
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func scrollDown() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        start.press(forDuration: 0.05, thenDragTo: end)
        usleep(450_000)
    }

    private func keepScroll(_ name: String, swipes: Int = 2) {
        keep(name)
        for idx in 1...swipes {
            scrollDown()
            keep("\(name)-s\(idx)")
        }
    }

    private func launchSample(_ state: String, appearance: XCUIDevice.Appearance = .light) {
        XCUIDevice.shared.appearance = appearance
        app = XCUIApplication()
        app.launchArguments = ["-lock", "NO", "-sample", state]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20))
    }

    func testConnectScreen() throws {
        XCUIDevice.shared.appearance = .light
        app.launchArguments += ["-address", ""]
        app.launch()
        XCTAssertTrue(app.staticTexts["Connect to your Board"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Connect"].isEnabled)
        keep("connect-phone-light")
    }

    func testSampleScreens() throws {
        launchSample("normal", appearance: .light)
        XCTAssertTrue(app.staticTexts["Two things need you"].waitForExistence(timeout: 10))
        keepScroll("today-phone-light", swipes: 2)

        // Scroll back up and verify one-tap Publish -> Undo -> Publish
        app.swipeDown(); app.swipeDown()
        let publish = app.buttons["Publish"].firstMatch
        XCTAssertTrue(publish.waitForExistence(timeout: 5))
        publish.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(publish.waitForExistence(timeout: 5))

        // Chief tab, Chief settings, What the Chief knows
        app.tabBars.buttons["Chief"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Chief of staff"].waitForExistence(timeout: 10))
        keepScroll("chief-phone-light", swipes: 3)

        app.buttons["Chief settings"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Chief settings"].waitForExistence(timeout: 10))
        keepScroll("chief-settings-phone-light", swipes: 2)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.swipeUp()
        let knows = app.buttons["What the Chief knows"].firstMatch
        if !knows.waitForExistence(timeout: 3) { app.swipeUp() }
        knows.tap()
        XCTAssertTrue(app.staticTexts["What the Chief knows"].waitForExistence(timeout: 10))
        keepScroll("chief-knows-phone-light", swipes: 1)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Tasks tab
        app.tabBars.buttons["Tasks"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Waiting for you"].waitForExistence(timeout: 10))
        keepScroll("tasks-phone-light", swipes: 4)

        // Chat tab
        app.tabBars.buttons["Chat"].firstMatch.tap()
        XCTAssertTrue(
            app.textFields["Message"].firstMatch.waitForExistence(timeout: 10)
                || app.textViews["Message"].firstMatch.waitForExistence(timeout: 2)
                || app.buttons["Send"].firstMatch.exists
        )
        keep("chat-phone-light")

        // Projects tab -> Library, Machines, Project detail, New project
        app.tabBars.buttons["Projects"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["12 projects"].waitForExistence(timeout: 10))
        keepScroll("projects-phone-light", swipes: 2)
        app.swipeDown(); app.swipeDown()

        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Library"].waitForExistence(timeout: 10))
        keepScroll("library-phone-light", swipes: 2)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let machines = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Machines'")).firstMatch
        XCTAssertTrue(machines.waitForExistence(timeout: 10))
        machines.tap()
        XCTAssertTrue(app.staticTexts["Studio Mac is low on storage"].waitForExistence(timeout: 10))
        keepScroll("machines-phone-light", swipes: 1)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Catalog'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Catalog"].waitForExistence(timeout: 10))
        keepScroll("project-phone-light", swipes: 3)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["New project"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["New project"].waitForExistence(timeout: 10))
        keepScroll("new-project-phone-light", swipes: 1)
        app.buttons["Cancel"].firstMatch.tap()

        // Settings modal sheet from Today
        app.tabBars.buttons["Today"].firstMatch.tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10))
        keepScroll("settings-phone-light", swipes: 1)
        app.buttons["Done"].firstMatch.tap()

        // Dark mode pass (Today, Chief, Tasks, Chat, Project, Machines)
        XCUIDevice.shared.appearance = .dark
        XCTAssertTrue(app.staticTexts["Two things need you"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        keep("today-phone-dark")

        app.tabBars.buttons["Chief"].firstMatch.tap()
        app.swipeDown(); app.swipeDown()
        XCTAssertTrue(app.staticTexts["Chief of staff"].waitForExistence(timeout: 10))
        keep("chief-phone-dark")

        app.tabBars.buttons["Tasks"].firstMatch.tap()
        app.swipeDown(); app.swipeDown()
        XCTAssertTrue(app.staticTexts["Waiting for you"].waitForExistence(timeout: 10))
        keep("tasks-phone-dark")

        app.tabBars.buttons["Chat"].firstMatch.tap()
        XCTAssertTrue(
            app.textFields["Message"].firstMatch.waitForExistence(timeout: 10)
                || app.textViews["Message"].firstMatch.waitForExistence(timeout: 2)
                || app.buttons["Send"].firstMatch.exists
        )
        keep("chat-phone-dark")

        app.tabBars.buttons["Projects"].firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Catalog'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Catalog"].waitForExistence(timeout: 10))
        keep("project-phone-dark")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        machines.tap()
        XCTAssertTrue(app.staticTexts["Studio Mac is low on storage"].waitForExistence(timeout: 10))
        keep("machines-phone-dark")
    }

    func testSampleStates() throws {
        // Busy Today
        launchSample("busy", appearance: .light)
        XCTAssertTrue(app.staticTexts["Eight things need you"].waitForExistence(timeout: 10))
        keepScroll("today-busy-phone-light", swipes: 4)

        // Clear Today (Chief off)
        launchSample("clear", appearance: .light)
        XCTAssertTrue(app.staticTexts["Nothing needs you"].waitForExistence(timeout: 10))
        keepScroll("today-clear-phone-light", swipes: 2)

        // Chief off
        app.tabBars.buttons["Chief"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["A morning brief and suggested next steps"].waitForExistence(timeout: 10))
        keep("chief-off-phone-light")

        // Chief problem
        launchSample("chiefProblem", appearance: .light)
        app.tabBars.buttons["Chief"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing waiting for you."].waitForExistence(timeout: 10))
        keepScroll("chief-problem-phone-light", swipes: 1)

        // Today answers (light + expanded full + dark)
        launchSample("answers", appearance: .light)
        XCTAssertTrue(app.staticTexts["Five things need you"].waitForExistence(timeout: 10))
        let keep30 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Keep the last 30 days'")).firstMatch
        if keep30.waitForExistence(timeout: 5) { keep30.tap() }
        if app.buttons["Undo"].waitForExistence(timeout: 5) {
            app.buttons["Undo"].firstMatch.tap()
        }
        // Expand Show all 5 while Catalog is paused, then return to top and trigger Sending: Publish
        scrollDown()
        let showAll = app.buttons["Show all 5"].firstMatch
        if showAll.waitForExistence(timeout: 5) { showAll.tap() }
        app.swipeDown(); app.swipeDown()
        if app.buttons["Publish"].waitForExistence(timeout: 5) { app.buttons["Publish"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        keep("today-answers-phone-light")
        keepScroll("today-answers-phone-light-exp", swipes: 6)

        launchSample("answers", appearance: .dark)
        XCTAssertTrue(app.staticTexts["Five things need you"].waitForExistence(timeout: 10))
        if keep30.waitForExistence(timeout: 5) { keep30.tap() }
        if app.buttons["Undo"].waitForExistence(timeout: 5) {
            app.buttons["Undo"].firstMatch.tap()
            if app.buttons["Publish"].waitForExistence(timeout: 3) { app.buttons["Publish"].firstMatch.tap() }
        }
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        keep("today-answers-phone-dark")
    }

    func testEveryScreen() throws {
        XCUIDevice.shared.appearance = ProcessInfo.processInfo.environment["ORIV_BOARD_LOOK"] == "dark" ? .dark : .light
        guard let pair = ProcessInfo.processInfo.environment["ORIV_BOARD_PAIR"]?.split(separator: "|"), pair.count == 2 else { throw XCTSkip("No Board to visit") }
        app.launch()
        let address = app.textFields["Address"]
        if address.waitForExistence(timeout: 20) {
            address.tap()
            address.typeText(String(pair[0]))
            let code = app.textFields["Code"]
            code.tap()
            code.typeText(String(pair[1]))
            app.buttons["Connect"].tap()
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        for name in ["Today", "Chief", "Tasks", "Projects"] {
            app.tabBars.buttons[name].firstMatch.tap()
            sleep(1)
            keep(name)
        }
        app.tabBars.buttons["Today"].firstMatch.tap()
        app.swipeUp()
        sleep(1)
        keep("Today, further down")
        app.tabBars.buttons["Chat"].firstMatch.tap()
        XCTAssertTrue(app.textFields["Message"].firstMatch.waitForExistence(timeout: 10) || app.textViews["Message"].firstMatch.exists)
        sleep(2)
        keep("Chat")
        app.tabBars.buttons["Today"].firstMatch.tap()
        app.buttons["Settings"].firstMatch.tap()
        let another = app.buttons["Connect another device"].firstMatch
        if !another.waitForExistence(timeout: 3) || !another.isHittable { app.swipeUp() }
        another.tap()
        XCTAssertTrue(app.staticTexts["Code"].waitForExistence(timeout: 15))
        keep("Settings")
        app.buttons["Done"].firstMatch.tap()
        app.tabBars.buttons["Projects"].firstMatch.tap()
        app.buttons["Library"].firstMatch.tap()
        sleep(1)
        keep("Library")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Machines'")).firstMatch.tap()
        sleep(1)
        keep("Machines")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["New project"].firstMatch.tap()
        sleep(1)
        keep("New project")
        app.buttons["Cancel"].firstMatch.tap()
        XCUIDevice.shared.appearance = XCUIDevice.shared.appearance == .dark ? .light : .dark
        XCUIDevice.shared.press(.home)
        app.activate()
        sleep(2)
        keep("Other look")
    }
}
