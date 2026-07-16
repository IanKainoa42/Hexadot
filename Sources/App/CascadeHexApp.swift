import SwiftUI

@main
struct CascadeHexApp: App {
    @State private var store = GameStore()

    var body: some Scene {
        WindowGroup {
            GameScreen(store: store)
                .preferredColorScheme(.dark)
        }
    }
}
