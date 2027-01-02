import Foundation

enum GitHubDate {
    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func parse(_ value: String) -> Date? {
        plain.date(from: value) ?? fractional.date(from: value)
    }
}

enum GitHubJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = GitHubDate.parse(raw) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unreadable date: \(raw)")
            }
            return date
        }
        return decoder
    }
}

struct GitHubUser: Decodable, Identifiable, Sendable {
    let id: Int
    let login: String
    let name: String?
}

struct RepoOwner: Decodable, Hashable, Sendable {
    let login: String
}

struct Repo: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let fullName: String
    let owner: RepoOwner
    let description: String?
    let isPrivate: Bool
    let htmlURL: String
    let defaultBranch: String
    let pushedAt: Date?
    let updatedAt: Date?
    let createdAt: Date?
    let language: String?
    let stargazersCount: Int?
    let forksCount: Int?
    let openIssuesCount: Int?
    let archived: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, owner, description, language, archived
        case fullName = "full_name"
        case isPrivate = "private"
        case htmlURL = "html_url"
        case defaultBranch = "default_branch"
        case pushedAt = "pushed_at"
        case updatedAt = "updated_at"
        case createdAt = "created_at"
        case stargazersCount = "stargazers_count"
        case forksCount = "forks_count"
        case openIssuesCount = "open_issues_count"
    }

    var ownerLogin: String { owner.login }
    var isArchived: Bool { archived ?? false }

    /// Returns a copy with a new star count, keeping every other field the same.
    func withStargazersCount(_ count: Int) -> Repo {
        Repo(
            id: id,
            name: name,
            fullName: fullName,
            owner: owner,
            description: description,
            isPrivate: isPrivate,
            htmlURL: htmlURL,
            defaultBranch: defaultBranch,
            pushedAt: pushedAt,
            updatedAt: updatedAt,
            createdAt: createdAt,
            language: language,
            stargazersCount: count,
            forksCount: forksCount,
            openIssuesCount: openIssuesCount,
            archived: archived
        )
    }

    /// Returns a copy with a new archived flag, used after archiving or unarchiving.
    func withArchived(_ archived: Bool) -> Repo {
        Repo(
            id: id,
            name: name,
            fullName: fullName,
            owner: owner,
            description: description,
            isPrivate: isPrivate,
            htmlURL: htmlURL,
            defaultBranch: defaultBranch,
            pushedAt: pushedAt,
            updatedAt: updatedAt,
            createdAt: createdAt,
            language: language,
            stargazersCount: stargazersCount,
            forksCount: forksCount,
            openIssuesCount: openIssuesCount,
            archived: archived
        )
    }

    /// The newest change date. RepoBox sorts the list by this date, newest first.
    var sortDate: Date { max(updatedAt ?? .distantPast, pushedAt ?? .distantPast) }
}

/// One page of results from a paginated GitHub endpoint.
struct Page<Item: Sendable>: Sendable {
    let items: [Item]
    let nextPage: Int?

    var hasMore: Bool { nextPage != nil }
}

/// The token's hourly GitHub API limit, from GET /rate_limit.
struct RateLimitStatus: Sendable {
    let limit: Int
    let remaining: Int
    let used: Int
    let reset: Date

    var fractionRemaining: Double {
        guard limit > 0 else { return 0 }
        return Double(remaining) / Double(limit)
    }
}

struct RateLimitResponse: Decodable, Sendable {
    let resources: RateLimitResources
}

struct RateLimitResources: Decodable, Sendable {
    let core: RateLimitBucket
}

struct RateLimitBucket: Decodable, Sendable {
    let limit: Int
    let remaining: Int
    let reset: Int
    let used: Int
}

struct ReleaseAsset: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let size: Int
    let contentType: String?
    let createdAt: Date
    let updatedAt: Date?
    let browserDownloadURL: String
    let url: String
    let downloadCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, size, url
        case contentType = "content_type"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case browserDownloadURL = "browser_download_url"
        case downloadCount = "download_count"
    }

    var displayDate: Date { updatedAt ?? createdAt }
}

