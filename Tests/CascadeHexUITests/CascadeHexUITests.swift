import XCTest

@MainActor
final class CascadeHexUITests: XCTestCase {
    func testHumanCanSeedAnEmptyHex() async {
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        let firstHex = app.buttons["hex-0"]
        XCTAssertTrue(firstHex.waitForExistence(timeout: 5))
        firstHex.tap()

        let cyanScore = app.staticTexts["score-0"]
        XCTAssertTrue(cyanScore.waitForExistence(timeout: 2))
        for _ in 0..<30 where cyanScore.label != "1" {
            try? await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(cyanScore.label, "1")
    }

    func testCaptureAppStoreScreenshots() throws {
        #if APPSTORE_SCREENSHOTS
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        let newGame = app.buttons["New Game"]
        XCTAssertTrue(newGame.waitForExistence(timeout: 5))
        newGame.tap()
        XCTAssertTrue(app.navigationBars["New Game"].waitForExistence(timeout: 2))
        Thread.sleep(forTimeInterval: 0.4)
        attachScreenshot(named: "02-make-every-match-your-own")

        app.buttons["Start"].tap()

        for index in [0, 1, 2, 3, 4, 5] {
            let hex = app.buttons["hex-\(index)"]
            XCTAssertTrue(hex.waitForExistence(timeout: 2))
            hex.tap()
            Thread.sleep(forTimeInterval: 0.8)
        }
        attachScreenshot(named: "01-one-move-changes-everything")

        app.swipeUp()
        let howToPlay = app.buttons["How to play"]
        XCTAssertTrue(howToPlay.waitForExistence(timeout: 2))
        howToPlay.tap()
        XCTAssertTrue(app.staticTexts["Be the last color with orbs."].waitForExistence(timeout: 2))
        Thread.sleep(forTimeInterval: 0.3)
        attachScreenshot(named: "03-simple-rules-deep-strategy")
        #else
        throw XCTSkip("App Store screenshot capture is opt-in.")
        #endif
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
