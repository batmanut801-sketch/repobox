import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var tokenField = ""
    @State private var status: StatusNote?
    @State private var isTesting = false

    struct StatusNote: Equatable {
        let text: String
        let isError: Bool
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("GitHub token") {
                    if app.hasToken {
                        Label("A token is saved in the Keychain.", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("No token saved yet.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }

                    SecureField(
                        app.hasToken ? "Paste a new token to replace it" : "Paste token (ghp_…)",
                        text: $tokenField
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)

                    Button {
                        saveToken()
                    } label: {
                        Label("Save token", systemImage: "square.and.arrow.down")
                    }
                    .disabled(tokenField.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        testToken()
                    } label: {
                        HStack(spacing: 8) {
                            if isTesting {
                                ProgressView()
                                Text("Testing…")
                            } else {
                                Label("Test connection", systemImage: "antenna.radiowaves.left.and.right")
                            }
                        }
                    }
                    .disabled(isTesting || (tokenField.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !app.hasToken))

                    if app.hasToken {
                        Button(role: .destructive) {
                            removeToken()
                        } label: {
                            Label("Remove saved token", systemImage: "trash")
                        }
                    }
                }

                if let status {
                    Section {
                        Label {
                            Text(status.text)
                                .foregroundStyle(status.isError ? Color.red : Color.green)
                        } icon: {
                            Image(systemName: status.isError ? "xmark.octagon.fill" : "checkmark.circle.fill")
                                .foregroundStyle(status.isError ? Color.red : Color.green)
                        }
                    }
                }

                Section("Token scopes") {
                    Text("Use a classic personal access token with the repo, workflow, and delete_repo scopes.")
                    Text("repo: read private repositories, change repository visibility, and create repositories. workflow: commit workflow files when you create a repository from a starter. delete_repo: delete repositories. Without it, deleting a repository fails.")
                    Link("Create a classic token on GitHub", destination: URL(string: "https://github.com/settings/tokens/new")!)
                    Text("A fine-grained token may not work for some actions, such as creating repositories or changing visibility.")
                        .foregroundStyle(.secondary)
                }

                Section("Privacy") {
                    Text("The token is stored only in the iOS Keychain. Repository data stays in memory and is not saved to disk. The token is never written to logs.")
                        .foregroundStyle(.secondary)
                }

                Section("Support") {
                    Text("I'm here helping the community and would appreciate your help.")
                    Link("Venmo me at https://venmo.com/u/Frank-Contreras-80", destination: URL(string: "https://venmo.com/u/Frank-Contreras-80")!)
                }
            }
            .navigationTitle("Settings")
        }
    }

    @MainActor
    private func saveToken() {
        do {
            try app.saveToken(tokenField)
            tokenField = ""
            status = StatusNote(text: "Token saved in the Keychain.", isError: false)
        } catch {
            status = StatusNote(text: error.localizedDescription, isError: true)
        }
    }

    @MainActor
    private func removeToken() {
        do {
            try app.removeToken()
            tokenField = ""
            status = StatusNote(text: "Saved token removed.", isError: false)
        } catch {
            status = StatusNote(text: error.localizedDescription, isError: true)
        }
    }

    @MainActor
    private func testToken() {
        guard !isTesting else { return }
        let typed = tokenField.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = typed.isEmpty ? app.token : typed
        guard !candidate.isEmpty else {
            status = StatusNote(text: "Add a GitHub token first.", isError: true)
            return
        }
        isTesting = true
        status = nil
        Task {
            do {
                let user = try await app.testConnection(token: candidate)
                if typed.isEmpty || typed == app.token {
                    status = StatusNote(text: "Connected as \(user.login).", isError: false)
                } else {
                    status = StatusNote(text: "Connected as \(user.login). Tap Save token to keep this token.", isError: false)
                }
            } catch {
                status = StatusNote(text: error.localizedDescription, isError: true)
            }
            isTesting = false
        }
    }
}
