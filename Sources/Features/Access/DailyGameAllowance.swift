import Foundation

struct DailyGameAllowance {
    static let freeGamesPerDay = 3

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date
    private let dayKey = "hexadot.freeGames.day"
    private let countKey = "hexadot.freeGames.count"

    init(
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
    }

    var gamesUsedToday: Int {
        resetIfNeeded()
        return defaults.integer(forKey: countKey)
    }

    var gamesRemainingToday: Int {
        max(0, Self.freeGamesPerDay - gamesUsedToday)
    }

    @discardableResult
    func claimGame() -> Bool {
        resetIfNeeded()
        let used = defaults.integer(forKey: countKey)
        guard used < Self.freeGamesPerDay else { return false }
        defaults.set(used + 1, forKey: countKey)
        return true
    }

    private func resetIfNeeded() {
        let today = calendar.startOfDay(for: now()).timeIntervalSince1970
        guard defaults.double(forKey: dayKey) != today else { return }
        defaults.set(today, forKey: dayKey)
        defaults.set(0, forKey: countKey)
    }
}
