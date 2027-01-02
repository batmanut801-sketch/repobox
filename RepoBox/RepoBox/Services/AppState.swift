import Foundation

/// Holds the in-memory app state. Repository data is never cached on disk.
/// Tokens live in the Keychain. Only token names and dates are saved in UserDefaults.
@MainActor
final class AppState: ObservableObject {
    @Published var token: String = ""
    @Published var tokens: [StoredToken] = []
    @Published var activeTokenID: UUID?
    @Published var currentUser: GitHubUser?
    @Published var repos: [Repo] = []
    @Published var isLoadingRepos = false
    @Published var reposError: String?
    @Published var hasLoadedRepos = false
    @Published var notice: String?
    /// Repositories the user pinned in the Repos list. Saved on this phone in UserDefaults.
    @Published var pinnedRepoIDs: Set<Int> = []
    /// Repositories with an update request in progress. Each row shows its own spinner.
    @Published private(set) var updatingRepoIDs: Set<Int> = []

    private var repoUpdateCounts: [Int: Int] = [:]
    private let keychain = KeychainStore()
    private let tokensKey = "repobox.tokens.v1"
    private let activeKey = "repobox.activeTokenID.v1"
    private let pinnedKey = "repobox.pinnedRepoIDs.v1"

    init() {
        loadPinnedRepos()
        loadTokens()
    }

    var hasToken: Bool { !token.isEmpty }

    var activeToken: StoredToken? {
        tokens.first { $0.id == activeTokenID }
    }

    var client: GitHubClient? {
        token.isEmpty ? nil : GitHubClient(token: token)
    }

    // MARK: - Loading

    private func account(for id: UUID) -> String {
        "token-\(id.uuidString)"
    }

