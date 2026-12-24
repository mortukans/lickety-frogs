import StoreKitTest
import XCTest
@testable import LicketyFrogs

/// Buying, ending and restoring with Apple's local test store and Products.storekit. Runs inside the app, needs no account.
@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession!
    private var services: GameServices!
    private var money: MoneyFlow!
    private var paidCoins = 0

    private final class Log: AnalyticsLogging {
        var names: [String] = []
        func log(_ event: AnalyticsEvent) { names.append(event.name) }
    }

    override func setUp() async throws {
        continueAfterFailure = true
        session = try SKTestSession(configurationFileNamed: "Products")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        // .preview: throw-away save and stand-in ads, but the real Store class.
        services = GameServices(mode: .preview)
        money = MoneyFlow(services: services, levels: [], pictures: [])
        // Clearing takes effect a moment later. Without this wait it can also remove the purchase of the test itself.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await services.store.loadProducts()
        await services.store.refreshEntitlements()
    }

    override func tearDown() async throws {
        session.clearTransactions()
        await services.store.refreshEntitlements()
    }

    private func until(_ seconds: Double = 8, _ isTrue: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !isTrue() {
            try? await Task.sleep(nanoseconds: 200_000_000)
            await services.store.refreshEntitlements()
        }
    }

    /// B-014, B-009, trial_start: buy the year with its trial, wear the crown, let the pass end.
    func testPassFromTrialToEnd() async throws {
        let store = services.store
        XCTAssertEqual(store.products.count, 6, "all products of Products.storekit load")
        XCTAssertTrue(store.isTrialAvailable, "new customer: the shop may say Free 7d")
        XCTAssertFalse(store.isPass)

        let outcome = await money.buy(.passYearly)
        XCTAssertEqual(outcome, .success)
        await until { store.isPass }
        XCTAssertTrue(store.isPass)
        XCTAssertTrue(store.isAdFree)
        XCTAssertFalse(services.director.showsBanner(currentLevel: 30), "no banner with the pass")
        services.save.update { $0.selectedSkin = "crown" }
        XCTAssertEqual(LFPrefs.hat(services.save, isPass: store.isPass), "crown")

        try session.expireSubscription(productIdentifier: store.productID(.passYearly))
        await until { !store.isPass }
        await store.loadProducts()
        XCTAssertFalse(store.isPass, "the pass has ended")
        XCTAssertEqual(LFPrefs.hat(services.save, isPass: store.isPass), "", "no crown without the pass")
        XCTAssertTrue(services.director.showsBanner(currentLevel: 30), "the banner is back")
        XCTAssertFalse(store.isTrialAvailable, "trial used up: no Free 7d")
    }

    /// Coins arrive once, also when StoreKit reports the purchase again.
    func testCoinPackPaysOnce() async throws {
        let before = services.economy.coins
        let outcome = await money.buy(.coinsSmall)
        XCTAssertEqual(outcome, .success)
        XCTAssertEqual(services.economy.coins, before + 1_200)
        await services.store.refreshEntitlements()
        await services.store.refreshEntitlements()
        XCTAssertEqual(services.economy.coins, before + 1_200)
    }

    /// Remove ads forever stops forced ads, and Restore finds it on a new installation.
    func testRemoveAdsAndRestore() async throws {
        let outcome = await money.buy(.removeAds)
        XCTAssertEqual(outcome, .success)
        await until { self.services.store.hasRemoveAds }
        XCTAssertTrue(services.store.hasRemoveAds)
        // A fresh installation: nothing cached, a new Store.
        UserDefaults.standard.removeObject(forKey: "cached_remove_ads")
        let fresh = Store(productPrefix: services.appConfig.productPrefix, analytics: Log())
        let found = await fresh.restore()
        XCTAssertEqual(found, .found)
        XCTAssertTrue(fresh.hasRemoveAds)
    }

    /// A refund takes the purchase back.
    func testRefund() async throws {
        _ = await money.buy(.removeAds)
        await until { self.services.store.hasRemoveAds }
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        await until { !self.services.store.hasRemoveAds }
        XCTAssertFalse(services.store.hasRemoveAds)
    }

    /// mac-tests.sh runs only this one first: on a new simulator the first start fetches Apple's test certificate,
    /// and until the app is started again every purchase counts as not genuine.
    func testWarmUp() async throws {
        _ = await money.buy(.coinsSmall)
    }

    func testRestoreWithNothing() async throws {
        let nothing = await services.store.restore()
        XCTAssertEqual(nothing, .nothing, "nothing bought: Restore says so")
    }
}
