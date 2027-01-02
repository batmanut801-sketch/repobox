import Foundation

enum GitHubError: LocalizedError {
    case noToken
    case offline
    case timedOut
    case network
    case invalidResponse
    case file(String)
    case rateLimited(reset: Date?)
    case http(status: Int, message: String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "Add a GitHub token in Tokens first."
        case .offline:
            return "No internet connection. Connect to Wi-Fi or cellular and try again."
        case .timedOut:
            return "GitHub took too long to answer. Try again in a moment."
        case .network:
            return "Could not reach GitHub. Check your internet connection and try again."
        case .invalidResponse:
            return "GitHub sent a reply the app could not read."
        case .file(let detail):
            return "Could not save the file: \(detail)"
        case .rateLimited(let reset):
            return GitHubError.rateLimitMessage(reset: reset)
        case .http(let status, let message):
            return GitHubError.plainMessage(status: status, apiMessage: message)
        case .decoding:
            return "GitHub sent data in a format the app could not read."
        }
    }

    /// Clear message for a rate limit, including when it resets when GitHub tells us.
    static func rateLimitMessage(reset: Date?) -> String {
        guard let reset else {
            return "GitHub's rate limit is reached. Wait a few minutes and try again."
        }
        let seconds = reset.timeIntervalSinceNow
        if seconds <= 0 {
            return "GitHub's rate limit was reached. It resets any moment now. Try again."
        }
        let minutes = max(1, Int(ceil(seconds / 60)))
        let clock = reset.formatted(date: .omitted, time: .shortened)
        let wait = minutes == 1 ? "about a minute" : "about \(minutes) minutes"
        return "GitHub's rate limit is reached. It resets at \(clock) (in \(wait)). Try again then."
    }

    static func plainMessage(status: Int, apiMessage: String) -> String {
        let detail = apiMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = detail.lowercased()
        switch status {
        case 401:
            return "GitHub did not accept the token. It may have expired or been revoked. Update it in Tokens, or switch to another saved token."
        case 403:
            if lower.contains("rate limit") || lower.contains("abuse detection") {
                return rateLimitMessage(reset: nil)
            }
            if lower.contains("resource not accessible") || lower.contains("scope") || lower.contains("must have") {
                let base = "GitHub refused this action because the token is missing a permission it needs."
                return detail.isEmpty ? base : "\(base) \(detail) Check the token's scopes in Tokens."
            }
            if detail.isEmpty {
                return "GitHub refused this action. Check that your token has the repo, workflow, and delete_repo scopes, and that you have admin rights on the repository."
            }
            return "GitHub refused this action: \(detail) Check the token's scopes in Tokens and that you have admin rights on the repository."
        case 404:
            return detail.isEmpty || lower == "not found"
                ? "Not found on GitHub. Check the repository name, and that your token can see private repositories."
                : "Not found on GitHub: \(detail)"
        case 409:
            return "GitHub could not make this change because the repository is empty or changed in the meantime. Try again."
        case 422:
            if lower.contains("already exists") || lower.contains("already_exists") {
                return "GitHub says a repository with that name already exists. Pick a different name and try again."
            }
            if lower.contains("name is invalid") || lower.contains("invalid name") {
                return "GitHub did not accept that repository name. Use letters, numbers, hyphens, underscores, or periods."
            }
            if lower.contains("workflow_dispatch") {
                return "This workflow does not have a workflow_dispatch trigger. Add workflow_dispatch: under on: in its workflow file on GitHub, then try again."
            }
            return detail.isEmpty
                ? "GitHub could not accept these values."
                : "GitHub could not accept these values: \(detail)"
        case 429:
            return rateLimitMessage(reset: nil)
        case 500...599:
            return "GitHub had a server problem (HTTP \(status)). Try again later."
        default:
            return detail.isEmpty
                ? "GitHub returned an error (HTTP \(status))."
                : "GitHub returned an error (HTTP \(status)): \(detail)"
        }
    }
}

/// GitHub REST client. It uses only HTTPS requests to api.github.com with the user's token.
struct GitHubClient: Sendable {
    let token: String
    let session: URLSession

    /// Safety caps so a huge account cannot keep the app loading forever.
    private static let maxRepoPages = 20
    private static let maxItemPages = 10

    init(token: String, session: URLSession = .shared) {
        self.token = token
        self.session = session
    }

    // MARK: - Reads

    func getAuthenticatedUser() async throws -> GitHubUser {
        try await send(method: "GET", path: "/user")
    }

