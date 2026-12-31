import XCTest

/// Opens every page of the app and looks for pages that are empty, end the app or do not fit the screen.
final class TourTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    private func tour(_ name: String, language: String? = nil, arguments: [String] = [], checksTitles: Bool = true) {
        let driver = AppDriver(language: language, arguments: arguments)
        XCTAssertTrue(driver.app.wait(for: .runningForeground, timeout: 20))
        driver.picture("\(name) start", in: self)
        for (id, title) in ToolList.all {
            driver.open(id)
            let bar = checksTitles ? driver.app.navigationBars[title].firstMatch : driver.app.navigationBars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 8), "\(id): the page does not open.")
            XCTAssertEqual(driver.app.state, .runningForeground, "\(id): the app has ended.")
            driver.picture("\(name) \(id)", in: self)
        }
    }

    @MainActor
    func testUpright() {
        XCUIDevice.shared.orientation = .portrait
        tour("upright")
    }

    @MainActor
    func testTurned() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        tour("turned")
    }

    @MainActor
    func testArabic() { tour("arabic", language: "ar", checksTitles: false) }

    @MainActor
    func testGerman() { tour("german", language: "de", checksTitles: false) }

    @MainActor
    func testLargeText() { tour("large text", arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]) }

    /// The pages outside of the tools.
    @MainActor
    func testMainPages() {
        for theme in ["midnight", "graphite", "deepBlue", "light"] {
            let driver = AppDriver(arguments: ["-Theme", theme])
            driver.picture("\(theme) home", in: self)
            driver.app.swipeUp()
            driver.picture("\(theme) home below", in: self)
            for tab in ["Tools", "Downloads", "Activity"] {
                driver.tab(tab)
                driver.picture("\(theme) \(tab)", in: self)
            }
            driver.tab("Home")
            driver.button("Settings").tap()
            XCTAssertTrue(driver.app.navigationBars["Settings"].waitForExistence(timeout: 5))
            driver.picture("\(theme) settings", in: self)
            driver.tap("About PS Multi Tools")
            XCTAssertTrue(driver.app.navigationBars["About"].waitForExistence(timeout: 5))
            driver.picture("\(theme) about", in: self)
        }
    }

    @MainActor
    func testConsolesAndGuides() {
        let driver = AppDriver()
        for console in ["PlayStation 5", "PlayStation 4", "PlayStation 3", "PlayStation 2", "PlayStation Portable", "PlayStation Vita"] {
            driver.tab("Home")
            driver.button("Search tools, downloads and consoles").tap()
            let field = driver.app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(console)
            driver.app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", console)).firstMatch.tap()
            XCTAssertTrue(driver.app.staticTexts[console].waitForExistence(timeout: 5), console)
            driver.picture(console, in: self)
        }
    }
}
