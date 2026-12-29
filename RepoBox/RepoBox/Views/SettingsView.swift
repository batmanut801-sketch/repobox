import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab

    var body: some View {
        NavigationStack {
            Form {
                Section("Active token") {
                    if let active = app.activeToken {
                        HStack(spacing: 6) {
                            Text(active.name)
                                .font(.headline)
                            Pill(text: active.kind.title, color: active.kind.tint)
                        }
                        if let login = active.login, !login.isEmpty {
                            Label("GitHub account: \(login)", systemImage: "person.crop.circle")
                        }
                        Text("RepoBox uses this token for every action.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("No token saved yet.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warning)
                    }
                    Button {
                        selectedTab = .tokens
                    } label: {
                        Label("Manage tokens", systemImage: "key.fill")
                    }
                }
                .appRowBackground()

                Section("Privacy") {
                    Text("Tokens are stored only in the iOS Keychain. Token names and dates stay on this phone. Repository data stays in memory and is not saved to disk. Tokens are never written to logs.")
                        .foregroundStyle(.secondary)
                }
                .appRowBackground()

                Section("Support") {
                    Text("I'm here helping the community and would appreciate your help.")
                    Link("Venmo me at https://venmo.com/u/Frank-Contreras-80", destination: URL(string: "https://venmo.com/u/Frank-Contreras-80")!)
                }
                .appRowBackground()
            }
            .appScreenBackground()
            .navigationTitle("Settings")
        }
    }
}
