import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let active = app.activeToken {
                        HStack(spacing: 6) {
                            Text(active.name)
                                .font(.headline)
                                .foregroundStyle(AppTheme.text)
                            Pill(text: active.kind.title, color: active.kind.tint)
                        }
                        if let login = active.login, !login.isEmpty {
                            Label {
                                Text("GitHub account: \(login)")
                            } icon: {
                                Image(systemName: "person.crop.circle")
                                    .foregroundStyle(AppTheme.rose)
                            }
                        }
                        Text("RepoBox uses this token for every action.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    } else {
                        Label {
                            Text("No token saved yet.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AppTheme.warning)
                        }
                    }
                    Button {
                        selectedTab = .tokens
                    } label: {
                        Label {
                            Text("Manage tokens")
                        } icon: {
                            Image(systemName: "key.fill")
                                .foregroundStyle(AppTheme.jade)
                        }
                    }
                } header: {
                    Label("Active token", systemImage: "key.fill")
                        .foregroundStyle(AppTheme.jade)
                }
                .appRowBackground()

                Section {
                    Text("Tokens are stored only in the iOS Keychain. Token names and dates stay on this phone. Repository data stays in memory and is not saved to disk. Tokens are never written to logs.")
                        .foregroundStyle(AppTheme.textSecondary)
                } header: {
                    Label("Privacy", systemImage: "lock.shield.fill")
                        .foregroundStyle(AppTheme.plum)
                }
                .appRowBackground()

                Section {
                    Text("I'm here helping the community and would appreciate your help.")
                        .foregroundStyle(AppTheme.textSecondary)
                    Link(destination: URL(string: "https://venmo.com/u/Frank-Contreras-80")!) {
                        Label {
                            Text("Venmo me at https://venmo.com/u/Frank-Contreras-80")
                        } icon: {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(AppTheme.gold)
                        }
                        .foregroundStyle(AppTheme.gold)
                    }
                } header: {
                    Label("Support", systemImage: "heart.fill")
                        .foregroundStyle(AppTheme.gold)
                }
                .appRowBackground()
            }
            .appScreenBackground()
            .navigationTitle("Settings")
        }
    }
}