struct Release: Decodable, Identifiable, Sendable {
    let id: Int
    let tagName: String
    let name: String?
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let createdAt: Date
    let publishedAt: Date?
    let htmlURL: String
    let assets: [ReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case id, name, body, draft, prerelease, assets
        case tagName = "tag_name"
        case createdAt = "created_at"
        case publishedAt = "published_at"
        case htmlURL = "html_url"
    }

    /// Short label for the release. Uses the release name when set, else the tag (for example ipa-9).
    var shortLabel: String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? tagName : trimmed
    }

    var displayDate: Date { publishedAt ?? createdAt }

    /// Returns a copy of the release with only the given assets, used when a file search matches some files.
    func showingOnlyAssets(_ assets: [ReleaseAsset]) -> Release {
        Release(
            id: id,
            tagName: tagName,
            name: name,
            body: body,
            draft: draft,
            prerelease: prerelease,
            createdAt: createdAt,
            publishedAt: publishedAt,
            htmlURL: htmlURL,
            assets: assets
        )
    }
}

struct WorkflowsResponse: Decodable, Sendable {
    let totalCount: Int
    let workflows: [WorkflowDefinition]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case workflows
    }
}

struct WorkflowDefinition: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let path: String
    let state: String
    let htmlURL: String
    let createdAt: Date?
    let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, path, state
        case htmlURL = "html_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var isActive: Bool { state == "active" }

    /// Returns a copy with a new state, used after enabling or disabling the workflow.
    func withState(_ state: String) -> WorkflowDefinition {
        WorkflowDefinition(
            id: id,
            name: name,
            path: path,
            state: state,
            htmlURL: htmlURL,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

struct Branch: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let commit: BranchCommit?

    var id: String { name }
    var sha: String? { commit?.sha }
}

struct BranchCommit: Decodable, Hashable, Sendable {
    let sha: String?
}

struct TopicsResponse: Decodable, Sendable {
    let names: [String]
}

struct CommitSummary: Decodable, Identifiable, Sendable {
    let sha: String
    let htmlURL: String
    let commit: CommitDetail
    let author: CommitUser?

    enum CodingKeys: String, CodingKey {
        case sha, commit, author
        case htmlURL = "html_url"
    }

    var id: String { sha }

    /// The first line of the commit message, our label for the commit in the list.
    var title: String {
        let message = commit.message ?? ""
        let firstLine = message
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init) ?? ""
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Commit \(shortSHA)" : trimmed
    }

    /// Seven-character SHA used in the list; copying copies the full SHA.
    var shortSHA: String { String(sha.prefix(7)) }

    /// GitHub login when GitHub links the commit to an account, otherwise the commit author's name.
    var authorDisplayName: String {
        if let login = author?.login?.trimmingCharacters(in: .whitespacesAndNewlines), !login.isEmpty {
            return login
        }
        if let name = commit.author?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return "Unknown author"
    }

    var date: Date? {
        commit.author?.date ?? commit.committer?.date
    }
}

struct CommitDetail: Decodable, Sendable {
    let message: String?
    let author: CommitPerson?
    let committer: CommitPerson?
}

struct CommitPerson: Decodable, Sendable {
    let name: String?
    let date: Date?
}

struct CommitUser: Decodable, Sendable {
    let login: String?
}

struct Issue: Decodable, Identifiable, Sendable {
    let id: Int
    let number: Int
    let title: String
    let body: String?
    let state: String
    let user: IssueUser?
    let labels: [IssueLabel]
    let comments: Int
    let createdAt: Date
    let updatedAt: Date?
    let closedAt: Date?
    let htmlURL: String
    let pullRequest: IssuePullRequest?

    enum CodingKeys: String, CodingKey {
        case id, number, title, body, state, user, labels, comments
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case closedAt = "closed_at"
        case htmlURL = "html_url"
        case pullRequest = "pull_request"
    }

    /// GitHub's issues endpoint also returns pull requests; RepoBox skips those in the Issues list.
    var isPullRequest: Bool { pullRequest != nil }

    var authorDisplayName: String {
        if let login = user?.login?.trimmingCharacters(in: .whitespacesAndNewlines), !login.isEmpty {
            return login
        }
        return "Unknown author"
    }

