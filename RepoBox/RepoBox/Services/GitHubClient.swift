import Foundation

enum GitHubError: LocalizedError {
    case noToken
    case network
    case invalidResponse
    case file(String)
    case http(status: Int, message: String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "Add a GitHub token in Tokens first."
        case .network:
            return "Could not reach GitHub. Check your internet connection and try again."
        case .invalidResponse:
            return "GitHub sent a reply the app could not read."
        case .file(let detail):
            return "Could not save the file: \(detail)"
        case .http(let status, let message):
            return GitHubError.plainMessage(status: status, apiMessage: message)
        case .decoding:
            return "GitHub sent data in a format the app could not read."
        }
    }

    static func plainMessage(status: Int, apiMessage: String) -> String {
        let detail = apiMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        switch status {
        case 401:
            return "GitHub did not accept the token. Check the token in Settings."
        case 403:
            if detail.lowercased().contains("rate limit") {
                return "GitHub rate limit reached. Wait a few minutes and try again."
            }
            if detail.isEmpty {
                return "GitHub refused this action. Check that your token has the repo, workflow, and delete_repo scopes."
            }
            return "GitHub refused this action: \(detail) To delete a repository, the classic token needs the delete_repo scope and admin rights on the repository."
        case 404:
            return detail.isEmpty
                ? "Not found on GitHub. Check your token scopes and the repository name."
                : "Not found on GitHub: \(detail)"
        case 422:
            return detail.isEmpty
                ? "GitHub could not accept these values."
                : "GitHub could not accept these values: \(detail)"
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
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw GitHubError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.message ?? ""
            throw GitHubError.http(status: http.statusCode, message: message)
        }
        let user: GitHubUser
        do {
            user = try GitHubJSON.decoder().decode(GitHubUser.self, from: data)
        } catch {
            throw GitHubError.decoding
        }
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

    func repositories() async throws -> [Repo] {
        try await send(method: "GET", path: "/user/repos", query: [
            URLQueryItem(name: "per_page", value: "100"),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member")
        ])
    }

    func releases(owner: String, repo: String) async throws -> [Release] {
        try await send(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/releases",
            query: [URLQueryItem(name: "per_page", value: "30")]
        )
    }

    func workflowRuns(owner: String, repo: String) async throws -> [WorkflowRun] {
        let response: WorkflowRunsResponse = try await send(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs",
            query: [URLQueryItem(name: "per_page", value: "20")]
        )
        return response.workflowRuns
    }

    func workflowJobs(owner: String, repo: String, runID: Int) async throws -> [WorkflowJob] {
        let response: WorkflowJobsResponse = try await send(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/jobs",
            query: [URLQueryItem(name: "per_page", value: "100")]
        )
        return response.jobs
    }

    func artifacts(owner: String, repo: String, runID: Int) async throws -> [Artifact] {
        let response: ArtifactsResponse = try await send(
            method: "GET",
            path: "/repos/\(segment(owner))/\(segment(repo))/actions/runs/\(runID)/artifacts",
            query: [URLQueryItem(name: "per_page", value: "100")]
        )
        return response.artifacts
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
        guard let url = URL(string: urlString) else {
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
            if error.code == .cancelled { throw CancellationError() }
            throw GitHubError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let data = (try? Data(contentsOf: tempURL)) ?? Data()
            let message = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.message ?? ""
            throw GitHubError.http(status: http.statusCode, message: message)
        }

        let rawName = (filename as NSString).lastPathComponent
        let safeName = rawName.isEmpty ? "download" : rawName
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

    private func sendData(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        accept: String? = nil
    ) async throws -> Data {
        let request = try makeRequest(method: method, path: path, query: query, body: body, accept: accept)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw GitHubError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.message ?? ""
            throw GitHubError.http(status: http.statusCode, message: message)
        }
        return data
    }

    private func send<T: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        let data = try await sendData(method: method, path: path, query: query, body: body)
        do {
            return try GitHubJSON.decoder().decode(T.self, from: data)
        } catch {
            throw GitHubError.decoding
        }
    }
}