    /// Reads the login name, classic scopes, and expiry date from one GET /user request.
    /// GitHub sends classic scopes in X-OAuth-Scopes and the expiry date in a response header.
    /// Fine-grained tokens send no scopes header; GitHub does not report their permissions.
    func inspectToken() async throws -> TokenInspection {
        let request = try makeRequest(method: "GET", path: "/user", query: [], body: nil, accept: nil)
        let (data, http) = try await perform(request)
        try checkResponse(http, data: data)
        let user: GitHubUser = try decode(data)
        var scopes: [String] = []
        if let rawScopes = http.value(forHTTPHeaderField: "X-OAuth-Scopes") {
            scopes = rawScopes
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        var expiresAt: Date?
        if let rawExpiry = http.value(forHTTPHeaderField: "github-authentication-token-expiration") {
            expiresAt = TokenDate.parseExpiration(rawExpiry)
        }
        return TokenInspection(user: user, scopes: scopes, expiresAt: expiresAt)
    }

    /// Reads the token's hourly API limit and when it resets. GitHub does not count this call against the limit.
    func rateLimit() async throws -> RateLimitStatus {
        let response: RateLimitResponse = try await send(method: "GET", path: "/rate_limit")
        let core = response.resources.core
        return RateLimitStatus(
            limit: core.limit,
            remaining: core.remaining,
            used: core.used,
            reset: Date(timeIntervalSince1970: TimeInterval(core.reset))
        )
    }

    /// Loads every page of repositories the token can see, newest update first.
    func repositories() async throws -> [Repo] {
        var all: [Repo] = []
        var seen = Set<Int>()
        var page = 1
        var pagesLoaded = 1
        while pagesLoaded <= Self.maxRepoPages {
            let (items, next): ([Repo], Int?) = try await sendArray(
                method: "GET",
                path: "/user/repos",
                query: [
                    URLQueryItem(name: "per_page", value: "100"),
                    URLQueryItem(name: "sort", value: "updated"),
                    URLQueryItem(name: "direction", value: "desc"),
                    URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member"),
                    URLQueryItem(name: "page", value: String(page))
                ]
            )
            for item in items where seen.insert(item.id).inserted {
                all.append(item)
            }
            guard let next, !items.isEmpty else { break }
            page = next
            pagesLoaded += 1
        }
        return all
    }

    /// Creates a release. GitHub replies with 201 Created.
    func createRelease(
        owner: String,
        repo: String,
        tagName: String,
        name: String,
        body: String,
        draft: Bool,
        prerelease: Bool
    ) async throws {
        struct Payload: Encodable {
            let tagName: String
            let name: String?
            let body: String?
            let draft: Bool
            let prerelease: Bool

            enum CodingKeys: String, CodingKey {
                case tagName = "tag_name"
                case name, body, draft, prerelease
            }
        }
        let payload = Payload(
            tagName: tagName,
            name: name.isEmpty ? nil : name,
            body: body.isEmpty ? nil : body,
            draft: draft,
            prerelease: prerelease
        )
        let data = try JSONEncoder().encode(payload)
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/releases",
            body: data
        )
    }

