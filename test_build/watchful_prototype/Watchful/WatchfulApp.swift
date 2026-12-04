import SwiftUI

@main
struct WatchfulApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .tint(.keisakuAccent)
        }
    }
}
