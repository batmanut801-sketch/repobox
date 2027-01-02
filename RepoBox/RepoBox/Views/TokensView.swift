import SwiftUI

extension TokenKind {
    var tint: Color {
        switch self {
        case .classic: return AppTheme.accent
        case .fineGrained: return AppTheme.pink
        case .other: return AppTheme.teal
        case .unknown: return AppTheme.orange
        }
    }
}

extension AbilityState {
    var icon: String {
        switch self {
        case .yes: return "checkmark.circle.fill"
        case .no: return "xmark.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .yes: return AppTheme.success
        case .no: return AppTheme.danger
        case .unknown: return AppTheme.warning
        }
    }
}

enum TokenDisplay {
    static func scopeLine(_ token: StoredToken) -> String {
        switch token.kind {
        case .classic:
            if token.lastChecked == nil { return "Scopes not checked yet" }
            if token.lastError != nil { return "Last check failed" }
            return token.scopes.isEmpty ? "No scopes" : token.scopes.joined(separator: ", ")
        case .fineGrained:
            return "Permissions: GitHub does not report them to apps"
        case .other, .unknown:
            return "Permissions: not readable by RepoBox"
        }
    }

    static func expiryText(_ token: StoredToken) -> String {
        if let date = token.expiresAt {
            if date < Date() { return "Expired \(Format.date(date))" }
            return "Expires \(Format.date(date))"
        }
        if token.lastChecked != nil && token.lastError == nil {
            switch token.kind {
            case .classic, .fineGrained:
                return "No expiry date"
            case .other, .unknown:
                return "Expiry not known"
            }
        }
        return "Expiry not checked yet"
    }

    static func dateLine(_ token: StoredToken) -> String {
        "Added \(Format.date(token.dateAdded)) · \(expiryText(token))"
    }

    /// Short warning when a token is expired or expires within a week.
    static func expiryWarning(_ token: StoredToken) -> String? {
        guard let date = token.expiresAt else { return nil }
        let now = Date()
        if date <= now { return "Expired" }
        let seconds = date.timeIntervalSince(now)
        if seconds < 86_400 { return "Expires today" }
        let days = Int(seconds / 86_400)
        if days < 7 { return "Expires in \(days) \(days == 1 ? "day" : "days")" }
        return nil
    }
}

// MARK: - Token list

struct TokensView: View {
    @EnvironmentObject private var app: AppState

    @State private var showCreate = false
    @State private var refreshingIDs: Set<UUID> = []
    @State private var message: String?
    @State private var messageIsError = false