    /// Returns a copy with a new state, used after closing or reopening the issue.
    func withState(_ state: String) -> Issue {
        Issue(
            id: id,
            number: number,
            title: title,
            body: body,
            state: state,
            user: user,
            labels: labels,
            comments: comments,
            createdAt: createdAt,
            updatedAt: updatedAt,
            closedAt: closedAt,
            htmlURL: htmlURL,
            pullRequest: pullRequest
        )
    }
}

struct IssueComment: Decodable, Identifiable, Sendable {
    let id: Int
    let body: String?
    let user: IssueUser?
    let createdAt: Date
    let updatedAt: Date?
    let htmlURL: String?

    enum CodingKeys: String, CodingKey {
        case id, body, user
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case htmlURL = "html_url"
    }

    var authorDisplayName: String {
        if let login = user?.login?.trimmingCharacters(in: .whitespacesAndNewlines), !login.isEmpty {
            return login
        }
        return "Unknown author"
    }
}

struct IssueUser: Decodable, Sendable {
    let login: String?
}

struct IssueLabel: Decodable, Identifiable, Sendable {
    let name: String
    let color: String?

    var id: String { name }
}

struct IssuePullRequest: Decodable, Sendable {
    let url: String?
}

struct RepoContentItem: Decodable, Identifiable, Sendable {
    let name: String
    let path: String
    let size: Int?
    let type: String
    let htmlURL: String?

    enum CodingKeys: String, CodingKey {
        case name, path, size, type
        case htmlURL = "html_url"
    }

    var id: String { path }
    var isDirectory: Bool { type == "dir" }
}

struct PullRequest: Decodable, Identifiable, Sendable {
    let id: Int
    let number: Int
    let title: String
    let user: PullRequestUser?
    let state: String
    let draft: Bool?
    let createdAt: Date
    let updatedAt: Date?
    let closedAt: Date?
    let mergedAt: Date?
    let htmlURL: String
    let head: PullRequestRef
    let base: PullRequestRef
    let comments: Int?

    enum CodingKeys: String, CodingKey {
        case id, number, title, user, state, draft, comments, head, base
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case closedAt = "closed_at"
        case mergedAt = "merged_at"
        case htmlURL = "html_url"
    }

    var isDraft: Bool { draft ?? false }

    var authorDisplayName: String {
        if let login = user?.login?.trimmingCharacters(in: .whitespacesAndNewlines), !login.isEmpty {
            return login
        }
        return "Unknown author"
    }

    var headBranch: String { head.ref ?? "unknown" }
    var baseBranch: String { base.ref ?? "unknown" }
    var branchLine: String { "\(headBranch) → \(baseBranch)" }
    var commentCount: Int { comments ?? 0 }
}

struct PullRequestUser: Decodable, Sendable {
    let login: String?
}

struct PullRequestRef: Decodable, Sendable {
    let ref: String?
}

struct VariablesResponse: Decodable, Sendable {
    let totalCount: Int
    let variables: [ActionVariable]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case variables
    }
}

struct ActionVariable: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let value: String
    let createdAt: Date?
    let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case name, value
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var id: String { name }

    /// Returns a copy with a new value, used after editing the variable.
    func withValue(_ value: String) -> ActionVariable {
        ActionVariable(name: name, value: value, createdAt: createdAt, updatedAt: updatedAt)
    }
}

struct RepoLabel: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let color: String?
    let description: String?
}

