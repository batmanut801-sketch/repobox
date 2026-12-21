import SwiftUI

@main
struct RepoBoxApp: App {
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(app)
                .tint(AppTheme.accent)
        }
    }
}
