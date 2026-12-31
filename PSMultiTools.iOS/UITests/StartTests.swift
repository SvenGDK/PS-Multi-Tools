import XCTest

final class StartTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testStart() {
        let driver = AppDriver()
        XCTAssertTrue(driver.app.staticTexts["What do you want to do?"].waitForExistence(timeout: 20))
        for tab in ["Tools", "Downloads", "Activity", "Home"] {
            driver.app.tabBars.buttons[tab].firstMatch.exists ? driver.app.tabBars.buttons[tab].firstMatch.tap() : driver.button(tab).tap()
            driver.picture(tab, in: self)
        }
    }
}
