import Observation
import StoreKit

@MainActor
@Observable
final class GameAccessStore {
    static let fullGameProductID = "com.ianrichardson.cascadehex.fullgame"

    private(set) var product: Product?
    private(set) var isUnlocked = false
    private(set) var isReady = false
    private(set) var isPurchasing = false
    private(set) var errorMessage: String?

    private let allowance: DailyGameAllowance
    private let bypassPurchases: Bool
    private var updatesTask: Task<Void, Never>?
    private var hasStarted = false

    init(
        allowance: DailyGameAllowance = DailyGameAllowance(),
        bypassPurchases: Bool? = nil
    ) {
        self.allowance = allowance
        self.bypassPurchases = bypassPurchases ?? Self.shouldBypassPurchases
    }

    private static var shouldBypassPurchases: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-ui-testing") { return true }
        #if DEBUG
        let defaults = UserDefaults.standard
        let key = "hexadot.debug.fullGameUnlocked"
        if arguments.contains("-lock-full-game") { defaults.removeObject(forKey: key) }
        if arguments.contains("-unlock-full-game") { defaults.set(true, forKey: key) }
        return defaults.bool(forKey: key)
        #else
        return false
        #endif
    }

    var gamesRemainingToday: Int {
        isUnlocked ? DailyGameAllowance.freeGamesPerDay : allowance.gamesRemainingToday
    }

    var priceText: String { product?.displayPrice ?? "$2.99" }

    func start() async {
        if bypassPurchases {
            isUnlocked = true
            isReady = true
            return
        }
        guard !hasStarted else {
            if !isReady { await refresh() }
            return
        }
        hasStarted = true
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = update {
                    await transaction.finish()
                    await self.refreshEntitlement()
                }
            }
        }
        await refresh()
    }

    func claimGame() -> Bool {
        isUnlocked || allowance.claimGame()
    }

    func purchase() async -> Bool {
        errorMessage = nil
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let fullGame = try await loadProduct()
            switch try await fullGame.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refreshEntitlement()
                return isUnlocked
            case .success(.unverified):
                errorMessage = "The App Store could not verify this purchase."
            case .pending:
                errorMessage = "Purchase approval is pending."
            case .userCancelled:
                break
            @unknown default:
                errorMessage = "The purchase could not be completed."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        return false
    }

    func restorePurchases() async -> Bool {
        errorMessage = nil
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            if !isUnlocked { errorMessage = "No Full Game purchase was found." }
        } catch {
            errorMessage = error.localizedDescription
        }
        return isUnlocked
    }

    private func refresh() async {
        do {
            product = try await Product.products(for: [Self.fullGameProductID]).first
        } catch {
            errorMessage = error.localizedDescription
        }
        await refreshEntitlement()
        isReady = true
    }

    private func refreshEntitlement() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.fullGameProductID, transaction.revocationDate == nil {
                unlocked = true
            }
        }
        isUnlocked = unlocked
    }

    private func loadProduct() async throws -> Product {
        if let product { return product }
        guard let loaded = try await Product.products(for: [Self.fullGameProductID]).first else {
            throw GameAccessError.productUnavailable
        }
        product = loaded
        return loaded
    }
}

private enum GameAccessError: LocalizedError {
    case productUnavailable

    var errorDescription: String? {
        "Full Game is temporarily unavailable from the App Store."
    }
}
