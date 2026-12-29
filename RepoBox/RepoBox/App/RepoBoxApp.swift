import SwiftUI
import UIKit

@main
struct RepoBoxApp: App {
    @StateObject private var app = AppState()

    init() {
        // Let the colorful gradient show behind the navigation bars.
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(app)
                .tint(AppTheme.accent)
        }
    }
}
