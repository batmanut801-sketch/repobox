import Foundation

enum TokenKind: String, Codable, Sendable {
    case classic
    case fineGrained
    case other
    case unknown

    var title: String {
        switch self {
        case .classic: return "Classic"
        case .fineGrained: return "Fine-grained"
        case .other: return "App or OAuth token"
        case .unknown: return "Unknown type"
        }
    }

    /// GitHub token prefixes: ghp_ is a classic personal token, github_pat_ is fine-grained.
    static func detect(_ raw: String) -> TokenKind {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("ghp_") { return .classic }
        if value.hasPrefix("github_pat_") { return .fineGrained }
        if value.hasPrefix("gho_") || value.hasPrefix("ghu_") || value.hasPrefix("ghs_") || value.hasPrefix("ghr_") {
            return .other
        }
        return .unknown
    }
}

/// Details for one token saved in the app. The token itself is only in the Keychain.
/// These fields are not secret and are saved in UserDefaults.
struct StoredToken: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var kind: TokenKind
    var scopes: [String]
    var login: String?
    var dateAdded: Date
    var expiresAt: Date?
    var lastChecked: Date?
    var lastError: String?
}

struct TokenInspection: Sendable {
    let user: GitHubUser
    let scopes: [String]
    let expiresAt: Date?
}

enum TokenInput {
    /// Cleans a pasted token: trims spaces and line breaks and drops a "Bearer " prefix if present.
    static func normalize(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["Bearer ", "bearer ", "token "] where value.hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }
}

enum TokenDate {
    /// GitHub sends expiry dates like "2026-12-01 10:00:00 UTC" or "2026-12-01 10:00:00 +0100".
    static func parseExpiration(_ raw: String) -> Date? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        if let date = formatter.date(from: cleaned) { return date }
        let normalized = cleaned
            .replacingOccurrences(of: " UTC", with: " +0000")
            .replacingOccurrences(of: " GMT", with: " +0000")
        if let date = formatter.date(from: normalized) { return date }
        return GitHubDate.parse(cleaned)
    }
}

enum AbilityState: Sendable {
    case yes
    case no
    case unknown
}

struct TokenAbility: Identifiable, Sendable {
    let id: String
    let title: String
    let state: AbilityState
    let detail: String
}

struct TokenJob: Identifiable, Hashable, Sendable {
    let id: String
    let shortName: String
    let title: String
    let summary: String
    let why: String
    /// Classic token scopes for this job.
    let scopes: [String]
    /// Fine-grained permissions for this job: parameter name to access level.
    let finePermissions: [String: String]
    let recommended: Bool
}

enum TokenGuide {
    static let jobs: [TokenJob] = [
        TokenJob(
            id: "full",
            shortName: "All jobs",
            title: "All RepoBox jobs (recommended)",
            summary: "Push code, create repositories, change visibility, delete repositories, edit workflow files, and start workflows.",
            why: "Use this one if you want every RepoBox button to work. It needs repo, workflow, and delete_repo. delete_repo is the only extra scope, and RepoBox asks you to type the repository name before it deletes anything.",
            scopes: ["repo", "workflow", "delete_repo"],
            finePermissions: ["contents": "write", "workflows": "write", "actions": "write", "administration": "write"],
            recommended: true
        ),
        TokenJob(
            id: "push",
            shortName: "Push code",
            title: "Push code and create repositories",
            summary: "Read and push code in public and private repositories, and create repositories from starters.",
            why: "repo lets RepoBox see private repositories, create repositories, and commit starter files. workflow lets it commit GitHub Actions files.",
            scopes: ["repo", "workflow"],
            finePermissions: ["contents": "write", "workflows": "write", "actions": "read"],
            recommended: false
        ),
        TokenJob(
            id: "visibility",
            shortName: "Visibility",
            title: "Make a repository public or private",
            summary: "Change a repository between public and private.",
            why: "repo lets RepoBox change repository settings. You also need admin rights on the repository. It cannot delete repositories.",
            scopes: ["repo"],
            finePermissions: ["administration": "write"],
            recommended: false
        ),
        TokenJob(
            id: "delete",
            shortName: "Delete repos",
            title: "Delete repositories",
            summary: "Delete repositories you own or administer.",
            why: "delete_repo lets RepoBox delete a repository for good. repo lets it see the repository first. You also need admin rights on the repository.",
            scopes: ["repo", "delete_repo"],
            finePermissions: ["administration": "write"],
            recommended: false
        ),
        TokenJob(
            id: "read",
            shortName: "Read releases",
            title: "Read releases and repositories only",
            summary: "See repositories, releases, files, Actions runs, and artifacts.",
            why: "repo lets RepoBox read private repositories, releases, and Actions runs. A classic token with repo can also write. For read-only access, make a fine-grained token with Contents: read and Actions: read on selected repositories.",
            scopes: ["repo"],
            finePermissions: ["contents": "read", "actions": "read"],
            recommended: false
        ),
        TokenJob(
            id: "workflow",
            shortName: "Workflows",
            title: "Edit GitHub Actions workflow files",
            summary: "Add or change files in .github/workflows.",
            why: "workflow lets RepoBox commit workflow files. repo lets it push the rest of the code.",
            scopes: ["repo", "workflow"],
            finePermissions: ["contents": "write", "workflows": "write"],
            recommended: false
        )
    ]

