import XCTest
@testable import CascadeHex

@MainActor
final class GameAccessStoreTests: XCTestCase {
    func testVerifiedPurchasePersistsAcrossRelaunchWhenStoreKitHasNoFreshResult() async {
        let suite = "GameAccessStoreTests.persistence.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let purchased = GameAccessStore(
            allowance: DailyGameAllowance(defaults: defaults),
            bypassPurchases: false,
            defaults: defaults,
            entitlementProvider: { .purchased }
        )
        await purchased.start()
        XCTAssertTrue(purchased.isUnlocked)

        let relaunched = GameAccessStore(
            allowance: DailyGameAllowance(defaults: defaults),
            bypassPurchases: false,
            defaults: defaults,
            entitlementProvider: { .notFound }
        )
        XCTAssertTrue(relaunched.isUnlocked, "a verified non-consumable must be available immediately after relaunch")

        await relaunched.start()
        XCTAssertTrue(relaunched.isUnlocked, "a transient empty StoreKit result must not erase verified access")
    }

    func testReturningToPlayRefreshesANewlyAvailableEntitlement() async {
        let suite = "GameAccessStoreTests.refresh.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var state = FullGameEntitlementState.notFound

        let access = GameAccessStore(
            allowance: DailyGameAllowance(defaults: defaults),
            bypassPurchases: false,
            defaults: defaults,
            entitlementProvider: { state }
        )
        await access.start()
        XCTAssertFalse(access.isUnlocked)

        state = .purchased
        await access.refreshEntitlement()
        XCTAssertTrue(access.isUnlocked)
    }

    func testVerifiedRevocationClearsPersistedAccess() async {
        let suite = "GameAccessStoreTests.revocation.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: GameAccessStore.entitlementCacheKey)

        let access = GameAccessStore(
            allowance: DailyGameAllowance(defaults: defaults),
            bypassPurchases: false,
            defaults: defaults,
            entitlementProvider: { .revoked }
        )
        XCTAssertTrue(access.isUnlocked)

        await access.start()
        XCTAssertFalse(access.isUnlocked)
        XCTAssertFalse(defaults.bool(forKey: GameAccessStore.entitlementCacheKey))
    }
}