struct RepoEvent: Decodable, Identifiable, Sendable {
    let id: String
    let type: String?
    let actor: EventActor?
    let repo: EventRepo?
    let payload: EventPayload?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, type, actor, repo, payload
        case createdAt = "created_at"
    }

    var eventType: String { type ?? "" }

    var actorLogin: String {
        if let login = actor?.login?.trimmingCharacters(in: .whitespacesAndNewlines), !login.isEmpty {
            return login
        }
        if let display = actor?.displayLogin?.trimmingCharacters(in: .whitespacesAndNewlines), !display.isEmpty {
            return display
        }
        return "Unknown actor"
    }

    var repoName: String {
        repo?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Readable action phrase, for example "pushed to main" or "opened an issue".
    var readableLabel: String {
        let action = payload?.action?.lowercased() ?? ""
        switch eventType {
        case "PushEvent":
            if let branch = branchName(from: payload?.ref) {
                return "pushed to \(branch)"
            }
            return "pushed commits"
        case "IssuesEvent":
            return issuePhrase(action)
        case "PullRequestEvent":
            if action == "closed", payload?.pullRequest?.merged == true {
                return "merged a pull request"
            }
            return pullRequestPhrase(action)
        case "IssueCommentEvent":
            return "commented on an issue"
        case "CommitCommentEvent":
            return "commented on a commit"
        case "PullRequestReviewEvent":
            return "reviewed a pull request"
        case "PullRequestReviewCommentEvent":
            return "commented on a pull request"
        case "CreateEvent":
            let refType = (payload?.refType ?? "").lowercased()
            if let ref = payload?.ref, !ref.isEmpty {
                switch refType {
                case "branch": return "created a branch \(ref)"
                case "tag": return "created tag \(ref)"
                default: return "created \(ref)"
                }
            }
            if refType == "repository" { return "created the repository" }
            return "created something"
        case "DeleteEvent":
            let refType = (payload?.refType ?? "").lowercased()
            if let ref = payload?.ref, !ref.isEmpty {
                if refType == "branch" { return "deleted a branch \(ref)" }
                if refType == "tag" { return "deleted tag \(ref)" }
                return "deleted \(ref)"
            }
            return "deleted something"
        case "ForkEvent":
            return "forked the repository"
        case "WatchEvent":
            return "starred the repository"
        case "ReleaseEvent":
            return action == "published" || action.isEmpty ? "published a release" : "updated a release"
        case "MemberEvent":
            return action == "added" || action.isEmpty ? "added a collaborator" : "updated collaborators"
        case "PublicEvent":
            return "made the repository public"
        case "GollumEvent":
            return "updated the wiki"
        case "SponsorshipEvent":
            return "sponsored the repository"
        default:
            return "\(humanizedType) event"
        }
    }

    /// SF Symbol name for the event type.
    var iconName: String {
        switch eventType {
        case "PushEvent": return "arrow.up.circle"
        case "IssuesEvent": return "exclamationmark.circle"
        case "PullRequestEvent", "PullRequestReviewEvent", "PullRequestReviewCommentEvent":
            return "arrow.triangle.branch"
        case "IssueCommentEvent", "CommitCommentEvent": return "bubble.left"
        case "CreateEvent": return "plus.circle"
        case "DeleteEvent": return "trash"
        case "ForkEvent": return "arrow.triangle.branch"
        case "WatchEvent": return "star"
        case "ReleaseEvent": return "tag"
        case "MemberEvent": return "person.crop.circle"
        case "PublicEvent": return "eye"
        case "GollumEvent": return "book"
        default: return "clock.arrow.circlepath"
        }
    }

    /// GitHub link for the event when one can be built from its payload.
    var linkURL: URL? {
        let candidates: [String?] = [
            payload?.issue?.htmlURL,
            payload?.pullRequest?.htmlURL,
            payload?.comment?.htmlURL,
            payload?.release?.htmlURL,
            payload?.forkee?.htmlURL,
            payload?.member?.htmlURL,
            payload?.review?.htmlURL,
            payload?.pages?.first?.htmlURL
        ]
        if let raw = candidates.compactMap({ $0 }).first, let url = URL(string: raw) {
            return url
        }
        let repoPath = repoName
        guard !repoPath.isEmpty else { return nil }
        if eventType == "PushEvent", let head = payload?.head, !head.isEmpty {
            return URL(string: "https://github.com/\(repoPath)/commit/\(head)")
        }
        if eventType == "CreateEvent", let ref = payload?.ref, !ref.isEmpty {
            let refType = (payload?.refType ?? "").lowercased()
            let encodedRef = ref.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ref
            if refType == "branch" {
                return URL(string: "https://github.com/\(repoPath)/tree/\(encodedRef)")
            }
            if refType == "tag" {
                return URL(string: "https://github.com/\(repoPath)/releases/tag/\(encodedRef)")
            }
            if refType == "repository" {
                return URL(string: "https://github.com/\(repoPath)")
            }
        }
        if eventType == "WatchEvent" || eventType == "PublicEvent" || eventType == "ForkEvent" {
            return URL(string: "https://github.com/\(repoPath)")
        }
        return nil
    }

    private var humanizedType: String {
        var name = eventType
        if name.hasSuffix("Event") {
            name.removeLast(5)
        }
        guard !name.isEmpty else { return "activity" }
        var result = ""
        for (index, character) in name.enumerated() {
            if index > 0, character.isUppercase {
                result.append(" ")
            }
            result.append(character)
        }
        return result.lowercased()
    }

    private func branchName(from ref: String?) -> String? {
        guard let ref, !ref.isEmpty else { return nil }
        if ref.hasPrefix("refs/heads/") {
            return String(ref.dropFirst("refs/heads/".count))
        }
        return ref
    }

    private func issuePhrase(_ action: String) -> String {
        switch action {
        case "opened": return "opened an issue"
        case "closed": return "closed an issue"
        case "reopened": return "reopened an issue"
        case "edited": return "edited an issue"
        case "deleted": return "deleted an issue"
        case "labeled": return "labeled an issue"
        case "unlabeled": return "unlabeled an issue"
        case "assigned": return "assigned an issue"
        case "transferred": return "transferred an issue"
        default: return action.isEmpty ? "updated an issue" : "\(action) an issue"
        }
    }

    private func pullRequestPhrase(_ action: String) -> String {
        switch action {
        case "opened": return "opened a pull request"
        case "closed": return "closed a pull request"
        case "reopened": return "reopened a pull request"
        case "edited": return "edited a pull request"
        case "synchronize", "synchronized": return "updated a pull request"
        case "ready_for_review": return "marked a pull request ready for review"
        case "converted_to_draft": return "converted a pull request to draft"
        default: return action.isEmpty ? "updated a pull request" : "\(action) a pull request"
        }
    }
}

