import XCTest

@MainActor
final class CascadeHexUITests: XCTestCase {
    func testHumanCanSeedAnEmptyHex() async {
        let app = XCUIApplication()
        app.launch()

        let firstHex = app.buttons["hex-0"]
        XCTAssertTrue(firstHex.waitForExistence(timeout: 5))
        firstHex.tap()

        let cyanScore = app.staticTexts["score-0"]
        XCTAssertTrue(cyanScore.waitForExistence(timeout: 2))
        let scoreUpdated = NSPredicate(format: "label == '1'")
        let scoreExpectation = XCTNSPredicateExpectation(predicate: scoreUpdated, object: cyanScore)
        await fulfillment(of: [scoreExpectation], timeout: 3)
    }
}