    var body: some View {
        NavigationStack {
            List {
                if let message {
                    Section {
                        Label {
                            Text(message)
                                .foregroundStyle(messageIsError ? AppTheme.danger : AppTheme.success)
                        } icon: {
                            Image(systemName: messageIsError ? "xmark.octagon.fill" : "checkmark.circle.fill")
                                .foregroundStyle(messageIsError ? AppTheme.danger : AppTheme.success)
                        }
                    }
                    .appRowBackground()
                }

                if app.tokens.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("No tokens saved", systemImage: "key")
                        } description: {
                            Text("Add a GitHub token to use RepoBox. Tap Add token to see which token you need.")
                        } actions: {
                            Button("Add token") {
                                showCreate = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(app.tokens) { item in
                            NavigationLink {
                                TokenDetailView(tokenID: item.id)
                            } label: {
                                TokenRow(
                                    token: item,
                                    isActive: item.id == app.activeTokenID,
                                    isRefreshing: refreshingIDs.contains(item.id)
                                )
                            }
                        }
                    } header: {
                        Text("Saved in RepoBox")
                    } footer: {
                        Text("The active token has an Active pill. Tap a token to switch it, rename it, refresh it, or remove it from the app.")
                    }
                    .appRowBackground()
                }

                Section("Add a token") {
                    Button {
                        showCreate = true
                    } label: {
                        Label("Add token", systemImage: "plus.circle.fill")
                    }
                    Text("Pick the job you need. RepoBox opens the GitHub token page with the right scopes and a name filled in.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .appRowBackground()

                Section("Good to know") {
                    Text("GitHub does not let apps list your tokens or create a classic token for you. This screen shows only the tokens you saved in RepoBox.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Tokens are stored in the Keychain. RepoBox does not show a saved token again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: URL(string: "https://github.com/settings/tokens")!) {
                        Label("Open GitHub token settings", systemImage: "arrow.up.right.square")
                    }
                    .font(.subheadline)
                }
                .appRowBackground()
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .listRowSeparatorTint(AppTheme.separator)
            .navigationTitle("Tokens")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await refreshAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(app.tokens.isEmpty || !refreshingIDs.isEmpty)
                    .accessibilityLabel("Refresh all tokens from GitHub")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add token")
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateTokenView()
                    .environmentObject(app)
            }
        }
    }

    @MainActor
    private func refreshAll() async {
        guard refreshingIDs.isEmpty else { return }
        message = nil
        let ids = app.tokens.map { $0.id }
        var refreshed = 0
        var failures: [String] = []
        for id in ids {
            refreshingIDs.insert(id)
            defer { refreshingIDs.remove(id) }
            do {
                try await app.refreshToken(id: id)
                refreshed += 1
            } catch is CancellationError {
                return
            } catch {
                let name = app.tokens.first { $0.id == id }?.name ?? "token"
                failures.append(name)
            }
        }
        if failures.isEmpty {
            message = ids.count == 1 ? "Token details refreshed from GitHub." : "Refreshed \(ids.count) tokens from GitHub."
            messageIsError = false
            Haptics.success()
        } else if refreshed == 0 {
            message = "Could not refresh \(failures.joined(separator: ", ")). Open a token to see why."
            messageIsError = true
        } else {
            message = "Refreshed \(refreshed) of \(ids.count) tokens. Could not refresh: \(failures.joined(separator: ", "))."
            messageIsError = true
        }
    }
}

struct TokenRow: View {
    let token: StoredToken
    let isActive: Bool
    let isRefreshing: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isActive ? "key.fill" : "key")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isActive ? AppTheme.accent : Color.secondary)
                .frame(width: 26, height: 26)
                .background(
                    (isActive ? AppTheme.accent : Color.secondary).opacity(isActive ? 0.22 : 0.12),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder((isActive ? AppTheme.accent : Color.secondary).opacity(isActive ? 0.45 : 0.0), lineWidth: 1)
                )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(token.name)
                        .font(.headline)
                        .lineLimit(1)
                    if isActive {
                        Pill(text: "Active", color: AppTheme.success)
                    }
                }
                HStack(spacing: 6) {
                    Pill(text: token.kind.title, color: token.kind.tint)
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(AppTheme.accent)
                    }
                }
                Text(TokenDisplay.scopeLine(token))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let warning = TokenDisplay.expiryWarning(token) {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.warning)
                }
                Text(TokenDisplay.dateLine(token))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Token detail

