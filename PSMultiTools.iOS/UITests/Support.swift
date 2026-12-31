import XCTest

/// Starts the app and finds its parts. The texts are the English ones.
@MainActor
struct AppDriver {
    let app = XCUIApplication()

    /// - Parameters:
    ///   - picks: Files that the next pickers return, one list for each picker. Paths without / at the start are below the folder of the app.
    ///   - language: Code of a language such as "de".
    init(picks: [[String]] = [], isFresh: Bool = true, language: String? = nil, arguments: [String] = []) {
        app.launchArguments = ["-KeepAwake", "-NoNotifications"] + arguments
        if isFresh { app.launchArguments.append("-FreshStart") }
        if !picks.isEmpty { app.launchArguments += ["-Pick", picks.map { $0.joined(separator: "|") }.joined(separator: ";")] }
        app.launchArguments += ["-AppleLanguages", "(\(language ?? "en"))", "-ChosenLanguage", language ?? "en"]
        app.launch()
    }

    /// Opens the page of a tool.
    /// Starts the app again with this tool.
    func open(_ tool: String) { app.open(Self.address(tool)) }

    /// The running app opens the tool in the present entry of the main menu, as after a tap on a link.
    func openInRunningApp(_ tool: String) { XCUIDevice.shared.system.open(Self.address(tool)) }

    private static func address(_ tool: String) -> URL { URL(string: "psmultitools://tool/\(tool)")! }

    var title: String { app.navigationBars.firstMatch.identifier }

    /// Buttons with a second line have the label "Title, second line".
    func button(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", label, label + ", ")).firstMatch }

    /// Chooses an entry of the main menu. It stands at the bottom, at the side or at the top, depending on the device.
    func tab(_ name: String) {
        let bar = app.tabBars.buttons[name].firstMatch
        let tab = bar.exists ? bar : button(name)
        tab.tap()
        // A second tap goes back to the first page of the entry.
        if !app.navigationBars.firstMatch.exists || app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.exists { tab.tap() }
    }

    /// Taps a button and scrolls to it first when it is outside of the screen.
    func tap(_ label: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        let button = button(label)
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "The button \(label) is missing.", file: file, line: line)
        var tries = 0
        while !button.isHittable && tries < 12 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        button.tap()
    }

    /// The text of the result card. Waits for the end of the job.
    func result(timeout: TimeInterval = 60, file: StaticString = #filePath, line: UInt = #line) -> String {
        let text = app.staticTexts["result"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: timeout), "The job has no result after \(timeout) s.", file: file, line: line)
        return text.exists ? text.label : ""
    }

    /// Keeps a picture of the screen in the report.
    func picture(_ name: String, in test: XCTestCase) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}
