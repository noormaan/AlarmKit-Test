import SwiftUI

@main
struct WatchfulApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .keisakuFont(14.5)
                .preferredColorScheme(.dark)
                .tint(.keisakuAccent)
        }
    }
}
