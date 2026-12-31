import XCTest

/// The windows of the tools. They have to come on every page of a tool, also when it is open in two entries of the main menu.
final class WindowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testToolInTwoEntries() {
        let driver = AppDriver()
        for name in ["Tools", "Home"] {
            choose(name, driver)
            driver.openInRunningApp("ps2.memorycard")
            checkWindow(name, driver)
        }
        for name in ["Tools", "Home"] {
            choose(name, driver)
            checkWindow("\(name) again", driver)
        }
    }

    /// One tap keeps the open page of the entry.
    @MainActor
    private func choose(_ name: String, _ driver: AppDriver) {
        let bar = driver.app.tabBars.buttons[name].firstMatch
        (bar.exists ? bar : driver.button(name)).tap()
    }

    @MainActor
    private func checkWindow(_ place: String, _ driver: AppDriver) {
        let window = driver.app.navigationBars["New memory card image"]
        driver.tap("New image")
        XCTAssertTrue(window.waitForExistence(timeout: 10), "\(place): the window does not open.")
        driver.picture(place, in: self)
        window.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(window.waitForNonExistence(timeout: 10), "\(place): the window does not close.")
    }
}