    /// Updates a release's title, notes, draft, and pre-release flags. GitHub replies with the updated release.
    func updateRelease(
        owner: String,
        repo: String,
        releaseID: Int,
        name: String,
        body: String,
        draft: Bool,
        prerelease: Bool
    ) async throws -> Release {
        struct Payload: Encodable {
            let name: String
            let body: String
            let draft: Bool
            let prerelease: Bool
        }
        let payload = Payload(name: name, body: body, draft: draft, prerelease: prerelease)
        let data = try JSONEncoder().encode(payload)
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))/releases/\(releaseID)",
            body: data
        )
    }

    /// Deletes a release. GitHub replies with 204 No Content; the git tag stays in the repository.
    func deleteRelease(owner: String, repo: String, releaseID: Int) async throws {
        _ = try await sendData(
            method: "DELETE",
            path: "/repos/\(segment(owner))/\(segment(repo))/releases/\(releaseID)"
        )
    }

    /// One page of releases, newest first, with the page number to load next.
    func releases(owner: String, repo: String, page: Int = 1) async throws -> Page<Release> {
        let current = max(1, page)
        let (items, next): ([Release], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/releases",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Downloads the repository's default-branch ZIP archive to a temporary file and returns its URL.
    /// The saved file name uses the repository name and default branch.
    func downloadRepositoryZip(owner: String, repo: String, defaultBranch: String) async throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.percentEncodedPath = "/repos/\(segment(owner))/\(segment(repo))/zipball"
        guard let url = components.url else { throw GitHubError.invalidResponse }
        let branchPart = defaultBranch
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBranch = branchPart.isEmpty ? "archive" : branchPart
        return try await downloadFile(
            from: url.absoluteString,
            accept: "application/vnd.github+json",
            filename: "\(repo)-\(safeBranch).zip"
        )
    }

    /// Downloads the logs ZIP for a workflow run to a temporary file and returns its URL.
    /// The saved file name uses the repository name and run number.
    func downloadRunLogs(owner: String, repo: String, runID: Int, runNumber: Int) async throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.percentEncodedPath = "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/logs"
        guard let url = components.url else { throw GitHubError.invalidResponse }
        return try await downloadFile(
            from: url.absoluteString,
            accept: "application/vnd.github+json",
            filename: "\(repo)-run-\(runNumber)-logs.zip"
        )
    }

    /// Creates a branch reference. GitHub replies with 201 Created.
    func createBranch(owner: String, repo: String, name: String, sha: String) async throws {
        struct Body: Encodable {
            let ref: String
            let sha: String
        }
        let data = try JSONEncoder().encode(Body(ref: "refs/heads/\(name)", sha: sha))
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/git/refs",
            body: data
        )
    }

    /// Renames a branch. GitHub replies with 201 Created.
    func renameBranch(owner: String, repo: String, branch: String, newName: String) async throws {
        struct Body: Encodable {
            let newName: String
            enum CodingKeys: String, CodingKey {
                case newName = "new_name"
            }
        }
        let data = try JSONEncoder().encode(Body(newName: newName))
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/branches/\(segment(branch))/rename",
            body: data
        )
    }

    /// Deletes a branch reference. GitHub replies with 204 No Content on success.
    func deleteBranch(owner: String, repo: String, branch: String) async throws {
        _ = try await sendData(
            method: "DELETE",
            path: "/repos/\(segment(owner))/\(segment(repo))/git/refs/heads/\(segment(branch))"
        )
    }

    /// Lists folders and files at a path on the given ref. The root path is an empty string.
    func contents(owner: String, repo: String, path: String, ref: String) async throws -> [RepoContentItem] {
        let encoded = encodedContentPath(path)
        let endpoint = encoded.isEmpty
            ? "/repos/\(segment(owner))/\(segment(repo))/contents"
            : "/repos/\(segment(owner))/\(segment(repo))/contents/\(encoded)"
        let data = try await sendData(
            method: "GET",
            path: endpoint,
            query: [URLQueryItem(name: "ref", value: ref)]
        )
        return try decode(data)
    }

    /// Downloads one file from the contents endpoint to a temporary file and returns its URL.
    func downloadContentsFile(owner: String, repo: String, path: String, ref: String) async throws -> URL {
        let encoded = encodedContentPath(path)
        guard !encoded.isEmpty else { throw GitHubError.invalidResponse }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.percentEncodedPath = "/repos/\(segment(owner))/\(segment(repo))/contents/\(encoded)"
        components.queryItems = [URLQueryItem(name: "ref", value: ref)]
        guard let url = components.url else { throw GitHubError.invalidResponse }
        let name = (path as NSString).lastPathComponent
        return try await downloadFile(
            from: url.absoluteString,
            accept: "application/vnd.github.raw+json",
            filename: name.isEmpty ? "file" : name
        )
    }

    private func encodedContentPath(_ path: String) -> String {
        path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment(String($0)) }
            .joined(separator: "/")
    }

    /// One page of repository events, with the page number to load next.
    func events(owner: String, repo: String, page: Int = 1) async throws -> Page<RepoEvent> {
        let current = max(1, page)
        let (items, next): ([RepoEvent], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/events",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// One page of repository contributors, with the page number to load next.
    /// GitHub replies 204 No Content when the repository has no contributors.
    func contributors(owner: String, repo: String, page: Int = 1) async throws -> Page<Contributor> {
        let current = max(1, page)
        let (data, http) = try await sendDataWithResponse(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/contributors",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        if http.statusCode == 204 {
            return Page(items: [], nextPage: nil)
        }
        let items: [Contributor] = try decode(data)
        return Page(items: items, nextPage: nextPage(from: http, currentPage: current))
    }

    /// One page of repository labels, with the page number to load next.
    func labels(owner: String, repo: String, page: Int = 1) async throws -> Page<RepoLabel> {
        let current = max(1, page)
        let (items, next): ([RepoLabel], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/labels",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Creates a label. GitHub replies with 201 Created and the new label.
    func createLabel(
        owner: String,
        repo: String,
        name: String,
        color: String,
        description: String
    ) async throws -> RepoLabel {
        struct Body: Encodable {
            let name: String
            let color: String
            let description: String?
        }
        let payload = Body(
            name: name,
            color: color,
            description: description.isEmpty ? nil : description
        )
        let data = try JSONEncoder().encode(payload)
        return try await send(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/labels",
            body: data
        )
    }

    /// Updates a label. GitHub replies with the updated label.
    func updateLabel(
        owner: String,
        repo: String,
        name: String,
        newName: String,
        color: String,
        description: String
    ) async throws -> RepoLabel {
        struct Body: Encodable {
            let newName: String
            let color: String
            let description: String
            enum CodingKeys: String, CodingKey {
                case newName = "new_name"
                case color, description
            }
        }
        let payload = Body(newName: newName, color: color, description: description)
        let data = try JSONEncoder().encode(payload)
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))/labels/\(segment(name))",
            body: data
        )
    }

    /// Deletes a label. GitHub replies with 204 No Content on success.
    func deleteLabel(owner: String, repo: String, name: String) async throws {
        _ = try await sendData(
            method: "DELETE",
            path: "/repos/\(segment(owner))/\(segment(repo))/labels/\(segment(name))"
        )
    }

    /// One page of Actions variables, with the page number to load next.
    func variables(owner: String, repo: String, page: Int = 1) async throws -> Page<ActionVariable> {
        let current = max(1, page)
        let (data, http) = try await sendDataWithResponse(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/variables",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        let response: VariablesResponse = try decode(data)
        let next = response.variables.count < response.totalCount
            ? nextPage(from: http, currentPage: current)
            : nil
        return Page(items: response.variables, nextPage: next)
    }

    /// Creates an Actions variable. GitHub replies with 201 Created.
    func createVariable(owner: String, repo: String, name: String, value: String) async throws {
        struct Body: Encodable {
            let name: String
            let value: String
        }
        let data = try JSONEncoder().encode(Body(name: name, value: value))
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/variables",
            body: data
        )
    }

    /// Changes the value of an Actions variable. GitHub replies with 204 No Content.
    func updateVariable(owner: String, repo: String, name: String, value: String) async throws {
        struct Body: Encodable {
            let value: String
        }
        let data = try JSONEncoder().encode(Body(value: value))
        _ = try await sendData(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/variables/\(segment(name))",
            body: data
        )
    }

    /// Deletes an Actions variable. GitHub replies with 204 No Content.
    func deleteVariable(owner: String, repo: String, name: String) async throws {
        _ = try await sendData(
            method: "DELETE",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/variables/\(segment(name))"
        )
    }

    /// Creates a pull request. GitHub replies with 201 Created.
    func createPullRequest(
        owner: String,
        repo: String,
        title: String,
        head: String,
        base: String,
        body: String,
        draft: Bool
    ) async throws {
        struct Payload: Encodable {
            let title: String
            let head: String
            let base: String
            let body: String?
            let draft: Bool
        }
        let payload = Payload(
            title: title,
            head: head,
            base: base,
            body: body.isEmpty ? nil : body,
            draft: draft
        )
        let data = try JSONEncoder().encode(payload)
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/pulls",
            body: data
        )
    }

    /// One page of pull requests for the chosen state, with the page number to load next.
    func pullRequests(owner: String, repo: String, state: String, page: Int = 1) async throws -> Page<PullRequest> {
        let current = max(1, page)
        let (items, next): ([PullRequest], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/pulls",
            query: [
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "sort", value: "created"),
                URLQueryItem(name: "direction", value: "desc"),
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Reads one issue by its number.
    func issue(owner: String, repo: String, number: Int) async throws -> Issue {
        try await send(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues/\(number)"
        )
    }

    /// One page of comments on an issue, with the page number to load next.
    func issueComments(owner: String, repo: String, number: Int, page: Int = 1) async throws -> Page<IssueComment> {
        let current = max(1, page)
        let (items, next): ([IssueComment], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues/\(number)/comments",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Posts a comment on an issue. GitHub replies with 201 Created and the new comment.
    func createIssueComment(owner: String, repo: String, number: Int, body: String) async throws -> IssueComment {
        struct Body: Encodable {
            let body: String
        }
        let data = try JSONEncoder().encode(Body(body: body))
        return try await send(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues/\(number)/comments",
            body: data
        )
    }

    /// Updates an issue's title and body. GitHub replies with the updated issue.
    func updateIssue(owner: String, repo: String, number: Int, title: String, body: String) async throws -> Issue {
        struct Payload: Encodable {
            let title: String
            let body: String
        }
        let data = try JSONEncoder().encode(Payload(title: title, body: body))
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues/\(number)",
            body: data
        )
    }

    /// Replaces an issue's labels. GitHub replies with the updated issue.
    func setIssueLabels(owner: String, repo: String, number: Int, labels: [String]) async throws -> Issue {
        struct Payload: Encodable {
            let labels: [String]
        }
        let data = try JSONEncoder().encode(Payload(labels: labels))
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues/\(number)",
            body: data
        )
    }

    /// Closes or reopens an issue. GitHub replies with the updated issue.
    func setIssueState(owner: String, repo: String, number: Int, state: String) async throws -> Issue {
        struct Body: Encodable {
            let state: String
        }
        let data = try JSONEncoder().encode(Body(state: state))
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues/\(number)",
            body: data
        )
    }

    /// One page of issues for the chosen state, with the page number to load next.
    /// GitHub also returns pull requests from this endpoint; the caller filters those out.
    func issues(owner: String, repo: String, state: String, page: Int = 1) async throws -> Page<Issue> {
        let current = max(1, page)
        let (items, next): ([Issue], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues",
            query: [
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "sort", value: "created"),
                URLQueryItem(name: "direction", value: "desc"),
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Creates an issue. GitHub replies with 201 Created and the new issue.
    func createIssue(owner: String, repo: String, title: String, body: String) async throws -> Issue {
        struct Body: Encodable {
            let title: String
            let body: String?
        }
        let payload = Body(title: title, body: body.isEmpty ? nil : body)
        let data = try JSONEncoder().encode(payload)
        return try await send(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/issues",
            body: data
        )
    }

    /// One page of commits with the page number to load next.
    func commits(owner: String, repo: String, page: Int = 1) async throws -> Page<CommitSummary> {
        let current = max(1, page)
        let (items, next): ([CommitSummary], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/commits",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Fetches the repository's README as raw Markdown text.
    /// GitHub replies 404 when the repository has no README, which this returns as nil.
    func readme(owner: String, repo: String) async throws -> String? {
        let request = try makeRequest(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/readme",
            query: [],
            body: nil,
            accept: "application/vnd.github.raw+json"
        )
        let (data, http) = try await perform(request)
        if http.statusCode == 404 {
            return nil
        }
        try checkResponse(http, data: data)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    /// Reads a repository's topics.
    func topics(owner: String, repo: String) async throws -> [String] {
        let response: TopicsResponse = try await send(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/topics"
        )
        return response.names
    }

    /// Replaces a repository's topics. GitHub replies with the saved topic names.
    func setTopics(owner: String, repo: String, topics: [String]) async throws -> [String] {
        struct Body: Encodable {
            let names: [String]
        }
        let body = try JSONEncoder().encode(Body(names: topics))
        let response: TopicsResponse = try await send(
            method: "PUT",
            path: "/repos/\(segment(owner))/\(segment(repo))/topics",
            body: body
        )
        return response.names
    }

    /// Changes a repository's description. GitHub replies with the updated repository.
    func updateDescription(owner: String, repo: String, description: String) async throws -> Repo {
        struct Body: Encodable {
            let description: String
        }
        let body = try JSONEncoder().encode(Body(description: description))
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))",
            body: body
        )
    }

    /// One page of workflow runs with the page number to load next.
    func workflowRuns(owner: String, repo: String, page: Int = 1) async throws -> Page<WorkflowRun> {
        let current = max(1, page)
        let (items, next): ([WorkflowRun], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Enables or disables a workflow definition. GitHub replies with 204 No Content on success.
    func setWorkflowEnabled(owner: String, repo: String, workflowID: Int, enabled: Bool) async throws {
        _ = try await sendData(
            method: "PUT",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/workflows/\(workflowID)/\(enabled ? "enable" : "disable")",
            body: Data()
        )
    }

    /// Loads every workflow definition in the repository, sorted by name.
    func workflows(owner: String, repo: String) async throws -> [WorkflowDefinition] {
        var all: [WorkflowDefinition] = []
        var seen = Set<Int>()
        var page = 1
        var pagesLoaded = 1
        while pagesLoaded <= Self.maxItemPages {
            let (data, http) = try await sendDataWithResponse(
                method: "GET",
                path: "/repos/\(segment(owner))/\(segment(repo))/actions/workflows",
                query: [
                    URLQueryItem(name: "per_page", value: "100"),
                    URLQueryItem(name: "page", value: String(page))
                ]
            )
            let response: WorkflowsResponse = try decode(data)
            for workflow in response.workflows where seen.insert(workflow.id).inserted {
                all.append(workflow)
            }
            guard all.count < response.totalCount,
                  !response.workflows.isEmpty,
                  let next = nextPage(from: http, currentPage: page) else { break }
            page = next
            pagesLoaded += 1
        }
        return all.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Loads every branch name in the repository. Used to pick the ref for starting a workflow.
    func branches(owner: String, repo: String) async throws -> [Branch] {
        var all: [Branch] = []
        var seen = Set<String>()
        var page = 1
        var pagesLoaded = 1
        while pagesLoaded <= Self.maxItemPages {
            let result = try await branchesPage(owner: owner, repo: repo, page: page)
            for branch in result.items where seen.insert(branch.name).inserted {
                all.append(branch)
            }
            guard let next = result.nextPage, !result.items.isEmpty else { break }
            page = next
            pagesLoaded += 1
        }
        return all
    }

    /// One page of branches with the page number to load next.
    func branchesPage(owner: String, repo: String, page: Int = 1) async throws -> Page<Branch> {
        let current = max(1, page)
        let (items, next): ([Branch], Int?) = try await sendArray(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/branches",
            query: [
                URLQueryItem(name: "per_page", value: "30"),
                URLQueryItem(name: "page", value: String(current))
            ]
        )
        return Page(items: items, nextPage: next)
    }

    /// Loads every page of jobs for one run, up to the safety cap.
    func workflowJobs(owner: String, repo: String, runID: Int) async throws -> [WorkflowJob] {
        var all: [WorkflowJob] = []
        var seen = Set<Int>()
        var page = 1
        var pagesLoaded = 1
        while pagesLoaded <= Self.maxItemPages {
            let (data, http) = try await sendDataWithResponse(
                method: "GET",
                path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/jobs",
                query: [
                    URLQueryItem(name: "per_page", value: "100"),
                    URLQueryItem(name: "page", value: String(page))
                ]
            )
            let response: WorkflowJobsResponse = try decode(data)
            for job in response.jobs where seen.insert(job.id).inserted {
                all.append(job)
            }
            guard all.count < response.totalCount,
                  !response.jobs.isEmpty,
                  let next = nextPage(from: http, currentPage: page) else { break }
            page = next
            pagesLoaded += 1
        }
        return all
    }

    /// Loads every page of artifacts for one run, up to the safety cap.
    func artifacts(owner: String, repo: String, runID: Int) async throws -> [Artifact] {
        var all: [Artifact] = []
        var seen = Set<Int>()
        var page = 1
        var pagesLoaded = 1
        while pagesLoaded <= Self.maxItemPages {
            let (data, http) = try await sendDataWithResponse(
                method: "GET",
                path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/artifacts",
                query: [
                    URLQueryItem(name: "per_page", value: "100"),
                    URLQueryItem(name: "page", value: String(page))
                ]
            )
            let response: ArtifactsResponse = try decode(data)
            for artifact in response.artifacts where seen.insert(artifact.id).inserted {
                all.append(artifact)
            }
            guard !response.artifacts.isEmpty,
                  let next = nextPage(from: http, currentPage: page) else { break }
            page = next
            pagesLoaded += 1
        }
        return all
    }

    // MARK: - Writes

    func setPrivate(owner: String, repo: String, isPrivate: Bool) async throws -> Repo {
        struct Body: Encodable {
            let isPrivate: Bool
            enum CodingKeys: String, CodingKey {
                case isPrivate = "private"
            }
        }
        let body = try JSONEncoder().encode(Body(isPrivate: isPrivate))
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))",
            body: body
        )
    }

    /// Archives or unarchives a repository. GitHub replies with the updated repository.
    func setArchived(owner: String, repo: String, isArchived: Bool) async throws -> Repo {
        struct Body: Encodable {
            let archived: Bool
        }
        let body = try JSONEncoder().encode(Body(archived: isArchived))
        return try await send(
            method: "PATCH",
            path: "/repos/\(segment(owner))/\(segment(repo))",
            body: body
        )
    }

    /// Deletes a repository. GitHub replies with 204 No Content on success.
    func deleteRepository(owner: String, repo: String) async throws {
        _ = try await sendData(
            method: "DELETE",
            path: "/repos/\(segment(owner))/\(segment(repo))"
        )
    }

    /// Deletes one workflow run. GitHub replies with 204 No Content on success.
    func deleteWorkflowRun(owner: String, repo: String, runID: Int) async throws {
        _ = try await sendData(
            method: "DELETE",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)"
        )
    }

    /// Reruns failed jobs, and their dependent jobs, in a completed failed workflow run.
    /// GitHub replies with 201 Created.
    func rerunFailedJobs(owner: String, repo: String, runID: Int) async throws {
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/rerun-failed-jobs",
            body: Data()
        )
    }

    /// Cancels a queued or running workflow run. GitHub replies with 202 Accepted.
    func cancelWorkflowRun(owner: String, repo: String, runID: Int) async throws {
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/cancel",
            body: Data()
        )
    }

    /// Starts a workflow with the workflow_dispatch event on a branch.
    /// GitHub replies with 204 No Content. A 422 reply means the workflow has no workflow_dispatch trigger.
    func dispatchWorkflow(owner: String, repo: String, workflowID: Int, ref: String) async throws {
        struct Body: Encodable {
            let ref: String
        }
        let body = try JSONEncoder().encode(Body(ref: ref))
        _ = try await sendData(
            method: "POST",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/workflows/\(workflowID)/dispatches",
            body: body
        )
    }

    /// Returns true when the token's user has starred the repository.
    /// GitHub replies 204 when starred and 404 when it is not starred.
    func isStarred(owner: String, repo: String) async throws -> Bool {
        let request = try makeRequest(
            method: "GET",
            path: "/user/starred/\(segment(owner))/\(segment(repo))",
            query: [],
            body: nil,
            accept: nil
        )
        let (data, http) = try await perform(request)
        if http.statusCode == 404 { return false }
        try checkResponse(http, data: data)
        return true
    }

    /// Stars or unstars a repository. GitHub replies with 204 No Content on success.
    func setStarred(owner: String, repo: String, starred: Bool) async throws {
        _ = try await sendData(
            method: starred ? "PUT" : "DELETE",
            path: "/user/starred/\(segment(owner))/\(segment(repo))",
            body: starred ? Data() : nil
        )
    }

    func createRepository(name: String, details: String?, isPrivate: Bool) async throws -> Repo {
        struct Body: Encodable {
            let name: String
            let description: String?
            let isPrivate: Bool
            let autoInit: Bool
            let hasIssues: Bool

            enum CodingKeys: String, CodingKey {
                case name, description
                case isPrivate = "private"
                case autoInit = "auto_init"
                case hasIssues = "has_issues"
            }
        }
        let payload = Body(
            name: name,
            description: details,
            isPrivate: isPrivate,
            autoInit: false,
            hasIssues: true
        )
        let body = try JSONEncoder().encode(payload)
        return try await send(method: "POST", path: "/user/repos", body: body)
    }

    func putFile(
        owner: String,
        repo: String,
        path: String,
        content: String,
        message: String,
        branch: String?
    ) async throws {
        struct Body: Encodable {
            let message: String
            let content: String
            let branch: String?
        }
        let payload = Body(
            message: message,
            content: Data(content.utf8).base64EncodedString(),
            branch: branch
        )
        let body = try JSONEncoder().encode(payload)
        let encodedPath = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { segment(String($0)) }
            .joined(separator: "/")
        _ = try await sendData(
            method: "PUT",
            path: "/repos/\(segment(owner))/\(segment(repo))/contents/\(encodedPath)",
            body: body
        )
    }

    // MARK: - Downloads

    /// Downloads a release asset or workflow artifact to a temporary file and returns its URL.
    func downloadFile(from urlString: String, accept: String, filename: String) async throws -> URL {
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https" else {
            throw GitHubError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 180
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("RepoBox", forHTTPHeaderField: "User-Agent")

        let tempURL: URL
        let response: URLResponse
        do {
            (tempURL, response) = try await session.download(for: request)
        } catch let error as URLError {
            throw mapped(error)
        } catch is CancellationError {
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let data = (try? Data(contentsOf: tempURL)) ?? Data()
            throw error(for: http, data: data)
        }

        let safeName = sanitizedFilename(filename, fallback: "download")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RepoBoxDownloads", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(safeName)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: tempURL, to: destination)
            return destination
        } catch {
            throw GitHubError.file(error.localizedDescription)
        }
    }

    // MARK: - Core

    private func segment(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func sanitizedFilename(_ name: String, fallback: String) -> String {
        let last = (name as NSString).lastPathComponent
        let cleaned = last
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return fallback
        }
        return cleaned
    }

    private func makeRequest(
        method: String,
        path: String,
        query: [URLQueryItem],
        body: Data?,
        accept: String?
    ) throws -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.percentEncodedPath = path
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw GitHubError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(accept ?? "application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("RepoBox", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func mapped(_ error: URLError) -> Error {
        if error.code == .cancelled { return CancellationError() }
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed:
            return GitHubError.offline
        case .timedOut:
            return GitHubError.timedOut
        default:
            return GitHubError.network
        }
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw mapped(error)
        } catch is CancellationError {
            throw CancellationError()
        }
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.invalidResponse
        }
        return (data, http)
    }

    private func checkResponse(_ http: HTTPURLResponse, data: Data) throws {
        guard (200..<300).contains(http.statusCode) else {
            throw error(for: http, data: data)
        }
    }

    private func error(for http: HTTPURLResponse, data: Data) -> GitHubError {
        let body = try? JSONDecoder().decode(APIErrorBody.self, from: data)
        let message = body?.displayMessage ?? ""
        if isRateLimited(http: http, message: message) {
            return .rateLimited(reset: resetDate(http: http))
        }
        return .http(status: http.statusCode, message: message)
    }

    private func isRateLimited(http: HTTPURLResponse, message: String) -> Bool {
        if http.statusCode == 429 { return true }
        guard http.statusCode == 403 else { return false }
        let lower = message.lowercased()
        if lower.contains("rate limit") || lower.contains("abuse detection") { return true }
        if http.value(forHTTPHeaderField: "retry-after") != nil { return true }
        if http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" { return true }
        return false
    }

    private func resetDate(http: HTTPURLResponse) -> Date? {
        if let raw = http.value(forHTTPHeaderField: "retry-after")?.trimmingCharacters(in: .whitespaces),
           let seconds = TimeInterval(raw) {
            return Date().addingTimeInterval(seconds)
        }
        if let raw = http.value(forHTTPHeaderField: "x-ratelimit-reset")?.trimmingCharacters(in: .whitespaces),
           let epoch = TimeInterval(raw) {
            return Date(timeIntervalSince1970: epoch)
        }
        return nil
    }

    /// Finds the next page number from GitHub's Link header, for example `rel="next"`.
    private func nextPage(from http: HTTPURLResponse, currentPage: Int) -> Int? {
        guard let link = http.value(forHTTPHeaderField: "Link") else { return nil }
        for part in link.split(separator: ",") {
            let text = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.contains("rel=\"next\"") || text.contains("rel=next") else { continue }
            guard let open = text.firstIndex(of: "<"),
                  let close = text.firstIndex(of: ">"),
                  open < close else { continue }
            let urlText = String(text[text.index(after: open)..<close])
            if let components = URLComponents(string: urlText),
               let value = components.queryItems?.first(where: { $0.name == "page" })?.value,
               let page = Int(value) {
                return page
            }
            return currentPage + 1
        }
        return nil
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try GitHubJSON.decoder().decode(T.self, from: data)
        } catch {
            throw GitHubError.decoding
        }
    }

    private func sendDataWithResponse(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        accept: String? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let request = try makeRequest(method: method, path: path, query: query, body: body, accept: accept)
        let (data, http) = try await perform(request)
        try checkResponse(http, data: data)
        return (data, http)
    }

    private func sendData(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        accept: String? = nil
    ) async throws -> Data {
        try await sendDataWithResponse(method: method, path: path, query: query, body: body, accept: accept).0
    }

    /// Decodes a JSON array and reads the next page number from the Link header.
    private func sendArray<T: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> (items: [T], nextPage: Int?) {
        let (data, http) = try await sendDataWithResponse(method: method, path: path, query: query, body: body)
        let items: [T] = try decode(data)
        let current = Int(query.first { $0.name == "page" }?.value ?? "1") ?? 1
        return (items, nextPage(from: http, currentPage: current))
    }

    private func send<T: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        let data = try await sendData(method: method, path: path, query: query, body: body)
        return try decode(data)
    }
}
