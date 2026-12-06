import SwiftUI
#if canImport(BusSortKit)
import BusSortKit
#endif

@main
struct BusSortApp: App {
    var body: some Scene {
        WindowGroup("Anya's Bus Sorting") {
            BusSortMainView()
                #if os(macOS)
                .frame(minWidth: 380, idealWidth: 420, maxWidth: 680, minHeight: 680, idealHeight: 860, maxHeight: 1150)
                #endif
        }
        #if os(macOS)
        .windowResizability(.contentSize)
        #endif
    }
}
