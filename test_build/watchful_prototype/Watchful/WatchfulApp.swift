import SwiftUI

@main
struct WatchfulApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .font(.keisaku(14.5))
                .preferredColorScheme(.dark)
                .tint(.keisakuAccent)
        }
    }
}
