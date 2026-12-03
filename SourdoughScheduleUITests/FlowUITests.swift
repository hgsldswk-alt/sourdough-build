import XCTest

final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ language: String = "en", extra: [String] = []) {
        app = XCUIApplication()
        let locales = ["en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"]
        app.launchArguments = ["-seed", "-AppleLanguages", "(\(language))", "-AppleLocale", locales[language] ?? "en_US"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, scroll: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        _ = target.waitForExistence(timeout: scroll ? 2 : 7)
        if scroll {
            for _ in 0..<6 {
                if target.exists && target.isHittable { break }
                app.swipeUp()
            }
        }
        XCTAssertTrue(target.exists && target.isHittable, id, file: file, line: line)
        target.tap()
    }

    private func expectText(_ id: String, contains text: String) {
        let match = app.descendants(matching: .any).matching(identifier: id)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 7), "\(id) should show \(text)")
    }

    private func shot(_ name: String, screen: XCUIScreenshot? = nil) throws {
        let screenshot = screen ?? app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_SHOTS_DIR"] {
            do {
                let root = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try screenshot.pngRepresentation.write(to: root.appendingPathComponent(name + ".png"))
            } catch {
                add(XCTAttachment(string: "Use xcresult attachment: \(error)"))
            }
        }
    }

    func testReviewDemo() {
        let code = "SD1:" + Data(#"{"v":1,"name":"Sunday loaf","ingredients":[],"steps":[{"id":"bake","kind":"bake","minutes":45,"reminder":true}]}"#.utf8)
            .base64EncodedString()
        launch(extra: ["-recipe-code", code])
        tap("paywall.close")
        tap("home.new")
        tap("new.start")
        expectText("status.message", contains: "Bake started")
        XCTAssertTrue(element("home.countdown").waitForExistence(timeout: 7))

        tap("home.complete.feed", scroll: true)
        expectText("status.message", contains: "Step completed")
        tap("home.undo")
        expectText("status.message", contains: "Last change undone")
        XCTAssertTrue(element("home.complete.feed").isEnabled)

        tap("home.adjust")
        tap("adjust.later")
        expectText("status.message", contains: "Schedule adjusted")
        XCTAssertTrue(element("home.difference").waitForExistence(timeout: 7))
        tap("tab.schedule")
        XCTAssertTrue(element("schedule.gantt").waitForExistence(timeout: 7))

        tap("tab.recipes")
        tap("recipes.temperature")
        tap("temperature.increase")
        XCTAssertTrue(element("temperature.remaining").waitForExistence(timeout: 7))
        tap("temperature.apply")
        expectText("status.message", contains: "Temperature adjustment applied")

        tap("recipes.add")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 7))
        tap("paywall.continue")
        tap("recipes.import")
        tap("code.preview")
        expectText("code.preview-recipe", contains: "Sunday loaf")
        tap("code.close")

        tap("tab.home")
        tap("home.share")
        XCTAssertTrue(element("share.preview").waitForExistence(timeout: 7))
        expectText("share.dimensions", contains: "1080")
        XCTAssertTrue(element("share.send").exists)
    }

    func testStoreScreenshots() throws {
        for language in ["en", "zh-Hans", "zh-Hant", "ja"] {
            launch(language, extra: ["-skip-first-paywall", "-store-shots"])
            XCTAssertTrue(element("home.countdown").waitForExistence(timeout: 7))
            try shot("store-\(language)-" + "01-home")

            tap("tab.schedule")
            XCTAssertTrue(element("schedule.gantt").waitForExistence(timeout: 7))
            try shot("store-\(language)-" + "02-schedule")

            tap("tab.recipes")
            XCTAssertTrue(element("recipes.temperature").waitForExistence(timeout: 7))
            try shot("store-\(language)-" + "03-recipes")

            tap("tab.home")
            tap("home.adjust")
            XCTAssertTrue(element("adjust.oven").waitForExistence(timeout: 7))
            try shot("store-\(language)-" + "04-adjust")
            tap("adjust.close")

            tap("home.share")
            XCTAssertTrue(element("share.preview").waitForExistence(timeout: 7))
            try shot("store-\(language)-" + "05-share")
            app.terminate()
        }
    }

    func testPaidScreenshot() throws {
        launch(extra: ["-store-shots", "-paywall"])
        expectText("paywall.buy", contains: "US$2.99")
        try shot("paid-01-paywall")
    }
}
