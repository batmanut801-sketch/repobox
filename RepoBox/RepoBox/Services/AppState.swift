import Foundation

/// Holds the in-memory app state. Repository data is never cached on disk.
/// The token lives in the Keychain and is only copied to memory for API calls.
@MainActor
final class AppState: ObservableObject {
    @Published var token: String = ""
    @Published var currentUser: GitHubUser?
    @Published var repos: [Repo] = []
    @Published var isLoadingRepos = false
    @Published var reposError: String?
    @Published var hasLoadedRepos = false
    @Published var notice: String?

    private let keychain = KeychainStore()

    init() {
        token = keychain.readToken() ?? ""
    }

    var hasToken: Bool { !token.isEmpty }

    var client: GitHubClient? {
        token.isEmpty ? nil : GitHubClient(token: token)
    }

    func saveToken(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try removeToken()
            return
        }
        try keychain.saveToken(trimmed)
        token = trimmed
    }

    func removeToken() throws {
        try keychain.deleteToken()
        token = ""
        currentUser = nil
        repos = []
        reposError = nil
        hasLoadedRepos = false
        notice = nil
    }

    func testConnection(token raw: String) async throws -> GitHubUser {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GitHubError.noToken }
        let user = try await GitHubClient(token: trimmed).getAuthenticatedUser()
        if trimmed == token {
            currentUser = user
        }
        return user
    }

    func loadRepos() async {
        guard !isLoadingRepos else { return }
        guard let client else {
            reposError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingRepos = true
        reposError = nil
        defer { isLoadingRepos = false }
        do {
            repos = try await client.repositories()
            hasLoadedRepos = true
        } catch is CancellationError {
        } catch {
            reposError = error.localizedDescription
        }
    }

    func upsert(repo: Repo) {
        if let index = repos.firstIndex(where: { $0.id == repo.id }) {
            repos[index] = repo
        } else {
            repos.insert(repo, at: 0)
        }
        hasLoadedRepos = true
    }

    func remove(repo: Repo) {
        repos.removeAll { $0.id == repo.id }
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
