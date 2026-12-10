// Tina4Store.swift against Apple's local StoreKit test store. No doubles:
// SKTestSession is StoreKit's own test environment, loaded from Products.storekit
// (one non-consumable, unlock_all, US$1.99).
import XCTest
import StoreKit
import StoreKitTest

@MainActor
final class StoreBridgeTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Products")
        session.disableDialogs = true
        session.resetToDefaultState()
        session.clearTransactions()
        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        // A real purchase sheet asks for an Apple Account in the Simulator and
        // blocks the run, so StoreKit's test harness fails the purchase call
        // itself. Reaching that failure proves Buy had a loaded product and
        // called Product.purchase(); "unavailable" proves it did not.
        try await session.setSimulatedError(
            SKTestFailures.Purchase.generic(.networkError(URLError(.timedOut))),
            forAPI: .purchase)
        Wire.reset()
    }

    override func tearDown() async throws {
        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        session.clearTransactions()
    }

    private func reachedPurchase(_ r: WireResult?, _ id: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r?.event, 1, file: file, line: line)
        XCTAssertEqual(r?.id, id, file: file, line: line)
        XCTAssertEqual(r?.status, 7, "Buy reached Product.purchase() (failed by the harness), not unavailable",
                       file: file, line: line)
    }

    private func offline() async throws {
        try await session.setSimulatedError(
            SKTestFailures.LoadProducts.generic(.networkError(URLError(.notConnectedToInternet))),
            forAPI: .loadProducts)
    }

    // The TestFlight case: the launch-time load fails, the store comes back,
    // and Buy must still work without restarting the app.
    func testBuyAfterFailedLoadLoadsTheProductAndBuys() async throws {
        try await offline()
        let store = Tina4Store()
        await store.start(["unlock_all"])
        XCTAssertTrue(Wire.results.contains { $0.event == 0 && $0.status == 5 },
                      "the failed launch load is reported as unavailable")
        XCTAssertTrue(Wire.products.isEmpty)

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await store.buy("unlock_all")

        reachedPurchase(Wire.purchases().last, "unlock_all")
        XCTAssertEqual(Wire.products.map(\.id), ["unlock_all"], "the retried product's details reach Pascal")
        XCTAssertTrue(Wire.products.first?.price.contains("1.99") ?? false)
    }

    func testBuyReportsUnavailableWhenTheRetryAlsoFails() async throws {
        try await offline()
        let store = Tina4Store()
        await store.start(["unlock_all"])
        await store.buy("unlock_all")

        XCTAssertEqual(Wire.purchases().map(\.status), [5])
        XCTAssertEqual(Wire.purchases().first?.id, "unlock_all")
    }

    func testBuyReportsUnavailableForAProductTheStoreDoesNotSell() async throws {
        let store = Tina4Store()
        await store.start(["unlock_all"])
        await store.buy("not_on_sale")

        XCTAssertEqual(Wire.purchases().map(\.status), [5])
        XCTAssertEqual(Wire.purchases().first?.id, "not_on_sale")
    }

    func testBuyAfterASuccessfulLoadDoesNotQueryAgain() async throws {
        let store = Tina4Store()
        await store.start(["unlock_all"])
        XCTAssertEqual(Wire.products.map(\.id), ["unlock_all"])

        await store.buy("unlock_all")

        reachedPurchase(Wire.purchases().last, "unlock_all")
        XCTAssertEqual(Wire.products.count, 1, "no second product report when it was already loaded")
    }

    // Repeated taps while the purchase sheet is on its way (Knight's Tour
    // build 4, TestFlight): only the first buy may reach Product.purchase(),
    // or every tap queues another sheet.
    func testABuyWhileOneIsInFlightStartsNoSecondPurchase() async throws {
        let store = Tina4Store()
        await store.start(["unlock_all"])

        async let first: Void = store.buy("unlock_all")
        async let second: Void = store.buy("unlock_all")
        async let third: Void = store.buy("unlock_all")
        _ = await (first, second, third)

        XCTAssertEqual(Wire.purchases().count, 1, "one purchase for three taps")
        reachedPurchase(Wire.purchases().first, "unlock_all")
    }

    // The guard lasts only as long as the purchase: once it has answered, the
    // next tap buys again (a cancelled or failed purchase must be retryable).
    func testTheNextBuyWorksOnceThePurchaseHasAnswered() async throws {
        let store = Tina4Store()
        await store.start(["unlock_all"])

        await store.buy("unlock_all")
        await store.buy("unlock_all")

        XCTAssertEqual(Wire.purchases().count, 2)
        reachedPurchase(Wire.purchases().last, "unlock_all")
    }

    // A failed product load must not leave the id stuck as "buying".
    func testBuyAfterAnUnavailableBuyStillTries() async throws {
        try await offline()
        let store = Tina4Store()
        await store.start(["unlock_all"])
        await store.buy("unlock_all")
        XCTAssertEqual(Wire.purchases().map(\.status), [5])

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await store.buy("unlock_all")

        XCTAssertEqual(Wire.purchases().count, 2)
        reachedPurchase(Wire.purchases().last, "unlock_all")
    }
}
