import XCTest

/// Opens the iPhone app the way a person would. Give it a Board to visit with
/// TEST_RUNNER_ORIV_BOARD_PAIR="<address>|<code>"; without one, only the first screen is checked.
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
        app.launchArguments += ["-address", ""]
        app.launch()
        XCTAssertTrue(app.staticTexts["Connect to your Board"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Connect"].isEnabled)
        keep("connect")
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
        for name in ["Today", "Tasks", "Projects", "Machines"] {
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
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["New project"].firstMatch.tap()
        sleep(1)
        keep("New project")
        app.buttons["Cancel"].firstMatch.tap()
        app.scrollViews.firstMatch.buttons.element(boundBy: 0).tap()
        sleep(1)
        keep("Project")
        app.swipeUp()
        sleep(1)
        keep("Project, further down")
        app.segmentedControls.buttons["Tasks"].firstMatch.tap()
        sleep(1)
        keep("Project tasks")
        // The phone can change its look while the app is open, for example at sunset.
        XCUIDevice.shared.appearance = XCUIDevice.shared.appearance == .dark ? .light : .dark
        XCUIDevice.shared.press(.home)
        app.activate()
        sleep(2)
        keep("Other look")
    }
}
