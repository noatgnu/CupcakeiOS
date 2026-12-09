import SwiftUI

@main
struct CupcakeWatchApp: App {
    @State private var store = WatchBenchStore()

    var body: some Scene {
        WindowGroup {
            WatchSessionListView(store: store)
                .onAppear {
                    store.activate()
                }
        }
    }
}
