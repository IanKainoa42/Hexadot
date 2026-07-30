import Foundation
import Observation
import StoreKit

enum FullGameEntitlementState: Equatable, Sendable {
    case purchased
    case revoked
    case notFound
}

@MainActor
@Observable
final class GameAccessStore {
    static let fullGameProductID = "com.ianrichardson.cascadehex.fullgame"
    static let entitlementCacheKey = "hexadot.fullGame.verifiedEntitlement"

    private(set) var product: Product?
    private(set) var isUnlocked = false
    private(set) var isReady = false
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var errorMessage: String?

    private let allowance: DailyGameAllowance
    private let bypassPurchases: Bool
    private let defaults: UserDefaults
    private let entitlementProvider: () async -> FullGameEntitlementState
    private var updatesTask: Task<Void, Never>?
    private var productTask: Task<Void, Never>?
    private var hasStarted = false

    init(
        allowance: DailyGameAllowance = DailyGameAllowance(),
        bypassPurchases: Bool? = nil,
        defaults: UserDefaults = .standard,
        entitlementProvider: (() async -> FullGameEntitlementState)? = nil
    ) {
        self.allowance = allowance
        self.bypassPurchases = bypassPurchases ?? Self.shouldBypassPurchases
        self.defaults = defaults
        self.entitlementProvider = entitlementProvider ?? Self.storeKitEntitlementState
        isUnlocked = self.bypassPurchases || defaults.bool(forKey: Self.entitlementCacheKey)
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
            await refreshEntitlement()
            return
        }
        hasStarted = true
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = update {
                    self.apply(transaction)
                    await transaction.finish()
                }
            }
        }
        await refreshEntitlement()
        isReady = true
        loadProductInBackground()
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
                apply(transaction)
                await transaction.finish()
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
        isRestoring = true
        defer { isRestoring = false }
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            if !isUnlocked { errorMessage = "No Full Game purchase was found." }
        } catch {
            errorMessage = error.localizedDescription
        }
        return isUnlocked
    }

    @discardableResult
    func refreshEntitlement() async -> Bool {
        if bypassPurchases {
            isUnlocked = true
            return true
        }
        apply(await entitlementProvider())
        return isUnlocked
    }

    private func loadProductInBackground() {
        guard !isUnlocked, product == nil, productTask == nil else { return }
        productTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshProduct()
            self.productTask = nil
        }
    }

    private func refreshProduct() async {
        do {
            product = try await Product.products(for: [Self.fullGameProductID]).first
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func storeKitEntitlementState() async -> FullGameEntitlementState {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.fullGameProductID {
                return transaction.revocationDate == nil ? .purchased : .revoked
            }
        }

        // A verified revocation is authoritative. A missing or temporarily unavailable
        // receipt is not: keep a previously verified non-consumable unlocked so an offline
        // launch or StoreKit propagation delay cannot make a customer buy it twice.
        if let latest = await Transaction.latest(for: Self.fullGameProductID),
           case .verified(let transaction) = latest {
            return transaction.revocationDate == nil ? .purchased : .revoked
        }
        return .notFound
    }

    private func apply(_ state: FullGameEntitlementState) {
        switch state {
        case .purchased:
            setUnlocked(true)
        case .revoked:
            setUnlocked(false)
        case .notFound:
            break
        }
    }

    private func apply(_ transaction: Transaction) {
        guard transaction.productID == Self.fullGameProductID else { return }
        setUnlocked(transaction.revocationDate == nil)
    }

    private func setUnlocked(_ value: Bool) {
        isUnlocked = value
        defaults.set(value, forKey: Self.entitlementCacheKey)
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