struct EventActor: Decodable, Sendable {
    let login: String?
    let displayLogin: String?

    enum CodingKeys: String, CodingKey {
        case login
        case displayLogin = "display_login"
    }
}

struct EventRepo: Decodable, Sendable {
    let name: String?
}

struct EventLink: Decodable, Sendable {
    let htmlURL: String?
    let merged: Bool?

    enum CodingKeys: String, CodingKey {
        case htmlURL = "html_url"
        case merged
    }
}

struct EventPayload: Decodable, Sendable {
    let action: String?
    let ref: String?
    let refType: String?
    let head: String?
    let issue: EventLink?
    let pullRequest: EventLink?
    let comment: EventLink?
    let release: EventLink?
    let forkee: EventLink?
    let member: EventLink?
    let review: EventLink?
    let pages: [EventLink]?

    enum CodingKeys: String, CodingKey {
        case action, ref, head, issue, comment, release, forkee, member, review, pages
        case refType = "ref_type"
        case pullRequest = "pull_request"
    }
}

struct Contributor: Decodable, Identifiable, Sendable {
    let userId: Int?
    let login: String?
    let name: String?
    let email: String?
    let avatarURL: String?
    let htmlURL: String?
    let contributions: Int

    enum CodingKeys: String, CodingKey {
        case login, name, email, contributions
        case userId = "id"
        case avatarURL = "avatar_url"
        case htmlURL = "html_url"
    }

    var id: String {
        if let login, !login.isEmpty { return login }
        if let email, !email.isEmpty { return email }
        if let name, !name.isEmpty { return "\(name)-\(contributions)" }
        return "contributor-\(contributions)"
    }

    var displayName: String {
        if let login = login?.trimmingCharacters(in: .whitespacesAndNewlines), !login.isEmpty {
            return login
        }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return "Anonymous contributor"
    }

    var profileURL: URL? {
        if let htmlURL, let url = URL(string: htmlURL) {
            return url
        }
        if let login, !login.isEmpty {
            return URL(string: "https://github.com/\(login)")
        }
        return nil
    }
}

struct WorkflowRunsResponse: Decodable, Sendable {
    let workflowRuns: [WorkflowRun]

