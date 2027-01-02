import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab

    @State private var rateLimit: RateLimitStatus?
    @State private var isLoadingRate = false
    @State private var rateError: String?

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                activeTokenSection
                rateLimitSection
                privacySection
                supportSection
                aboutSection
            }
            .appScreenBackground()
            .navigationTitle("Settings")
            .task(id: app.activeTokenID) {
                await loadRateLimit()
            }
        }
    }

    // MARK: - Active token

    @ViewBuilder
    private var activeTokenSection: some View {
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
                if let warning = TokenDisplay.expiryWarning(active) {
                    Label {
                        Text(warning == "Expired"
                             ? "This token has expired. Add a new token or switch to a working one."
                             : "\(warning). Make a replacement before this one stops working.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warning)
                    }
                    .foregroundStyle(AppTheme.warning)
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
    }

    // MARK: - GitHub API limit

    @ViewBuilder
    private var rateLimitSection: some View {
        Section {
            if !app.hasToken {
                Text("Add a token to see your GitHub API limit.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
            } else if let rateLimit {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(rateLimit.remaining) of \(rateLimit.limit) requests left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Spacer(minLength: 8)
                        Pill(text: rateLimitLabel(rateLimit), color: rateLimitColor(rateLimit))
                    }
                    ProgressView(value: Double(rateLimit.remaining), total: Double(max(rateLimit.limit, 1)))
                        .tint(rateLimitColor(rateLimit))
                    Text(rateLimitDetail(rateLimit))
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            } else if let rateError {
                ErrorBanner(message: rateError)
                    .listRowBackground(Color.clear)
            } else if isLoadingRate {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Checking your GitHub API limit…")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            if app.hasToken {
                Button {
                    Task { await loadRateLimit() }
                } label: {
                    HStack(spacing: 8) {
                        if isLoadingRate {
                            ProgressView()
                        }
                        Label(isLoadingRate ? "Checking…" : "Refresh limit", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isLoadingRate)
            }
        } header: {
            Label("GitHub API", systemImage: "speedometer")
                .foregroundStyle(AppTheme.accent)
        } footer: {
            Text("GitHub gives each token a limit of API requests per hour. RepoBox shows what is left and when it resets so a refused action is easy to understand.")
        }
        .appRowBackground()
    }

    private func rateLimitLabel(_ status: RateLimitStatus) -> String {
        if status.remaining == 0 { return "Reached" }
        if status.fractionRemaining < 0.1 { return "Low" }
        return "OK"
    }

    private func rateLimitColor(_ status: RateLimitStatus) -> Color {
        if status.remaining == 0 { return AppTheme.danger }
        if status.fractionRemaining < 0.1 { return AppTheme.warning }
        return AppTheme.success
    }

    private func rateLimitDetail(_ status: RateLimitStatus) -> String {
        let reset = status.reset.formatted(date: .omitted, time: .shortened)
        if status.remaining == 0 {
            return "Your limit resets at \(reset). Wait until then before trying another action."
        }
        return "Your limit resets at \(reset). Requests you make in RepoBox count toward this token's limit."
    }

    @MainActor
    private func loadRateLimit() async {
        guard let client = app.client else {
            rateLimit = nil
            rateError = nil
            return
        }
        let tokenID = app.activeTokenID
        isLoadingRate = true
        defer { isLoadingRate = false }
        rateError = nil
        do {
            let status = try await client.rateLimit()
            guard tokenID == app.activeTokenID else { return }
            rateLimit = status
        } catch is CancellationError {
        } catch {
            guard tokenID == app.activeTokenID else { return }
            rateLimit = nil
            rateError = error.localizedDescription
        }
    }

    // MARK: - Privacy, support, about

    private var privacySection: some View {
        Section {
            Text("Tokens are stored only in the iOS Keychain. Token names, dates, and pinned repository IDs stay on this phone. Repository data stays in memory and is not saved to disk. Tokens are never written to logs.")
                .foregroundStyle(AppTheme.textSecondary)
        } header: {
            Label("Privacy", systemImage: "lock.shield.fill")
                .foregroundStyle(AppTheme.plum)
        }
        .appRowBackground()
    }

    private var supportSection: some View {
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

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: appVersion)
            Link(destination: URL(string: "https://github.com/batmanut801-sketch/repobox")!) {
                Label("RepoBox on GitHub", systemImage: "arrow.up.right.square")
            }
        } header: {
            Label("About", systemImage: "info.circle.fill")
                .foregroundStyle(AppTheme.teal)
        }
        .appRowBackground()
    }
}
