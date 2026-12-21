import SwiftUI

enum AppTab: Hashable {
    case repos
    case create
    case settings
}

struct ContentView: View {
    @EnvironmentObject private var app: AppState
    @State private var tab: AppTab = .repos

    var body: some View {
        TabView(selection: $tab) {
            ReposView(selectedTab: $tab)
                .tabItem { Label("Repos", systemImage: "shippingbox") }
                .tag(AppTab.repos)

            CreateRepoView(selectedTab: $tab)
                .tabItem { Label("Create", systemImage: "plus.circle") }
                .tag(AppTab.create)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
    }
}
