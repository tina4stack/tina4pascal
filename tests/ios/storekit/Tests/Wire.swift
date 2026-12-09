// The Pascal side of the StoreKit bridge, as the test sees it.
//
// In an app these three C functions live in src/Tina4PurchasesIOS.pas. Here the
// test bundle implements them and records every call, so a test can assert
// exactly what Tina4Store.swift told the engine. StoreKit itself is real: Apple's
// local test store (SKTestSession) answers every query and purchase.
import Foundation

struct WireResult: Equatable {
    let event: Int32    // products=0 purchase=1 restore=2 revoke=3
    let status: Int32   // success=0 unavailable=5 cancelled=6 failed=7 pending=8
    let id: String
    let error: String
}

struct WireProduct: Equatable {
    let id: String
    let title: String
    let price: String
}

enum Wire {
    static var results: [WireResult] = []
    static var products: [WireProduct] = []
    static var owned: [[String]] = []

    static func reset() { results = []; products = []; owned = [] }

    static func purchases() -> [WireResult] { results.filter { $0.event == 1 } }
}

private func text(_ p: UnsafePointer<CChar>?) -> String {
    p.map { String(cString: $0) } ?? ""
}

@_cdecl("tina4_purchase_result")
func wireResult(_ event: Int32, _ status: Int32,
                _ id: UnsafePointer<CChar>?, _ error: UnsafePointer<CChar>?) {
    Wire.results.append(WireResult(event: event, status: status, id: text(id), error: text(error)))
}

@_cdecl("tina4_purchase_product")
func wireProduct(_ id: UnsafePointer<CChar>?, _ title: UnsafePointer<CChar>?,
                 _ price: UnsafePointer<CChar>?) {
    Wire.products.append(WireProduct(id: text(id), title: text(title), price: text(price)))
}

@_cdecl("tina4_purchase_owned")
func wireOwned(_ ids: UnsafePointer<CChar>?) {
    Wire.owned.append(text(ids).split(separator: "\n").map(String.init))
}
