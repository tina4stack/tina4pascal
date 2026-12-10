// App Store purchases for Tina4Pascal apps (StoreKit 2, iOS 15+).
//
// Pascal (src/Tina4PurchasesIOS.pas) calls the three @_cdecl functions at the
// bottom; results go back through the tina4_purchase_* C callbacks declared in
// Tina4Store.h, always on the main thread. After each result the view is asked
// to redraw (the "Tina4Redraw" notification) so the page shows the new state.
//
// Wire numbers match the Pascal enums:
//   event : products=0 purchase=1 restore=2 revoke=3
//   status: success=0 unavailable=5 cancelled=6 failed=7 pending=8

import Foundation
import StoreKit

private enum Ev: Int32 { case products = 0, purchase = 1, restore = 2, revoke = 3 }
private enum St: Int32 { case success = 0, unavailable = 5, cancelled = 6, failed = 7, pending = 8 }

@MainActor
final class Tina4Store {
    static let shared = Tina4Store()

    private var products: [String: Product] = [:]
    // ids with a purchase on its way: a second tap must not queue a second sheet
    private var buying: Set<String> = []
    private var updates: Task<Void, Never>?

    private func report(_ event: Ev, _ status: St, _ id: String, _ error: String = "") {
        tina4_purchase_result(event.rawValue, status.rawValue, id, error)
        NotificationCenter.default.post(name: Notification.Name("Tina4Redraw"), object: nil)
    }

    /// Load product details, start listening for transactions that finish
    /// later (Ask to Buy, refunds, purchases on another device), and send the
    /// store's current owned list.
    func start(_ ids: [String]) async {
        if updates == nil {
            updates = Task.detached {
                for await result in Transaction.updates {
                    await Tina4Store.shared.handle(result)
                }
            }
        }
        do {
            let found = try await Product.products(for: ids)
            for p in found {
                products[p.id] = p
                tina4_purchase_product(p.id, p.displayName, p.displayPrice)
            }
            if found.isEmpty { report(.products, .unavailable, "", "no products found in the App Store") }
            else { NotificationCenter.default.post(name: Notification.Name("Tina4Redraw"), object: nil) }
        } catch {
            report(.products, .unavailable, "", error.localizedDescription)
        }
        _ = await syncOwned()
    }

    /// The product for Buy. When the launch-time load failed (no network yet, or
    /// a product the App Store had not published yet), ask the store once more
    /// instead of failing until the app restarts.
    private func loaded(_ id: String) async -> Product? {
        if let p = products[id] { return p }
        guard let p = try? await Product.products(for: [id]).first else { return nil }
        products[p.id] = p
        tina4_purchase_product(p.id, p.displayName, p.displayPrice)
        return p
    }

    /// Send the complete list of products the user owns now (refunded and
    /// revoked purchases are not in it).
    @discardableResult
    func syncOwned() async -> [String] {
        var owned: [String] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.revocationDate == nil {
                owned.append(t.productID)
            }
        }
        tina4_purchase_owned(owned.joined(separator: "\n"))
        NotificationCenter.default.post(name: Notification.Name("Tina4Redraw"), object: nil)
        return owned
    }

    func buy(_ id: String) async {
        // the first buy reports the outcome; repeats while it runs do nothing
        guard buying.insert(id).inserted else { return }
        defer { buying.remove(id) }
        guard let product = await loaded(id) else {
            report(.purchase, .unavailable, id, "product not loaded from the App Store")
            return
        }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                switch verification {
                case .verified(let t):
                    await t.finish()
                    report(.purchase, .success, id)
                case .unverified(_, let error):
                    report(.purchase, .failed, id, error.localizedDescription)
                }
            case .userCancelled:
                report(.purchase, .cancelled, id)
            case .pending:
                report(.purchase, .pending, id)
            @unknown default:
                report(.purchase, .failed, id, "unknown purchase result")
            }
        } catch {
            report(.purchase, .failed, id, error.localizedDescription)
        }
    }

    /// Restore: AppStore.sync() asks the user to sign in if needed, then the
    /// owned list is sent again.
    func restore() async {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            report(.restore, .cancelled, "")
            return
        } catch {
            report(.restore, .failed, "", error.localizedDescription)
            return
        }
        let owned = await syncOwned()
        if owned.isEmpty { report(.restore, .success, "") }
        for id in owned { report(.restore, .success, id) }
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let t) = result else { return }
        if t.revocationDate != nil {
            report(.revoke, .success, t.productID)
        } else {
            report(.purchase, .success, t.productID)
        }
        await t.finish()
    }
}

private func string(_ p: UnsafePointer<CChar>?) -> String {
    p.map { String(cString: $0) } ?? ""
}

@_cdecl("tina4_ios_purchase_start")
public func tina4_ios_purchase_start(_ ids: UnsafePointer<CChar>?) {
    let list = string(ids).split(separator: "\n").map(String.init)
    Task { @MainActor in await Tina4Store.shared.start(list) }
}

@_cdecl("tina4_ios_purchase_buy")
public func tina4_ios_purchase_buy(_ id: UnsafePointer<CChar>?) {
    let product = string(id)
    Task { @MainActor in await Tina4Store.shared.buy(product) }
}

@_cdecl("tina4_ios_purchase_restore")
public func tina4_ios_purchase_restore() {
    Task { @MainActor in await Tina4Store.shared.restore() }
}
