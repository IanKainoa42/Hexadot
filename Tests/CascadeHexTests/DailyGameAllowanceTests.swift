import XCTest
@testable import CascadeHex

final class DailyGameAllowanceTests: XCTestCase {
    func testAllowsExactlyThreeGamesPerDay() {
        let suite = "DailyGameAllowanceTests.three.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let allowance = DailyGameAllowance(defaults: defaults, now: { date })

        XCTAssertEqual(allowance.gamesRemainingToday, 3)
        XCTAssertTrue(allowance.claimGame())
        XCTAssertTrue(allowance.claimGame())
        XCTAssertTrue(allowance.claimGame())
        XCTAssertFalse(allowance.claimGame())
        XCTAssertEqual(allowance.gamesRemainingToday, 0)
    }

    func testAllowanceResetsOnNextCalendarDay() {
        let suite = "DailyGameAllowanceTests.reset.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var date = Date(timeIntervalSince1970: 1_700_000_000)
        let allowance = DailyGameAllowance(defaults: defaults, now: { date })

        XCTAssertTrue(allowance.claimGame())
        XCTAssertEqual(allowance.gamesRemainingToday, 2)
        date.addTimeInterval(86_400)
        XCTAssertEqual(allowance.gamesRemainingToday, 3)
    }
}