    static func job(id: String) -> TokenJob {
        jobs.first { $0.id == id } ?? jobs[0]
    }

    /// Classic token page with the note and scopes filled in. GitHub does not let apps create the token itself.
    static func classicURL(for job: TokenJob) -> URL? {
        var components = URLComponents(string: "https://github.com/settings/tokens/new")
        components?.queryItems = [
            URLQueryItem(name: "description", value: "RepoBox - \(job.shortName)"),
            URLQueryItem(name: "scopes", value: job.scopes.joined(separator: ",")),
            URLQueryItem(name: "default_expires_at", value: "90")
        ]
        return components?.url
    }

    /// Fine-grained token page with the name, description, expiry, and permissions filled in.
    static func fineGrainedURL(for job: TokenJob) -> URL? {
        var components = URLComponents(string: "https://github.com/settings/personal-access-tokens/new")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "name", value: "RepoBox \(job.shortName)"),
            URLQueryItem(name: "description", value: job.summary),
            URLQueryItem(name: "expires_in", value: "90")
        ]
        for key in job.finePermissions.keys.sorted() {
            items.append(URLQueryItem(name: key, value: job.finePermissions[key]))
        }
        components?.queryItems = items
        return components?.url
    }

    /// Plain words for a classic token scope.
    static func scopeDescription(_ scope: String) -> String {
        switch scope {
        case "repo":
            return "Read and push code in private and public repositories. Change repository visibility, create repositories, and read releases and Actions."
        case "public_repo":
            return "Read and push code in public repositories only. No private repositories."
        case "repo:status":
            return "Read and change commit statuses."
        case "repo_deployment":
            return "Read and change deployment statuses."
        case "repo:invite":
            return "Accept or decline repository invitations."
        case "security_events":
            return "Read and write code security alerts."
        case "workflow":
            return "Add and change GitHub Actions workflow files in .github/workflows."
        case "delete_repo":
            return "Delete repositories. This cannot be undone."
        case "admin:org":
            return "Full control of organizations: members, teams, and settings."
        case "write:org":
            return "Read and change organization membership and teams."
        case "read:org":
            return "Read organization membership and teams."
        case "admin:public_key":
            return "Full control of your public SSH keys."
        case "write:public_key":
            return "Add and change public SSH keys."
        case "read:public_key":
            return "Read public SSH keys."
        case "admin:repo_hook":
            return "Full control of repository webhooks."
        case "write:repo_hook":
            return "Add and change repository webhooks."
        case "read:repo_hook":
            return "Read repository webhooks."
        case "admin:gpg_key":
            return "Full control of GPG keys."
        case "write:gpg_key":
            return "Add and change GPG keys."
        case "read:gpg_key":
            return "Read GPG keys."
        case "admin:ssh_signing_key":
            return "Full control of SSH signing keys."
        case "write:ssh_signing_key":
            return "Add and change SSH signing keys."
        case "read:ssh_signing_key":
            return "Read SSH signing keys."
        case "admin:org_hook":
            return "Full control of organization webhooks."
        case "user":
            return "Read and write your profile data."
        case "read:user":
            return "Read your profile data."
        case "user:email":
            return "Read your email addresses."
        case "user:follow":
            return "Follow and unfollow other users."
        case "gist":
            return "Create, read, and change your gists."
        case "notifications":
            return "Read and mark your GitHub notifications."
        case "read:packages":
            return "Download packages from GitHub Packages."
        case "write:packages":
            return "Upload and change packages in GitHub Packages."
        case "delete:packages":
            return "Delete packages from GitHub Packages."
        case "read:project":
            return "Read GitHub Projects."
        case "write:project":
            return "Read and change GitHub Projects."
        case "read:discussion":
            return "Read team discussions."
        case "write:discussion":
            return "Read and change team discussions."
        case "codespace":
            return "Create and manage codespaces."
        case "copilot":
            return "Use GitHub Copilot."
        case "audit_log":
            return "Read the audit log."
        case "read:audit_log":
            return "Read the audit log."
        case "manage_runners:org":
            return "Manage self-hosted runners for an organization."
        case "manage_runners:enterprise":
            return "Manage self-hosted runners for an enterprise."
        default:
            return "GitHub scope \(scope). RepoBox has no plain description for this scope."
        }
    }

    private static let abilityTitles: [(String, String)] = [
        ("releases", "Read releases, files, and Actions"),
        ("push", "Push code and create repositories"),
        ("visibility", "Make a repository public or private"),
        ("workflow", "Edit GitHub Actions workflow files"),
        ("delete", "Delete repositories"),
        ("profile", "Read your GitHub profile")
    ]

    /// What the token can and cannot do, in plain words. Classic scopes come from GitHub.
    /// GitHub does not report fine-grained permissions, so those stay unknown.
    static func abilities(for token: StoredToken) -> [TokenAbility] {
        switch token.kind {
        case .classic:
            guard token.lastChecked != nil, token.lastError == nil else {
                return abilityTitles.map { id, title in
                    TokenAbility(id: id, title: title, state: .unknown, detail: "Tap Refresh from GitHub to read this token's scopes.")
                }
            }
            let scopes = Set(token.scopes)
            let hasRepo = scopes.contains("repo")
            let hasPublic = scopes.contains("public_repo")
            let hasWorkflow = scopes.contains("workflow")
            let hasDelete = scopes.contains("delete_repo")
            return [
                TokenAbility(
                    id: "releases",
                    title: "Read releases, files, and Actions",
                    state: hasRepo || hasPublic ? .yes : .no,
                    detail: hasRepo
                        ? "Works for public and private repositories."
                        : (hasPublic ? "Works for public repositories only. Private repositories are not visible." : "Needs the repo scope.")
                ),
                TokenAbility(
                    id: "push",
                    title: "Push code and create repositories",
                    state: hasRepo ? .yes : .no,
                    detail: hasRepo ? "Works with the repo scope." : "Needs the repo scope."
                ),
                TokenAbility(
                    id: "visibility",
                    title: "Make a repository public or private",
                    state: hasRepo ? .yes : .no,
                    detail: hasRepo
                        ? "Works with the repo scope if you have admin rights on the repository."
                        : "Needs the repo scope and admin rights on the repository."
                ),
                TokenAbility(
                    id: "workflow",
                    title: "Edit GitHub Actions workflow files",
                    state: hasRepo && hasWorkflow ? .yes : .no,
                    detail: hasRepo && hasWorkflow
                        ? "Works with the repo and workflow scopes."
                        : (hasWorkflow ? "Needs the repo scope too." : "Needs the workflow scope and the repo scope.")
                ),
                TokenAbility(
                    id: "delete",
                    title: "Delete repositories",
                    state: hasDelete ? .yes : .no,
                    detail: hasDelete
                        ? "Works with the delete_repo scope if you have admin rights on the repository."
                        : "Needs the delete_repo scope and admin rights on the repository."
                ),
                TokenAbility(
                    id: "profile",
                    title: "Read your GitHub profile",
                    state: .yes,
                    detail: "Works with any valid token."
                )
            ]
        case .fineGrained:
            let checkedOK = token.lastChecked != nil && token.lastError == nil
            let unknownNote = "GitHub does not report fine-grained permissions to apps."
            return [
                TokenAbility(
                    id: "profile",
                    title: "Read your GitHub profile",
                    state: checkedOK ? .yes : .unknown,
                    detail: checkedOK
                        ? "The token worked with GitHub when RepoBox last checked it."
                        : "Tap Refresh from GitHub to check this token."
                ),
                TokenAbility(
                    id: "releases",
                    title: "Read releases, files, and Actions",
                    state: .unknown,
                    detail: "Check on GitHub: Contents: read and Actions: read for the chosen repositories. \(unknownNote)"
                ),
                TokenAbility(
                    id: "push",
                    title: "Push code and create repositories",
                    state: .unknown,
                    detail: "Check on GitHub: Contents: read and write and Workflows: read and write. GitHub may refuse repository creation with a fine-grained token."
                ),
                TokenAbility(
                    id: "visibility",
                    title: "Make a repository public or private",
                    state: .unknown,
                    detail: "Check on GitHub: Administration: read and write, plus admin rights on the repository."
                ),
                TokenAbility(
                    id: "workflow",
                    title: "Edit GitHub Actions workflow files",
                    state: .unknown,
                    detail: "Check on GitHub: Contents: read and write and Workflows: read and write."
                ),
                TokenAbility(
                    id: "delete",
                    title: "Delete repositories",
                    state: .unknown,
                    detail: "Check on GitHub: Administration: read and write, plus admin rights on the repository."
                )
            ]
        case .other, .unknown:
            return abilityTitles.map { id, title in
                TokenAbility(id: id, title: title, state: .unknown, detail: "RepoBox cannot read the permissions of this token type. Check it on GitHub.")
            }
        }
    }
}