    private func loadTokens() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: tokensKey),
           let saved = try? JSONDecoder().decode([StoredToken].self, from: data) {
            tokens = saved
        }

        // Move the single token saved by older versions into the token list.
        if tokens.isEmpty, let legacy = keychain.readToken(), !legacy.isEmpty {
            let item = StoredToken(
                id: UUID(),
                name: "My token",
                kind: TokenKind.detect(legacy),
                scopes: [],
                login: nil,
                dateAdded: Date(),
                expiresAt: nil,
                lastChecked: nil,
                lastError: nil
            )
            do {
                try keychain.saveToken(legacy, account: account(for: item.id))
                try? keychain.deleteToken()
                tokens = [item]
                activeTokenID = item.id
                token = legacy
                persistTokens()
            } catch {
                // Keep using the legacy token if the Keychain cannot save the new copy.
                token = legacy
            }
            return
        }

        if let raw = defaults.string(forKey: activeKey),
           let id = UUID(uuidString: raw),
           tokens.contains(where: { $0.id == id }) {
            activeTokenID = id
        } else {
            activeTokenID = tokens.first?.id
        }
        if let id = activeTokenID {
            token = keychain.readToken(account: account(for: id)) ?? ""
        }
        if token.isEmpty {
            activeTokenID = nil
        }
    }

    private func persistTokens() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(tokens) {
            defaults.set(data, forKey: tokensKey)
        }
        if let id = activeTokenID {
            defaults.set(id.uuidString, forKey: activeKey)
        } else {
            defaults.removeObject(forKey: activeKey)
        }
    }

    // MARK: - Pinned repositories

    private func loadPinnedRepos() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: pinnedKey),
           let ids = try? JSONDecoder().decode([Int].self, from: data) {
            pinnedRepoIDs = Set(ids)
        }
    }

    private func persistPinnedRepos() {
        if let data = try? JSONEncoder().encode(Array(pinnedRepoIDs).sorted()) {
            UserDefaults.standard.set(data, forKey: pinnedKey)
        }
    }

    /// Pins or unpins one repository and saves the pinned IDs on this phone.
    func togglePinned(_ repoID: Int) {
        if pinnedRepoIDs.contains(repoID) {
            pinnedRepoIDs.remove(repoID)
        } else {
            pinnedRepoIDs.insert(repoID)
        }
        persistPinnedRepos()
    }

    // MARK: - Token management

    @discardableResult
    func addToken(
        raw: String,
        name: String,
        makeActive: Bool,
        inspection: TokenInspection? = nil
    ) throws -> StoredToken {
        let trimmed = TokenInput.normalize(raw)
        guard !trimmed.isEmpty else { throw GitHubError.noToken }
        let cleanName = cleanTokenName(name, fallback: "Token \(tokens.count + 1)")
        let item = StoredToken(
            id: UUID(),
            name: cleanName,
            kind: TokenKind.detect(trimmed),
            scopes: inspection?.scopes ?? [],
            login: inspection?.user.login,
            dateAdded: Date(),
            expiresAt: inspection?.expiresAt,
            lastChecked: inspection == nil ? nil : Date(),
            lastError: nil
        )
        try keychain.saveToken(trimmed, account: account(for: item.id))
        tokens.append(item)
        if makeActive || activeTokenID == nil {
            activeTokenID = item.id
            token = trimmed
            resetSession()
        }
        persistTokens()
        return item
    }

    func renameToken(id: UUID, name: String) {
        guard let index = tokens.firstIndex(where: { $0.id == id }) else { return }
        tokens[index].name = cleanTokenName(name, fallback: tokens[index].name)
        persistTokens()
    }

    func activateToken(id: UUID) throws {
        guard tokens.contains(where: { $0.id == id }) else { return }
        guard let raw = keychain.readToken(account: account(for: id)), !raw.isEmpty else {
            throw GitHubError.noToken
        }
        if activeTokenID != id {
            activeTokenID = id
            token = raw
            resetSession()
            persistTokens()
        }
    }

    func removeToken(id: UUID) throws {
        guard let index = tokens.firstIndex(where: { $0.id == id }) else { return }
        try keychain.deleteToken(account: account(for: id))
        let wasActive = activeTokenID == id
        tokens.remove(at: index)
        if wasActive {
            activeTokenID = tokens.first?.id
            if let next = activeTokenID {
                token = keychain.readToken(account: account(for: next)) ?? ""
            } else {
                token = ""
            }
            resetSession()
        }
        persistTokens()
    }

    /// Asks GitHub who the token belongs to and reads its scopes and expiry date from the reply headers.
    func refreshToken(id: UUID) async throws {
        guard tokens.contains(where: { $0.id == id }) else { return }
        guard let raw = keychain.readToken(account: account(for: id)), !raw.isEmpty else {
            throw GitHubError.noToken
        }
        do {
            let info = try await GitHubClient(token: raw).inspectToken()
            guard let index = tokens.firstIndex(where: { $0.id == id }) else { return }
            tokens[index].kind = TokenKind.detect(raw)
            tokens[index].login = info.user.login
            tokens[index].scopes = info.scopes
            tokens[index].expiresAt = info.expiresAt
            tokens[index].lastChecked = Date()
            tokens[index].lastError = nil
            if activeTokenID == id {
                currentUser = info.user
            }
            persistTokens()
        } catch {
            if let index = tokens.firstIndex(where: { $0.id == id }) {
                tokens[index].lastChecked = Date()
                tokens[index].lastError = error.localizedDescription
                persistTokens()
            }
            throw error
        }
    }

    func refreshAllTokens() async {
        for item in tokens {
            try? await refreshToken(id: item.id)
        }
    }

    /// Checks a token with GitHub before it is saved and returns who it belongs to, plus scopes and expiry.
    func inspectToken(_ raw: String) async throws -> TokenInspection {
        let trimmed = TokenInput.normalize(raw)
        guard !trimmed.isEmpty else { throw GitHubError.noToken }
        return try await GitHubClient(token: trimmed).inspectToken()
    }

    private func cleanTokenName(_ name: String, fallback: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : String(trimmed.prefix(60))
    }

    private func resetSession() {
        currentUser = nil
        repos = []
        reposError = nil
        hasLoadedRepos = false
        isLoadingRepos = false
        notice = nil
        repoUpdateCounts = [:]
        updatingRepoIDs = []
    }

    // MARK: - Per-repo update progress

    /// Marks one repository as updating. Calls can overlap; the spinner stays until the last one ends.
    func beginRepoUpdate(_ repoID: Int) {
        repoUpdateCounts[repoID, default: 0] += 1
        updatingRepoIDs.insert(repoID)
    }

    /// Clears the updating mark for one repository when its request finishes, succeeds, or fails.
    func endRepoUpdate(_ repoID: Int) {
        let remaining = (repoUpdateCounts[repoID] ?? 1) - 1
        if remaining > 0 {
            repoUpdateCounts[repoID] = remaining
        } else {
            repoUpdateCounts[repoID] = nil
            updatingRepoIDs.remove(repoID)
        }
    }

    // MARK: - Repositories

    func loadRepos() async {
        guard !isLoadingRepos else { return }
        guard let client else {
            reposError = GitHubError.noToken.errorDescription
            return
        }
        let loadID = activeTokenID
        let refreshingIDs = repos.map(\.id)
        for id in refreshingIDs {
            beginRepoUpdate(id)
        }
        isLoadingRepos = true
        reposError = nil
        defer {
            for id in refreshingIDs {
                endRepoUpdate(id)
            }
            if loadID == activeTokenID {
                isLoadingRepos = false
            }
        }
        do {
            let list = try await client.repositories()
            guard loadID == activeTokenID else { return }
            repos = list.sorted { $0.sortDate > $1.sortDate }
            hasLoadedRepos = true
        } catch is CancellationError {
        } catch {
            guard loadID == activeTokenID else { return }
            reposError = error.localizedDescription
        }
    }

    func upsert(repo: Repo) {
        if let index = repos.firstIndex(where: { $0.id == repo.id }) {
            repos[index] = repo
        } else {
            repos.append(repo)
        }
        repos.sort { $0.sortDate > $1.sortDate }
        hasLoadedRepos = true
    }

    func remove(repo: Repo) {
        repos.removeAll { $0.id == repo.id }
        repoUpdateCounts[repo.id] = nil
        updatingRepoIDs.remove(repo.id)
    }

    /// Shows a short message at the bottom of the Repositories screen, then clears it.
    func showNotice(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if notice == text {
                notice = nil
            }
        }
    }
}
