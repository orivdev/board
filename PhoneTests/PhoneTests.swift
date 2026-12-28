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

    func testConnectScreen() throws {
        XCUIDevice.shared.appearance = .light
        app.launchArguments += ["-address", ""]
        app.launch()
        XCTAssertTrue(app.staticTexts["Connect to your Board"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Connect"].isEnabled)
        keep("connect-phone-light")
    }

    func testSampleScreens() throws {
        XCUIDevice.shared.appearance = .light
        app.launchArguments += ["-sample", "normal"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Two things need you"].waitForExistence(timeout: 10))
        keep("today-phone-light")

        // Verify one-tap quick answer starts 5-second Undo and Undo restores the buttons.
        let publish = app.buttons["Publish"].firstMatch
        XCTAssertTrue(publish.waitForExistence(timeout: 5))
        publish.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(publish.waitForExistence(timeout: 5))

        // Chief tab & subpages
        app.tabBars.buttons["Chief"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Chief of staff"].waitForExistence(timeout: 10))
        keep("chief-phone-light")

        // Tasks tab
        app.tabBars.buttons["Tasks"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Waiting for you"].waitForExistence(timeout: 10))
        keep("tasks-phone-light")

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
        keep("projects-phone-light")

        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Library"].waitForExistence(timeout: 10))
        keep("library-phone-light")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let machines = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Machines'")).firstMatch
        XCTAssertTrue(machines.waitForExistence(timeout: 10))
        machines.tap()
        XCTAssertTrue(app.staticTexts["Studio Mac is low on storage"].waitForExistence(timeout: 10))
        keep("machines-phone-light")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["New project"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["New project"].waitForExistence(timeout: 10))
        keep("new-project-phone-light")
        app.buttons["Cancel"].firstMatch.tap()

        // Settings sheet from Today
        app.tabBars.buttons["Today"].firstMatch.tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10))
        keep("settings-phone-light")
        app.buttons["Done"].firstMatch.tap()

        // Dark mode verification on Today, Chief, Tasks, Machines
        XCUIDevice.shared.appearance = .dark
        XCTAssertTrue(app.staticTexts["Two things need you"].waitForExistence(timeout: 10))
        keep("today-phone-dark")

        app.tabBars.buttons["Chief"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Chief of staff"].waitForExistence(timeout: 10))
        keep("chief-phone-dark")

        app.tabBars.buttons["Tasks"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Waiting for you"].waitForExistence(timeout: 10))
        keep("tasks-phone-dark")

        app.tabBars.buttons["Chat"].firstMatch.tap()
        XCTAssertTrue(
            app.textFields["Message"].firstMatch.waitForExistence(timeout: 10)
                || app.textViews["Message"].firstMatch.waitForExistence(timeout: 2)
                || app.buttons["Send"].firstMatch.exists
        )
        keep("chat-phone-dark")
    }

    func testSampleAnswers() throws {
        XCUIDevice.shared.appearance = .light
        app.launchArguments += ["-sample", "answers"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Five things need you"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        keep("today-answers-phone-light")

        XCUIDevice.shared.appearance = .dark
        XCTAssertTrue(app.staticTexts["Five things need you"].waitForExistence(timeout: 5))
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