    enum CodingKeys: String, CodingKey {
        case workflowRuns = "workflow_runs"
    }
}

struct WorkflowRun: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String?
    let displayTitle: String?
    let runNumber: Int
    let status: String
    let conclusion: String?
    let headBranch: String?
    let event: String
    let htmlURL: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, status, conclusion, event
        case displayTitle = "display_title"
        case runNumber = "run_number"
        case headBranch = "head_branch"
        case htmlURL = "html_url"
        case createdAt = "created_at"
    }

    var isCompleted: Bool { status == "completed" }

    /// True while the run is queued, running, or waiting, so it can be cancelled.
    var canCancel: Bool { !isCompleted }

    /// True only for completed runs that failed or were cancelled. Only those runs may be deleted.
    /// Running, queued, waiting, and successful runs are never deletable.
    var canDelete: Bool {
        guard status == "completed" else { return false }
        switch conclusion ?? "" {
        case "failure", "cancelled", "timed_out", "startup_failure":
            return true
        default:
            return false
        }
    }

    /// Returns a copy with a new status and conclusion, used to show a run as cancelled in the list.
    func with(status: String, conclusion: String?) -> WorkflowRun {
        WorkflowRun(
            id: id,
            name: name,
            displayTitle: displayTitle,
            runNumber: runNumber,
            status: status,
            conclusion: conclusion,
            headBranch: headBranch,
            event: event,
            htmlURL: htmlURL,
            createdAt: createdAt
        )
    }
}

struct WorkflowJobsResponse: Decodable, Sendable {
    let totalCount: Int
    let jobs: [WorkflowJob]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case jobs
    }
}

struct WorkflowJob: Decodable, Identifiable, Sendable {
    let id: Int
    let runID: Int
    let name: String
    let status: String
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?
    let htmlURL: String
    let steps: [WorkflowStep]?

    enum CodingKeys: String, CodingKey {
        case id, name, status, conclusion, steps
        case runID = "run_id"
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case htmlURL = "html_url"
    }

    var stepList: [WorkflowStep] { steps ?? [] }
}

struct WorkflowStep: Decodable, Identifiable, Sendable {
    let number: Int
    let name: String
    let status: String
    let conclusion: String?
    let startedAt: Date?
    let completedAt: Date?

    enum CodingKeys: String, CodingKey {
        case number, name, status, conclusion
        case startedAt = "started_at"
        case completedAt = "completed_at"
    }

    var id: Int { number }
}

struct ArtifactsResponse: Decodable, Sendable {
    let artifacts: [Artifact]
}

struct Artifact: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    let sizeInBytes: Int
    let url: String
    let archiveDownloadURL: String
    let expired: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, url, expired
        case sizeInBytes = "size_in_bytes"
        case archiveDownloadURL = "archive_download_url"
        case createdAt = "created_at"
    }
}

struct APIErrorBody: Decodable, Sendable {
    let message: String?
    let errors: [APIErrorDetail]?

    private enum CodingKeys: String, CodingKey {
        case message, errors
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try? container.decode(String.self, forKey: .message)
        if let details = try? container.decode([APIErrorDetail].self, forKey: .errors) {
            errors = details
        } else if let strings = try? container.decode([String].self, forKey: .errors) {
            errors = strings.map { APIErrorDetail(resource: nil, field: nil, code: nil, message: $0) }
        } else {
            errors = nil
        }
    }

    /// The API message with any field errors joined in, so 422 replies explain what to fix.
    var displayMessage: String {
        let base = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let details = (errors ?? []).compactMap(\.text).filter { !$0.isEmpty }
        if details.isEmpty { return base }
        if base.isEmpty { return details.joined(separator: "; ") }
        return "\(base): \(details.joined(separator: "; "))"
    }
}

struct APIErrorDetail: Decodable, Sendable {
    let resource: String?
    let field: String?
    let code: String?
    let message: String?

    var text: String? {
        if let message, !message.isEmpty { return message }
        var parts: [String] = []
        if let field, !field.isEmpty { parts.append(field) }
        if let code, !code.isEmpty {
            parts.append(code.replacingOccurrences(of: "_", with: " "))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