struct TokenDetailView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let tokenID: UUID

    @State private var isRefreshing = false
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var showRename = false
    @State private var renameField = ""
    @State private var showRemoveConfirm = false
    @State private var didRequestRefresh = false

    private var token: StoredToken? {
        app.tokens.first { $0.id == tokenID }
    }

    private var isActive: Bool {
        app.activeTokenID == tokenID
    }

    var body: some View {
        Group {
            if let token {
                content(token)
            } else {
                ContentUnavailableView(
                    "Token removed",
                    systemImage: "key.slash",
                    description: Text("This token is no longer saved in RepoBox.")
                )
            }
        }
        .navigationTitle(token?.name ?? "Token")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didRequestRefresh, let current = token, current.lastChecked == nil {
                didRequestRefresh = true
                await refresh()
            }
        }
        .alert("Rename token", isPresented: $showRename) {
            TextField("Token name", text: $renameField)
            Button("Save") {
                app.renameToken(id: tokenID, name: renameField)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This changes the name in RepoBox only. It does not change the token on GitHub.")
        }
        .confirmationDialog("Remove this token from RepoBox?", isPresented: $showRemoveConfirm, titleVisibility: .visible) {
            Button("Remove from app", role: .destructive) {
                remove()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the token from the Keychain on this phone. It does not revoke the token on GitHub. To revoke it, open GitHub token settings.")
        }
        .alert("Could not finish", isPresented: errorPresented) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    @ViewBuilder
    private func content(_ token: StoredToken) -> some View {
        Form {
            Section("Token") {
                HStack(spacing: 6) {
                    Text(token.name)
                        .font(.headline)
                    if isActive {
                        Pill(text: "Active", color: AppTheme.success)
                    }
                    Pill(text: token.kind.title, color: token.kind.tint)
                }
                if let login = token.login, !login.isEmpty {
                    Label("GitHub account: \(login)", systemImage: "person.crop.circle")
                }
                LabeledContent("Added to RepoBox") {
                    Text(Format.date(token.dateAdded))
                }
                LabeledContent("Created on GitHub") {
                    Text("Not available")
                }
                Text("GitHub does not give apps the date a token was created. RepoBox shows the date you added it instead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LabeledContent("Expiry") {
                    Text(TokenDisplay.expiryText(token))
                }
                if let warning = TokenDisplay.expiryWarning(token) {
                    Label {
                        Text(warning == "Expired"
                             ? "This token has expired. GitHub will reject it until you update it or switch tokens."
                             : "\(warning). Make a new token or update this one on GitHub before it stops working.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warning)
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if token.lastChecked != nil && token.lastError == nil && token.expiresAt == nil
                    && (token.kind == .classic || token.kind == .fineGrained) {
                    Text("GitHub did not report an expiry date for this token. It may have no expiry set.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .appRowBackground()

            Section {
                if isActive {
                    Label("This is the active token. RepoBox uses it for every action.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(AppTheme.success)
                } else {
                    Button {
                        activate()
                    } label: {
                        Label("Use this token", systemImage: "key.fill")
                    }
                    .disabled(isBusy)
                }
            } footer: {
                if !isActive {
                    Text("Repositories, releases, and create or delete actions use this token after you switch. Data reloads with the new token.")
                }
            }
            .appRowBackground()

            if let lastError = token.lastError {
                Section("Last check") {
                    ErrorBanner(message: lastError)
                        .listRowBackground(Color.clear)
                    if let checked = token.lastChecked {
                        Text("Checked \(Format.date(checked)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .appRowBackground()
            }

            scopeSection(token)
            abilitySection(token)
            manageSection(token)
        }
        .appScreenBackground()
    }

    @ViewBuilder
    private func scopeSection(_ token: StoredToken) -> some View {
        Section("Scopes and permissions") {
            switch token.kind {
            case .classic:
                if token.lastChecked == nil || token.lastError != nil {
                    Text("Tap Refresh from GitHub to read this token's scopes.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if token.scopes.isEmpty {
                    Text("This token has no scopes. It can only read public information.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(token.scopes, id: \.self) { scope in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(scope)
                                .font(.subheadline.weight(.semibold).monospaced())
                            Text(TokenGuide.scopeDescription(scope))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                }
                if token.scopes.contains("repo") {
                    Text("Classic scopes are broad. repo gives read and write access to all repositories you can access.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .fineGrained:
                Text("GitHub does not report fine-grained permissions to apps. To see this token's permissions, open it on GitHub.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("What RepoBox needs on a fine-grained token:")
                        .font(.caption.weight(.semibold))
                    Text("• Repository access: the repositories you want to manage.\n• Contents: read and write for code, releases, and starter files.\n• Actions: read and write for workflow runs, artifacts, and starting workflows.\n• Administration: read and write to change visibility and delete a repository.\n• Workflows: read and write to add GitHub Actions files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .other, .unknown:
                Text("RepoBox cannot read the scopes of this token type. Check it on GitHub token settings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .appRowBackground()
    }

    @ViewBuilder
    private func abilitySection(_ token: StoredToken) -> some View {
        Section("What this token can and cannot do") {
            ForEach(TokenGuide.abilities(for: token)) { ability in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: ability.state.icon)
                        .foregroundStyle(ability.state.color)
                        .font(.subheadline)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ability.title)
                            .font(.subheadline.weight(.semibold))
                        Text(ability.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .appRowBackground()
    }

    @ViewBuilder
    private func manageSection(_ token: StoredToken) -> some View {
        Section("Manage") {
            Button {
                renameField = token.name
                showRename = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                Task { await refresh() }
            } label: {
                HStack(spacing: 8) {
                    if isRefreshing {
                        ProgressView()
                        Text("Refreshing…")
                    } else {
                        Label("Refresh from GitHub", systemImage: "arrow.clockwise")
                    }
                }
            }
            .disabled(isRefreshing)
            Button(role: .destructive) {
                showRemoveConfirm = true
            } label: {
                Label("Remove from app", systemImage: "trash")
            }
            .disabled(isBusy)
            Link(destination: URL(string: "https://github.com/settings/tokens")!) {
                Label("GitHub token settings", systemImage: "arrow.up.right.square")
            }
        }
        .appRowBackground()
    }

    @MainActor
    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try await app.refreshToken(id: tokenID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func activate() {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try app.activateToken(id: tokenID)
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    private func remove() {
        do {
            try app.removeToken(id: tokenID)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Add token

struct CreateTokenView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedJobID = TokenGuide.jobs.first?.id ?? "full"
    @State private var nameField = ""
    @State private var tokenField = ""
    @State private var makeActive = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var job: TokenJob {
        TokenGuide.job(id: selectedJobID)
    }

    private var trimmedToken: String {
        tokenField.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Which token do I need?") {
                    ForEach(TokenGuide.jobs) { item in
                        Button {
                            selectedJobID = item.id
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.semibold))
                                            .multilineTextAlignment(.leading)
                                        if item.recommended {
                                            Pill(text: "Recommended", color: AppTheme.success)
                                        }
                                    }
                                    Text(item.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 6)
                                Image(systemName: item.id == selectedJobID ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.id == selectedJobID ? AppTheme.accent : Color.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
                .appRowBackground()

                Section("Why this token") {
                    Text(job.why)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(job.scopes, id: \.self) { scope in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(scope)
                                .font(.subheadline.weight(.semibold).monospaced())
                            Text(TokenGuide.scopeDescription(scope))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .appRowBackground()

                Section("Create the token on GitHub") {
                    Text("RepoBox cannot create a classic token for you. GitHub does not allow apps to do that. Tap the link below: the GitHub page opens with the name and scopes already filled in.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let url = TokenGuide.classicURL(for: job) {
                        Link(destination: url) {
                            Label("Open GitHub token page", systemImage: "key.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    Text("1. On GitHub, pick an expiry date. 30 or 90 days is good.\n2. Tap Generate token and copy it.\n3. Come back here and paste it below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let fineURL = TokenGuide.fineGrainedURL(for: job) {
                        Link("Use a fine-grained token instead", destination: fineURL)
                            .font(.caption)
                    }
                    Text("Fine-grained tokens are safer, but GitHub may refuse some RepoBox actions with them, such as creating a repository, and they work on selected repositories only. If a button fails, make a classic token for that job.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .appRowBackground()

                Section {
                    SecureField("Paste token (ghp_… or github_pat_…)", text: $tokenField)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                    TextField("Name in RepoBox (for example: \(job.shortName))", text: $nameField)
                        .textInputAutocapitalization(.sentences)
                    Toggle("Use this token as the active token", isOn: $makeActive)
                    Button {
                        save()
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                Text("Checking token…")
                            } else {
                                Label("Save token", systemImage: "square.and.arrow.down")
                            }
                        }
                    }
                    .disabled(isSaving || trimmedToken.isEmpty)
                } header: {
                    Text("Paste the new token")
                } footer: {
                    Text("RepoBox checks the token with GitHub before it saves it. The token is stored only in the Keychain and is never shown again.")
                }
                .appRowBackground()

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .appScreenBackground()
            .navigationTitle("Add token")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() {
        guard !isSaving else { return }
        let raw = trimmedToken
        guard !raw.isEmpty else { return }
        let typedName = nameField.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = typedName.isEmpty ? job.shortName : typedName
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                let inspection = try await app.inspectToken(raw)
                _ = try app.addToken(raw: raw, name: name, makeActive: makeActive, inspection: inspection)
                tokenField = ""
                Haptics.success()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                Haptics.error()
            }
        }
    }
}
