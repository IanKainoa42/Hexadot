import XCTest

@MainActor
final class CascadeHexUITests: XCTestCase {
    func testVerifiedPurchaseNeverShowsBuyAgainPrompt() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-show-paywall"]
        app.launch()

        XCTAssertTrue(app.staticTexts["FULL GAME UNLOCKED"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Continue Playing"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Unlock for")).firstMatch.exists)
    }

    func testFourPlayerCreateGameKeepsAISeatControlsVisible() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()

        XCTAssertTrue(app.buttons["New Game"].waitForExistence(timeout: 5))
        app.buttons["New Game"].tap()
        XCTAssertTrue(app.navigationBars["Create Game"].waitForExistence(timeout: 5))
        app.buttons["4"].tap()

        for seat in 1...3 {
            let control = app.segmentedControls["seat-\(seat)-ai-control"]
            XCTAssertTrue(control.exists, "seat \(seat) must be configurable")
            XCTAssertTrue(control.isHittable, "seat \(seat) must be visible without scrolling")
        }
    }

    func testTwoPlayerHumanSeatOffersGameCenterInvite() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()

        XCTAssertTrue(app.buttons["New Game"].waitForExistence(timeout: 5))
        app.buttons["New Game"].tap()
        XCTAssertTrue(app.navigationBars["Create Game"].waitForExistence(timeout: 5))
        let opponentAI = app.segmentedControls["seat-1-ai-control"]
        XCTAssertTrue(opponentAI.waitForExistence(timeout: 2))
        opponentAI.buttons["Human"].tap()

        let invite = app.buttons["invite-game-center"]
        XCTAssertTrue(invite.waitForExistence(timeout: 2))
        XCTAssertTrue(invite.isHittable)
        invite.tap()

        XCTAssertTrue(app.alerts["Game Center"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Game Center authentication skipped for UI testing."].exists)
    }

    func testActiveOnlineBoardShowsEveryGameCenterSeatName() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-unlock-full-game", "-preview-online-seats"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Jamie"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Morgan"].exists)
        XCTAssertTrue(app.staticTexts["Open seat"].exists)
        XCTAssertFalse(app.staticTexts["Rose"].exists)
    }

    func testMyGamesMakesPlayerCountResumeAndChatObvious() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-unlock-full-game", "-preview-multiplayer-hub"]
        app.launch()

        XCTAssertTrue(app.navigationBars["My Games"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Find a 1 vs 1 Game"].exists)
        XCTAssertTrue(app.buttons["Jamie, Your move, Active now"].exists)

        app.buttons["3 Players"].tap()
        XCTAssertTrue(app.buttons["Find a 3-Player Game"].waitForExistence(timeout: 2))

        app.buttons["Chat with Jamie"].tap()
        XCTAssertTrue(app.navigationBars["Jamie"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Nice cascade. I almost missed that corner."].exists)
        XCTAssertTrue(app.otherElements["match-chat-field"].exists || app.textFields["match-chat-field"].exists)
    }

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

    /// Captures the App Store shot list. Every board comes from `ScreenshotScenario`,
    /// so the same run produces the same pixels on every machine.
    func testCaptureAppStoreScreenshots() throws {
        #if APPSTORE_SCREENSHOTS
        // 1. A primed board with a 28-burst chain waiting under the gold hint ring.
        let primed = launch(seeding: "cascade")
        attachScreenshot(named: "01-one-tap-flips-the-board", from: primed)

        // 2. The same board mid-cascade. Scenario runs at Calm speed (300ms waves),
        //    so a short sleep after the tap lands while orbs are still in flight.
        tapHintedHex(in: primed)
        Thread.sleep(forTimeInterval: 0.22)
        attachScreenshot(named: "02-chains-you-can-watch-detonate", from: primed)
        primed.terminate()

        // 3. The instant after a 29-burst chain — status line does the bragging.
        let chain = launch(seeding: "big-chain")
        attachScreenshot(named: "03-twenty-nine-burst-chain", from: chain)
        chain.terminate()

        // 4. Momentum moves: a frozen hex, a wall, and Catalyst armed.
        let momentum = launch(seeding: "momentum")
        attachScreenshot(named: "04-five-ways-to-bend-a-turn", from: momentum)
        momentum.terminate()

        // 5. Brittle terrain — the board itself is falling apart.
        let brittle = launch(seeding: "brittle")
        attachScreenshot(named: "05-the-board-breaks-as-you-play", from: brittle)
        brittle.terminate()

        // 6. Four colours fighting over the large board.
        let four = launch(seeding: "four-player")
        attachScreenshot(named: "06-up-to-four-players", from: four)
        four.terminate()

        // 7. Victory overlay glowing over the winning board.
        let victory = launch(seeding: "victory")
        XCTAssertTrue(victory.staticTexts["CYAN WINS"].waitForExistence(timeout: 3))
        attachScreenshot(named: "07-take-the-whole-board", from: victory)
        victory.terminate()
        #else
        throw XCTSkip("App Store screenshot capture is opt-in.")
        #endif
    }

    #if APPSTORE_SCREENSHOTS
    private func launch(seeding scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        // Sound and music off: the capture does not need audio, and starting the
        // engine only adds a way for a headless run to fail.
        app.launchArguments = [
            "-ui-testing", "-seed-board", scenario,
            "-soundEnabled", "0", "-musicEnabled", "0",
        ]
        app.launch()
        // Wait for any hex, not `hex-0` specifically: collapsed cells render no button
        // at all, and on the brittle board index 0 is one of the voids.
        let anyHex = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "hex-")).firstMatch
        XCTAssertTrue(anyHex.waitForExistence(timeout: 10), "board never appeared for \(scenario)")
        Thread.sleep(forTimeInterval: 0.5)
        return app
    }

    /// Taps the hex the in-game hint points at — the one that lights the big chain.
    /// `refreshHint` picks it with `randomized: false`, so it is the same hex every run.
    private func tapHintedHex(in app: XCUIApplication) {
        let hinted = app.buttons.matching(NSPredicate(format: "value == %@", "hinted")).firstMatch
        XCTAssertTrue(hinted.waitForExistence(timeout: 3), "cascade scenario produced no hint hex")
        hinted.tap()
    }
    #endif

    private func attachScreenshot(named name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
