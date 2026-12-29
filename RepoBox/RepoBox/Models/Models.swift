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
    let language: String?

    enum CodingKeys: String, CodingKey {
        case id, name, owner, description, language
        case fullName = "full_name"
        case isPrivate = "private"
        case htmlURL = "html_url"
        case defaultBranch = "default_branch"
        case pushedAt = "pushed_at"
        case updatedAt = "updated_at"
    }

    var ownerLogin: String { owner.login }

    /// The newest change date. RepoBox sorts the list by this date, newest first.
    var sortDate: Date { max(updatedAt ?? .distantPast, pushedAt ?? .distantPast) }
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
}
