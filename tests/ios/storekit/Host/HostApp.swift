// Empty host app: StoreKit purchases need an app process to run in.
import SwiftUI

@main
struct HostApp: App {
    var body: some Scene { WindowGroup { Text("Tina4 StoreKit test host") } }
}
