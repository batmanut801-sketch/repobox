import SwiftUI
import UIKit

struct RepoDetailView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var repo: Repo
    @State private var tab: DetailTab = .releases

    @State private var releases: [Release] = []
    @State private var isLoadingReleases = false
    @State private var releasesError: String?
    @State private var hasLoadedReleases = false
    @State private var releaseQuery = ""
    @State private var pendingReleaseDelete: Release?
    @State private var deletingReleaseID: Int?
    @State private var editingRelease: Release?

    @State private var runs: [WorkflowRun] = []
    @State private var isLoadingRuns = false
    @State private var runsError: String?
    @State private var hasLoadedRuns = false

    @State private var workflows: [WorkflowDefinition] = []
    @State private var isLoadingWorkflows = false
    @State private var workflowsError: String?
    @State private var hasLoadedWorkflows = false
    @State private var pendingWorkflow: WorkflowDefinition?
    @State private var pendingWorkflowToggle: PendingWorkflowToggle?
    @State private var togglingWorkflowID: Int?

    @State private var branches: [Branch] = []
    @State private var isLoadingBranches = false
    @State private var branchesError: String?
    @State private var hasLoadedBranches = false
    @State private var branchesNextPage: Int?
    @State private var isLoadingMoreBranches = false
    @State private var pendingBranchDelete: Branch?
    @State private var deletingBranchName: String?
    @State private var branchToRename: Branch?
    @State private var showNewBranch = false

    @State private var releasesNextPage: Int?
    @State private var runsNextPage: Int?
    @State private var isLoadingMoreReleases = false
    @State private var isLoadingMoreRuns = false
    @State private var runFilter: RunFilter = .all

    @State private var isStarred = false
    @State private var starBusy = false
    @State private var hasCheckedStar = false

    @State private var topics: [String] = []
    @State private var hasLoadedTopics = false
    @State private var showEditSheet = false
    @State private var showNewRelease = false
    @State private var isDownloadingZip = false

    @State private var pendingPrivate: Bool?
    @State private var visibilityBusy = false
    @State private var visibilityError: String?
    @State private var pendingArchive: Bool?
    @State private var archiveBusy = false
    @State private var actionError: String?

    @State private var showDeleteSheet = false

    @State private var pendingRunDelete: PendingRunDelete?
    @State private var pendingRunCancel: WorkflowRun?
    @State private var pendingRunRerun: WorkflowRun?
    @State private var deletingRunID: Int?
    @State private var cancelingRunID: Int?
    @State private var rerunningRunID: Int?
    @State private var isBulkDeleting = false
    @State private var bulkDeleteProgress: String?

    @State private var safariItem: SafariItem?
    @State private var exportItem: ExportItem?
    @State private var busyReleaseAssetID: Int?
    @State private var toast: String?

    enum DetailTab: String, CaseIterable, Identifiable {
        case releases = "Releases"
        case actions = "Actions"
        case branches = "Branches"
        var id: String { rawValue }
    }

    enum RunFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case failed = "Failed"
        case running = "Running"
        var id: String { rawValue }
    }

    private enum PendingRunDelete {
        case single(WorkflowRun)
        case all([WorkflowRun])
    }

    private struct PendingWorkflowToggle {
        let workflow: WorkflowDefinition
        let enable: Bool
    }

    init(repo: Repo) {
        _repo = State(initialValue: repo)
    }

    var body: some View {
        detailConfirmations(
            detailRunDialogs(
                detailBranchDialogs(
                    detailEditors(
                        detailBranchSheets(
                            detailSheets(lifecycleScreen)
                        )
                    )
                )
            )
        )
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerCard
                filesCard
                downloadZipCard
                readmeCard
                commitsCard
                issuesCard
                labelsCard
                contributorsCard
                activityCard
                pullRequestsCard
                variablesCard
                visibilityCard
                if let visibilityError {
                    ErrorBanner(message: visibilityError)
                }

                Picker("Section", selection: $tab) {
                    ForEach(DetailTab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                switch tab {
                case .releases:
                    releasesSection
                case .actions:
                    actionsSection
                case .branches:
                    branchesSection
                }

                archiveCard
                dangerZoneCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }

    private var lifecycleScreen: some View {
        scrollContent
            .background(AppBackground())
            .navigationTitle(repo.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") {
                        showEditSheet = true
                    }
                    .accessibilityLabel("Edit repository details")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await refreshCurrentTab()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isRefreshingCurrentTab)
                    .accessibilityLabel("Refresh from GitHub")
                }
            }
            .refreshable {
                await refreshCurrentTab()
            }
            .task {
                if !hasLoadedReleases {
                    await loadReleases()
                }
                await loadStarState()
                await loadTopics()
            }
            .onChange(of: tab) { _, newValue in
                switch newValue {
                case .releases:
                    break
                case .actions:
                    if !hasLoadedRuns && !isLoadingRuns {
                        Task { await loadRuns() }
                    }
                    if !hasLoadedWorkflows && !isLoadingWorkflows {
                        Task { await loadWorkflows() }
                    }
                case .branches:
                    if !hasLoadedBranches && !isLoadingBranches {
                        Task { await loadBranches(reset: true) }
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    ToastView(text: toast)
                }
            }
    }

    private func detailConfirmations<Base: View>(_ base: Base) -> some View {
        base
            .confirmationDialog(confirmTitle, isPresented: confirmPresented, titleVisibility: .visible) {
                Button(confirmButtonTitle, role: pendingPrivate == true ? ButtonRole.destructive : nil) {
                    if let target = pendingPrivate {
                        pendingPrivate = nil
                        Task { await applyVisibility(isPrivate: target) }
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingPrivate = nil
                }
            } message: {
                Text(confirmMessage)
            }
            .confirmationDialog(archiveConfirmTitle, isPresented: archiveConfirmPresented, titleVisibility: .visible) {
                Button(archiveConfirmButtonTitle) {
                    if let target = pendingArchive {
                        pendingArchive = nil
                        Task { await applyArchive(isArchived: target) }
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingArchive = nil
                }
            } message: {
                Text(archiveConfirmMessage)
            }
            .confirmationDialog(
                "Delete this release?",
                isPresented: releaseDeletePresented,
                titleVisibility: .visible,
                presenting: pendingReleaseDelete
            ) { release in
                Button("Delete release", role: .destructive) {
                    pendingReleaseDelete = nil
                    Task { await deleteRelease(release) }
                }
                Button("Cancel", role: .cancel) {
                    pendingReleaseDelete = nil
                }
            } message: { release in
                Text("This deletes the release \(release.shortLabel) and its attached files from \(repo.name). The git tag \(release.tagName) stays in the repository. This cannot be undone.")
            }
    }

    private func detailRunDialogs<Base: View>(_ base: Base) -> some View {
        base
            .confirmationDialog(
                runDeleteTitle,
                isPresented: runDeletePresented,
                titleVisibility: .visible,
                presenting: pendingRunDelete
            ) { target in
                switch target {
                case .single(let run):
                    Button("Delete run", role: .destructive) {
                        pendingRunDelete = nil
                        Task { await deleteRun(run) }
                    }
                case .all(let targets):
                    Button("Delete \(targets.count) \(targets.count == 1 ? "run" : "runs")", role: .destructive) {
                        pendingRunDelete = nil
                        Task { await deleteFailedRuns(targets) }
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingRunDelete = nil
                }
            } message: { target in
                Text(runDeleteMessage(for: target))
            }
            .confirmationDialog(
                "Cancel this workflow run?",
                isPresented: runCancelPresented,
                titleVisibility: .visible,
                presenting: pendingRunCancel
            ) { run in
                Button("Cancel run", role: .destructive) {
                    pendingRunCancel = nil
                    Task { await cancelRun(run) }
                }
                Button("Keep running", role: .cancel) {
                    pendingRunCancel = nil
                }
            } message: { run in
                Text("This asks GitHub to stop the \(run.statusText.lowercased()) run \(run.name ?? "Workflow") #\(run.runNumber) in \(repo.name). Work already done is kept, and you can start it again.")
            }
            .confirmationDialog(
                "Rerun failed jobs?",
                isPresented: runRerunPresented,
                titleVisibility: .visible,
                presenting: pendingRunRerun
            ) { run in
                Button("Rerun failed jobs") {
                    pendingRunRerun = nil
                    Task { await rerunFailedJobs(run) }
                }
                Button("Cancel", role: .cancel) {
                    pendingRunRerun = nil
                }
            } message: { run in
                Text("This asks GitHub to rerun the failed jobs, and the jobs that depend on them, for \(run.name ?? "Workflow") #\(run.runNumber) in \(repo.name). Successful jobs stay as they are.")
            }
    }

    private func detailBranchDialogs<Base: View>(_ base: Base) -> some View {
        base
            .confirmationDialog(
                "Delete this branch?",
                isPresented: branchDeletePresented,
                titleVisibility: .visible,
                presenting: pendingBranchDelete
            ) { branch in
                Button("Delete branch", role: .destructive) {
                    pendingBranchDelete = nil
                    Task { await deleteBranch(branch) }
                }
                Button("Cancel", role: .cancel) {
                    pendingBranchDelete = nil
                }
            } message: { branch in
                Text("This deletes \(branch.name) from \(repo.name), along with any commits that exist only on that branch. This cannot be undone.")
            }
            .confirmationDialog(
                workflowToggleTitle,
                isPresented: workflowTogglePresented,
                titleVisibility: .visible,
                presenting: pendingWorkflowToggle
            ) { request in
                Button(request.enable ? "Enable workflow" : "Disable workflow") {
                    pendingWorkflowToggle = nil
                    Task { await setWorkflowEnabled(request.workflow, enabled: request.enable) }
                }
                Button("Cancel", role: .cancel) {
                    pendingWorkflowToggle = nil
                }
            } message: { request in
                Text(workflowToggleMessage(for: request))
            }
    }

    private func detailEditors<Base: View>(_ base: Base) -> some View {
        base
            .sheet(isPresented: $showEditSheet) {
                EditRepoDetailsSheet(
                    repo: repo,
                    topics: topics,
                    needsTopicsLoad: !hasLoadedTopics
                ) { updatedRepo, updatedTopics in
                    repositoryDetailsSaved(updatedRepo, topics: updatedTopics)
                }
                .environmentObject(app)
            }
            .sheet(isPresented: $showNewRelease) {
                NewReleaseSheet(owner: repo.ownerLogin, repoName: repo.name) {
                    releaseCreated()
                }
                .environmentObject(app)
            }
            .sheet(item: $editingRelease) { release in
                EditReleaseSheet(
                    owner: repo.ownerLogin,
                    repoName: repo.name,
                    release: release
                ) { updated in
                    releaseEdited(updated)
                }
                .environmentObject(app)
            }
    }

    private func detailBranchSheets<Base: View>(_ base: Base) -> some View {
        base
            .sheet(isPresented: $showNewBranch) {
                NewBranchSheet(
                    owner: repo.ownerLogin,
                    repoName: repo.name,
                    defaultBranch: repo.defaultBranch
                ) { name in
                    branchCreated(name)
                }
                .environmentObject(app)
            }
            .sheet(item: $branchToRename) { branch in
                RenameBranchSheet(
                    owner: repo.ownerLogin,
                    repoName: repo.name,
                    branch: branch
                ) { newName in
                    branchRenamed(newName)
                }
                .environmentObject(app)
            }
    }

    private func detailSheets<Base: View>(_ base: Base) -> some View {
        base
            .sheet(item: $safariItem) { item in
                SafariView(url: item.url)
                    .ignoresSafeArea()
            }
            .sheet(item: $exportItem) { item in
                DocumentExporter(urls: item.urls) {
                    exportItem = nil
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showDeleteSheet) {
                DeleteRepoSheet(repo: repo) {
                    guard let client = app.client else {
                        return GitHubError.noToken.errorDescription
                    }
                    do {
                        try await client.deleteRepository(owner: repo.ownerLogin, repo: repo.name)
                        return nil
                    } catch {
                        return error.localizedDescription
                    }
                } onDeleted: {
                    showDeleteSheet = false
                    app.remove(repo: repo)
                    app.showNotice("Deleted repository \(repo.name).")
                    dismiss()
                }
            }
            .sheet(item: $pendingWorkflow) { workflow in
                RunWorkflowSheet(
                    owner: repo.ownerLogin,
                    repoName: repo.name,
                    defaultBranch: repo.defaultBranch,
                    workflow: workflow
                ) { startedWorkflow, branch in
                    workflowStarted(startedWorkflow, branch: branch)
                }
                .environmentObject(app)
            }
            .alert("Could not finish", isPresented: alertPresented) {
                Button("OK", role: .cancel) { actionError = nil }
            } message: {
                Text(actionError ?? "")
            }
    }

    // MARK: - Cards

    private var headerCard: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(repo.fullName)
                        .font(.headline)
                        .lineLimit(2)
                    if let description = repo.description, !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    Pill(text: repo.isPrivate ? "Private" : "Public", color: repo.isPrivate ? AppTheme.orange : AppTheme.teal)
                    if repo.isArchived {
                        Pill(text: "Archived", color: AppTheme.plum)
                    }
                }
            }

            if !topics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(topics, id: \.self) { topic in
                            Text("#\(topic)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.accent.opacity(0.16), in: Capsule())
                                .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.35), lineWidth: 1))
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if hasStats {
                HStack(spacing: 14) {
                    if let stars = repo.stargazersCount {
                        Label("\(stars) \(stars == 1 ? "star" : "stars")", systemImage: "star")
                    }
                    if let forks = repo.forksCount {
                        Label("\(forks) \(forks == 1 ? "fork" : "forks")", systemImage: "arrow.triangle.branch")
                    }
                    if let issues = repo.openIssuesCount {
                        Label("\(issues) open \(issues == 1 ? "issue" : "issues")", systemImage: "exclamationmark.circle")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(repo.defaultBranch, systemImage: "arrow.triangle.branch")
                    if let updated = repo.pushedAt ?? repo.updatedAt {
                        Label(Format.date(updated), systemImage: "clock")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                starButton
            }

            HStack(spacing: 16) {
                if let url = URL(string: repo.htmlURL) {
                    Link(destination: url) {
                        Label("Open on GitHub", systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.medium))
                    }
                }
                Button {
                    copyLink(repo.htmlURL, note: "Repository link copied.")
                } label: {
                    Label("Copy Link", systemImage: "link")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)
            }
        }
    }

    private var hasStats: Bool {
        repo.stargazersCount != nil || repo.forksCount != nil || repo.openIssuesCount != nil
    }

    private var downloadZipCard: some View {
        Card {
            Button {
                Task { await downloadZip() }
            } label: {
                HStack(spacing: 12) {
                    if isDownloadingZip {
                        ProgressView()
                            .tint(AppTheme.teal)
                            .frame(width: 34, height: 34)
                            .background(AppTheme.teal.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(AppTheme.teal.opacity(0.45), lineWidth: 1)
                            )
                    } else {
                        Image(systemName: "archivebox")
                            .font(.title3)
                            .foregroundStyle(AppTheme.teal)
                            .frame(width: 34, height: 34)
                            .background(AppTheme.teal.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(AppTheme.teal.opacity(0.45), lineWidth: 1)
                            )
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isDownloadingZip ? "Downloading ZIP…" : "Download ZIP")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Save the \(repo.defaultBranch) branch archive to the Files app.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.down.to.line")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .disabled(isDownloadingZip)
            .accessibilityLabel("Download repository ZIP archive")
        }
    }

    private var filesCard: some View {
        NavigationLink {
            RepoFilesView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "folder")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Files")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Browse folders and files on the default branch.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var readmeCard: some View {
        NavigationLink {
            ReadmeView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "book")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("README")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Read this repository's README in the app.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var commitsCard: some View {
        NavigationLink {
            CommitsView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title3)
                        .foregroundStyle(AppTheme.jade)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.jade.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.jade.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Commits")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Browse this repository's commit history.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var issuesCard: some View {
        NavigationLink {
            IssuesView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.title3)
                        .foregroundStyle(AppTheme.rose)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.rose.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.rose.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Issues")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Browse and create issues for this repository.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var labelsCard: some View {
        NavigationLink {
            RepoLabelsView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "tag")
                        .font(.title3)
                        .foregroundStyle(AppTheme.rose)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.rose.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.rose.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Labels")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Manage labels for this repository.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var contributorsCard: some View {
        NavigationLink {
            ContributorsView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "person.3")
                        .font(.title3)
                        .foregroundStyle(AppTheme.teal)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.teal.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.teal.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Contributors")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("View people who contributed to this repository.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var activityCard: some View {
        NavigationLink {
            RepoActivityView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.title3)
                        .foregroundStyle(AppTheme.orange)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.orange.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.orange.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Activity")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("View recent activity in this repository.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var pullRequestsCard: some View {
        NavigationLink {
            PullRequestsView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.title3)
                        .foregroundStyle(AppTheme.plum)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.plum.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.plum.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pull requests")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Browse open and closed pull requests.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var variablesCard: some View {
        NavigationLink {
            ActionsVariablesView(repo: repo)
                .environmentObject(app)
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.title3)
                        .foregroundStyle(AppTheme.gold)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.gold.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.gold.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Variables")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Manage Actions variables for this repository.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var starButton: some View {
        Button {
            Task { await toggleStar() }
        } label: {
            HStack(spacing: 6) {
                if starBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(isStarred ? AppTheme.gold : AppTheme.accent)
                } else {
                    Image(systemName: isStarred ? "star.fill" : "star")
                }
                Text(isStarred ? "Starred" : "Star")
            }
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(isStarred ? AppTheme.gold : AppTheme.accent)
        .disabled(starBusy)
        .accessibilityLabel(isStarred ? "Unstar this repository" : "Star this repository")
    }

    private var visibilityCard: some View {
        Card {
            Toggle(isOn: visibilityBinding) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Private repository")
                        .font(.subheadline.weight(.semibold))
                    Text(repo.isPrivate ? "Only you and invited collaborators can see it." : "Anyone on the internet can see it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(visibilityBusy)

            if visibilityBusy {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Updating visibility…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: repo.isPrivate ? "exclamationmark.triangle.fill" : "eye.fill")
                        .foregroundStyle(repo.isPrivate ? AppTheme.warning : AppTheme.accentSecondary)
                        .font(.caption)
                    Text(repo.isPrivate
                         ? "Making this repository public shows all its files, releases, and commit history to everyone."
                         : "This repository is public. Everyone can see all its files, releases, and commit history.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var archiveCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(repo.isArchived ? "Archived repository" : "Archive repository", systemImage: "archivebox")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(repo.isArchived ? AppTheme.warning : AppTheme.text)
                Text(repo.isArchived
                     ? "This repository is archived and read-only. Unarchive it to push code and open issues or pull requests again."
                     : "Archiving makes this repository read-only. Files, releases, and history stay visible, but pushes, issues, and pull requests are frozen until you unarchive it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    pendingArchive = !repo.isArchived
                } label: {
                    if archiveBusy {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(repo.isArchived ? "Unarchiving…" : "Archiving…")
                        }
                    } else {
                        Label(
                            repo.isArchived ? "Unarchive this repository…" : "Archive this repository…",
                            systemImage: repo.isArchived ? "arrow.uturn.backward" : "archivebox"
                        )
                    }
                }
                .buttonStyle(.bordered)
                .tint(AppTheme.accent)
                .disabled(archiveBusy)
            }
        }
    }

    private var dangerZoneCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label("Delete repository", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.danger)
                Text("Deleting \(repo.name) removes the repository and all its releases, files, and history. This cannot be undone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(role: .destructive) {
                    showDeleteSheet = true
                } label: {
                    Label("Delete this repository…", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .tint(AppTheme.danger)
            }
        }
    }

    // MARK: - Releases

    @ViewBuilder
    private var releasesSection: some View {
        newReleaseCard
        if isLoadingReleases && releases.isEmpty {
            loadingCard("Loading releases…")
        } else if let error = releasesError, releases.isEmpty {
            errorCard(error) {
                Task { await loadReleases() }
            }
        } else if releases.isEmpty {
            Card {
                ContentUnavailableView(
                    "No releases yet",
                    systemImage: "shippingbox",
                    description: Text("When a build workflow publishes a release, its files show here. Pull down to refresh.")
                )
            }
        } else {
            if let error = releasesError {
                ErrorBanner(message: error)
            }
            releaseSearchCard
            if filteredReleases.isEmpty {
                Card {
                    ContentUnavailableView {
                        Label("No matching releases or files", systemImage: "magnifyingglass")
                    } description: {
                        Text("No loaded release or file matches “\(trimmedReleaseQuery)”. Clear the search or load more releases.")
                    } actions: {
                        Button("Clear search") {
                            releaseQuery = ""
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ForEach(filteredReleases) { release in
                    ReleaseCard(
                        release: release,
                        busyAssetID: busyReleaseAssetID,
                        isDeleting: deletingReleaseID == release.id,
                        onOpen: { asset in openInSafari(asset.browserDownloadURL) },
                        onSave: { asset in saveReleaseAsset(asset) },
                        onCopy: { asset in copyLink(asset.browserDownloadURL, note: "Download link copied.") },
                        onEdit: { editingRelease = release },
                        onDelete: { pendingReleaseDelete = release }
                    )
                }
            }
            if releasesNextPage != nil {
                loadMoreCard(
                    title: "Load more releases",
                    loadingTitle: "Loading more releases…",
                    isLoading: isLoadingMoreReleases
                ) {
                    Task { await loadReleases(reset: false) }
                }
            }
        }
    }

    private var newReleaseCard: some View {
        Card {
            Button {
                showNewRelease = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("New release")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Publish a tag, title, and release notes.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New release")
        }
    }

    private var releaseSearchCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(AppTheme.textSecondary)
                    TextField("Search releases and files", text: $releaseQuery)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(AppTheme.text)
                    if !releaseQuery.isEmpty {
                        Button {
                            releaseQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear release search")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.cardBottom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
                if !trimmedReleaseQuery.isEmpty {
                    HStack(spacing: 8) {
                        Text(releaseMatchSummary)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer(minLength: 8)
                        Button("Clear") {
                            releaseQuery = ""
                        }
                        .font(.caption.weight(.semibold))
                        .tint(AppTheme.accent)
                    }
                }
            }
        }
    }

    private var trimmedReleaseQuery: String {
        releaseQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Filters the loaded releases by release label, tag, or asset name. A release whose label or tag
    /// matches keeps all its files; a release found only by file shows just the matching files.
    private var filteredReleases: [Release] {
        let query = trimmedReleaseQuery
        guard !query.isEmpty else { return releases }
        return releases.compactMap { release in
            let labelMatches = release.shortLabel.localizedCaseInsensitiveContains(query)
                || release.tagName.localizedCaseInsensitiveContains(query)
            if labelMatches { return release }
            let matchingAssets = release.assets.filter { $0.name.localizedCaseInsensitiveContains(query) }
            guard !matchingAssets.isEmpty else { return nil }
            return release.showingOnlyAssets(matchingAssets)
        }
    }

    private var releaseMatchSummary: String {
        let releaseCount = filteredReleases.count
        let assetCount = filteredReleases.reduce(0) { $0 + $1.assets.count }
        let releasePart = "\(releaseCount) \(releaseCount == 1 ? "release" : "releases")"
        let assetPart = "\(assetCount) \(assetCount == 1 ? "file" : "files")"
        return "Matches: \(releasePart), \(assetPart)"
    }

    // MARK: - Workflows and workflow runs

    @ViewBuilder
    private var actionsSection: some View {
        workflowsSection
        runsSection
    }

    @ViewBuilder
    private var workflowsSection: some View {
        if isLoadingWorkflows && workflows.isEmpty {
            loadingCard("Loading workflows…")
        } else if let error = workflowsError, workflows.isEmpty {
            errorCard(error) {
                Task { await loadWorkflows() }
            }
        } else if workflows.isEmpty {
            Card {
                ContentUnavailableView(
                    "No workflows",
                    systemImage: "gearshape.2",
                    description: Text("Add a workflow file in .github/workflows on GitHub, then refresh. Workflows with a workflow_dispatch trigger can be started here.")
                )
            }
        } else {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Label("Workflows", systemImage: "play.circle")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        if isLoadingWorkflows {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(AppTheme.accent)
                        }
                    }
                    if let error = workflowsError {
                        ErrorBanner(message: error)
                    }
                    VStack(spacing: 0) {
                        ForEach(workflows) { workflow in
                            WorkflowDefinitionRow(
                                workflow: workflow,
                                isBusy: togglingWorkflowID == workflow.id,
                                onRun: { pendingWorkflow = workflow },
                                onToggleEnabled: {
                                    pendingWorkflowToggle = PendingWorkflowToggle(
                                        workflow: workflow,
                                        enable: !workflow.isActive
                                    )
                                }
                            )
                            if workflow.id != workflows.last?.id {
                                Divider().opacity(0.6)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var runsSection: some View {
        if isLoadingRuns && runs.isEmpty {
            loadingCard("Loading workflow runs…")
        } else if let error = runsError, runs.isEmpty {
            errorCard(error) {
                Task { await loadRuns(reset: true) }
            }
        } else if runs.isEmpty {
            Card {
                ContentUnavailableView(
                    "No workflow runs yet",
                    systemImage: "hammer",
                    description: Text("Push code or start a workflow on GitHub, then pull down to refresh.")
                )
            }
        } else {
            if let error = runsError {
                ErrorBanner(message: error)
            }
            Picker("Show runs", selection: $runFilter) {
                ForEach(RunFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if !deletableRuns.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Clean up failed and cancelled runs", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))
                        Text("Only failed and cancelled runs can be deleted. Running, queued, and successful runs stay. This button includes the runs loaded so far; load more to include older ones.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let bulkDeleteProgress {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(bulkDeleteProgress)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button(role: .destructive) {
                            pendingRunDelete = .all(deletableRuns)
                        } label: {
                            Label(
                                "Delete \(deletableRuns.count) failed/cancelled \(deletableRuns.count == 1 ? "run" : "runs")…",
                                systemImage: "trash"
                            )
                        }
                        .buttonStyle(.bordered)
                        .tint(AppTheme.danger)
                        .disabled(isBulkDeleting || deletingRunID != nil)
                    }
                }
            }
            if filteredRuns.isEmpty {
                Card {
                    ContentUnavailableView(
                        runFilter == .running ? "No running runs" : "No failed runs",
                        systemImage: runFilter == .running ? "arrow.triangle.2.circlepath" : "checkmark.circle",
                        description: Text("Choose All to see every run in this repository.")
                    )
                }
            } else {
                ForEach(filteredRuns) { run in
                    let cancelAction: (() -> Void)? = run.canCancel ? { pendingRunCancel = run } : nil
                    let rerunAction: (() -> Void)? = run.isFailed ? { pendingRunRerun = run } : nil
                    let deleteAction: (() -> Void)? = run.canDelete ? { pendingRunDelete = .single(run) } : nil
                    RunCard(
                        owner: repo.ownerLogin,
                        repoName: repo.name,
                        run: run,
                        isDeleting: deletingRunID == run.id || (isBulkDeleting && run.canDelete),
                        isCanceling: cancelingRunID == run.id,
                        isRerunning: rerunningRunID == run.id,
                        onCancel: cancelAction,
                        onRerun: rerunAction,
                        onDelete: deleteAction
                    )
                }
            }
            if runsNextPage != nil {
                loadMoreCard(
                    title: "Load more runs",
                    loadingTitle: "Loading more runs…",
                    isLoading: isLoadingMoreRuns
                ) {
                    Task { await loadRuns(reset: false) }
                }
            }
        }
    }

    private var filteredRuns: [WorkflowRun] {
        switch runFilter {
        case .all: return runs
        case .failed: return runs.filter { $0.isFailed }
        case .running: return runs.filter { $0.isRunning }
        }
    }

    private func loadMoreCard(
        title: String,
        loadingTitle: String,
        isLoading: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Card {
            Button(action: action) {
                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .tint(AppTheme.accent)
                    }
                    Text(isLoading ? loadingTitle : title)
                        .font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isLoading)
        }
    }

    // MARK: - Branches

    @ViewBuilder
    private var branchesSection: some View {
        newBranchCard
        if isLoadingBranches && branches.isEmpty {
            loadingCard("Loading branches…")
        } else if let error = branchesError, branches.isEmpty {
            errorCard(error) {
                Task { await loadBranches(reset: true) }
            }
        } else if branches.isEmpty {
            Card {
                ContentUnavailableView(
                    "No branches yet",
                    systemImage: "arrow.triangle.branch",
                    description: Text("GitHub did not return branches for this repository. It may be empty. Pull down to refresh.")
                )
            }
        } else {
            if let error = branchesError {
                ErrorBanner(message: error)
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Label("Branches", systemImage: "arrow.triangle.branch")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        if isLoadingBranches {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(AppTheme.accent)
                        }
                        Pill(text: "\(branches.count) loaded", color: AppTheme.accent)
                    }
                    Button {
                        copyLink(cloneURLString, note: "Clone URL copied.")
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "link")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Copy HTTPS clone URL")
                                    .font(.subheadline.weight(.semibold))
                                Text(cloneURLString)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(AppTheme.accent)
                    Divider()
                    VStack(spacing: 0) {
                        ForEach(branches) { branch in
                            let isDefault = branch.name == repo.defaultBranch
                            BranchRow(
                                branch: branch,
                                isDefault: isDefault,
                                isDeleting: deletingBranchName == branch.name,
                                onCopy: { copyLink(branch.name, note: "Branch name copied.") },
                                onRename: isDefault ? nil : { branchToRename = branch },
                                onDelete: isDefault ? nil : { pendingBranchDelete = branch }
                            )
                            if branch.name != branches.last?.name {
                                Divider().opacity(0.6)
                            }
                        }
                    }
                }
            }
            if branchesNextPage != nil {
                loadMoreCard(
                    title: "Load more branches",
                    loadingTitle: "Loading more branches…",
                    isLoading: isLoadingMoreBranches
                ) {
                    Task { await loadBranches(reset: false) }
                }
            }
        }
    }

    private var newBranchCard: some View {
        Card {
            Button {
                showNewBranch = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("New branch")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                        Text("Create a branch from another branch.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New branch")
        }
    }

    private var cloneURLString: String {
        "https://github.com/\(repo.ownerLogin)/\(repo.name).git"
    }

    private var deletableRuns: [WorkflowRun] {
        runs.filter { $0.canDelete }
    }

    private func loadingCard(_ text: String) -> some View {
        Card {
            HStack(spacing: 10) {
                ProgressView()
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func errorCard(_ message: String, retry: @escaping () -> Void) -> some View {
        Card {
            ErrorBanner(message: message)
            Button("Try again", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - Confirm dialog

    private var confirmPresented: Binding<Bool> {
        Binding(
            get: { pendingPrivate != nil },
            set: { if !$0 { pendingPrivate = nil } }
        )
    }

    private var archiveConfirmPresented: Binding<Bool> {
        Binding(
            get: { pendingArchive != nil },
            set: { if !$0 { pendingArchive = nil } }
        )
    }

    private var releaseDeletePresented: Binding<Bool> {
        Binding(
            get: { pendingReleaseDelete != nil },
            set: { if !$0 { pendingReleaseDelete = nil } }
        )
    }

    private var archiveConfirmTitle: String {
        pendingArchive == true ? "Archive this repository?" : "Unarchive this repository?"
    }

    private var archiveConfirmButtonTitle: String {
        pendingArchive == true ? "Archive" : "Unarchive"
    }

    private var archiveConfirmMessage: String {
        if pendingArchive == true {
            return "Archiving \(repo.fullName) makes it read-only. Files and releases stay visible, but pushes, issues, and pull requests are frozen until you unarchive it."
        }
        return "Unarchiving \(repo.fullName) makes it writable again so you can push code and open issues and pull requests."
    }

    private var alertPresented: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )
    }

    private var runDeletePresented: Binding<Bool> {
        Binding(
            get: { pendingRunDelete != nil },
            set: { if !$0 { pendingRunDelete = nil } }
        )
    }

    private var runCancelPresented: Binding<Bool> {
        Binding(
            get: { pendingRunCancel != nil },
            set: { if !$0 { pendingRunCancel = nil } }
        )
    }

    private var runRerunPresented: Binding<Bool> {
        Binding(
            get: { pendingRunRerun != nil },
            set: { if !$0 { pendingRunRerun = nil } }
        )
    }

    private var branchDeletePresented: Binding<Bool> {
        Binding(
            get: { pendingBranchDelete != nil },
            set: { if !$0 { pendingBranchDelete = nil } }
        )
    }

    private var workflowTogglePresented: Binding<Bool> {
        Binding(
            get: { pendingWorkflowToggle != nil },
            set: { if !$0 { pendingWorkflowToggle = nil } }
        )
    }

    private var workflowToggleTitle: String {
        guard let pendingWorkflowToggle else { return "Change this workflow?" }
        return pendingWorkflowToggle.enable ? "Enable this workflow?" : "Disable this workflow?"
    }

    private func workflowToggleMessage(for request: PendingWorkflowToggle) -> String {
        if request.enable {
            return "This turns \(request.workflow.name) back on so it can run on GitHub and be started from RepoBox."
        }
        return "This disables \(request.workflow.name) on GitHub. It will not run on pushes or schedules, and Run workflow is turned off until you enable it again."
    }

    private var runDeleteTitle: String {
        if case .some(.all(let targets)) = pendingRunDelete {
            return targets.count == 1 ? "Delete this failed or cancelled run?" : "Delete \(targets.count) failed and cancelled runs?"
        }
        return "Delete this run?"
    }

    private func runDeleteMessage(for target: PendingRunDelete) -> String {
        switch target {
        case .single(let run):
            let name = "\(run.name ?? "Workflow") #\(run.runNumber)"
            return "This deletes the \(run.statusText.lowercased()) run \(name) from \(repo.name), with its logs and artifacts. This cannot be undone."
        case .all(let targets):
            return "This deletes \(targets.count) failed or cancelled \(targets.count == 1 ? "run" : "runs") from \(repo.name), with their logs and artifacts. Running, queued, and successful runs are not touched. This cannot be undone."
        }
    }

    private var confirmTitle: String {
        pendingPrivate == true ? "Make this repository private?" : "Make this repository public?"
    }

    private var confirmButtonTitle: String {
        pendingPrivate == true ? "Make Private" : "Make Public"
    }

    private var confirmMessage: String {
        if pendingPrivate == true {
            return "Only you and people you invite will be able to see \(repo.fullName) and its history."
        }
        return "Everyone will be able to see all files, releases, and commit history in \(repo.fullName)."
    }

    private var visibilityBinding: Binding<Bool> {
        Binding(
            get: { repo.isPrivate },
            set: { newValue in
                guard newValue != repo.isPrivate else { return }
                pendingPrivate = newValue
            }
        )
    }

    // MARK: - Actions

    /// Loads the repository's topics for the header and the edit sheet.
    @MainActor
    private func loadTopics() async {
        guard let client = app.client else { return }
        do {
            topics = try await client.topics(owner: repo.ownerLogin, repo: repo.name).map { $0.lowercased() }
            hasLoadedTopics = true
        } catch is CancellationError {
        } catch {
            // Topics are optional in the header; the edit sheet loads them again if needed.
        }
    }

    @MainActor
    private func repositoryDetailsSaved(_ updated: Repo, topics updatedTopics: [String]) {
        repo = updated
        topics = updatedTopics
        hasLoadedTopics = true
        app.upsert(repo: updated)
        Haptics.success()
        showToast("Repository details updated.")
    }

    @MainActor
    private func releaseCreated() {
        showToast("Release created.")
        Task {
            await loadReleases(reset: true)
        }
    }

    @MainActor
    private func releaseEdited(_ updated: Release) {
        if let index = releases.firstIndex(where: { $0.id == updated.id }) {
            releases[index] = updated
        }
        Haptics.success()
        showToast("Updated release \(updated.shortLabel).")
    }

    @MainActor
    private func downloadZip() async {
        guard !isDownloadingZip else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        isDownloadingZip = true
        defer { isDownloadingZip = false }
        do {
            let fileURL = try await client.downloadRepositoryZip(
                owner: repo.ownerLogin,
                repo: repo.name,
                defaultBranch: repo.defaultBranch
            )
            exportItem = ExportItem(urls: [fileURL])
        } catch is CancellationError {
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    /// Reads whether the active token's user has starred this repository so the button starts right.
    @MainActor
    private func loadStarState() async {
        guard !hasCheckedStar, let client = app.client else { return }
        hasCheckedStar = true
        do {
            isStarred = try await client.isStarred(owner: repo.ownerLogin, repo: repo.name)
        } catch is CancellationError {
        } catch {
            // Keep the default state; the star button shows any real error when tapped.
        }
    }

    @MainActor
    private func toggleStar() async {
        guard !starBusy else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        let target = !isStarred
        starBusy = true
        defer { starBusy = false }
        do {
            try await client.setStarred(owner: repo.ownerLogin, repo: repo.name, starred: target)
            isStarred = target
            let current = repo.stargazersCount ?? 0
            let updatedCount = max(0, current + (target ? 1 : -1))
            repo = repo.withStargazersCount(updatedCount)
            app.upsert(repo: repo)
            Haptics.success()
            showToast(target ? "Starred \(repo.name)." : "Removed star from \(repo.name).")
        } catch is CancellationError {
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func applyArchive(isArchived: Bool) async {
        guard !archiveBusy else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        archiveBusy = true
        defer { archiveBusy = false }
        do {
            let updated = try await client.setArchived(
                owner: repo.ownerLogin,
                repo: repo.name,
                isArchived: isArchived
            )
            repo = updated.withArchived(isArchived)
            app.upsert(repo: repo)
            Haptics.success()
            showToast(isArchived ? "Repository archived." : "Repository unarchived.")
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func applyVisibility(isPrivate: Bool) async {
        guard let client = app.client else {
            visibilityError = GitHubError.noToken.errorDescription
            return
        }
        visibilityBusy = true
        visibilityError = nil
        app.beginRepoUpdate(repo.id)
        defer {
            visibilityBusy = false
            app.endRepoUpdate(repo.id)
        }
        do {
            let requested = isPrivate
            let updated = try await client.setPrivate(owner: repo.ownerLogin, repo: repo.name, isPrivate: requested)
            repo = updated
            app.upsert(repo: updated)
            showToast(requested ? "Repository is now private." : "Repository is now public.")
            Haptics.success()
            if tab == .releases {
                await loadReleases(reset: true)
            } else {
                await loadRuns(reset: true)
            }
        } catch {
            visibilityError = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    private func deleteRelease(_ release: Release) async {
        guard deletingReleaseID == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        deletingReleaseID = release.id
        defer { deletingReleaseID = nil }
        do {
            try await client.deleteRelease(
                owner: repo.ownerLogin,
                repo: repo.name,
                releaseID: release.id
            )
            releases.removeAll { $0.id == release.id }
            Haptics.success()
            showToast("Deleted release \(release.shortLabel).")
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func loadReleases(reset: Bool = true) async {
        guard let client = app.client else {
            releasesError = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoadingReleases, !isLoadingMoreReleases else { return }
        if reset {
            isLoadingReleases = true
        } else {
            guard releasesNextPage != nil else { return }
            isLoadingMoreReleases = true
        }
        releasesError = nil
        defer {
            if reset {
                isLoadingReleases = false
            } else {
                isLoadingMoreReleases = false
            }
        }
        do {
            let requestedPage = reset ? 1 : (releasesNextPage ?? 1)
            let page = try await client.releases(owner: repo.ownerLogin, repo: repo.name, page: requestedPage)
            let fresh = page.items
                .filter { !$0.draft }
                .sorted { $0.displayDate > $1.displayDate }
            if reset {
                releases = fresh
            } else {
                let existing = Set(releases.map(\.id))
                releases.append(contentsOf: fresh.filter { !existing.contains($0.id) })
                releases.sort { $0.displayDate > $1.displayDate }
            }
            releasesNextPage = page.nextPage
            hasLoadedReleases = true
        } catch is CancellationError {
        } catch {
            releasesError = error.localizedDescription
        }
    }

    @MainActor
    private func loadRuns(reset: Bool = true) async {
        guard let client = app.client else {
            runsError = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoadingRuns, !isLoadingMoreRuns else { return }
        if reset {
            isLoadingRuns = true
        } else {
            guard runsNextPage != nil else { return }
            isLoadingMoreRuns = true
        }
        runsError = nil
        defer {
            if reset {
                isLoadingRuns = false
            } else {
                isLoadingMoreRuns = false
            }
        }
        do {
            let requestedPage = reset ? 1 : (runsNextPage ?? 1)
            let page = try await client.workflowRuns(owner: repo.ownerLogin, repo: repo.name, page: requestedPage)
            let fresh = page.items.sorted { $0.createdAt > $1.createdAt }
            if reset {
                runs = fresh
            } else {
                let existing = Set(runs.map(\.id))
                runs.append(contentsOf: fresh.filter { !existing.contains($0.id) })
                runs.sort { $0.createdAt > $1.createdAt }
            }
            runsNextPage = page.nextPage
            hasLoadedRuns = true
        } catch is CancellationError {
        } catch {
            runsError = error.localizedDescription
        }
    }

    @MainActor
    private func refreshCurrentTab() async {
        switch tab {
        case .releases:
            await loadReleases(reset: true)
        case .actions:
            await refreshActions()
        case .branches:
            await loadBranches(reset: true)
        }
    }

    private var isRefreshingCurrentTab: Bool {
        switch tab {
        case .releases:
            return isLoadingReleases
        case .actions:
            return isLoadingRuns || isLoadingWorkflows
        case .branches:
            return isLoadingBranches || isLoadingMoreBranches
        }
    }

    @MainActor
    private func loadBranches(reset: Bool = true) async {
        guard let client = app.client else {
            branchesError = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoadingBranches, !isLoadingMoreBranches else { return }
        if reset {
            isLoadingBranches = true
        } else {
            guard branchesNextPage != nil else { return }
            isLoadingMoreBranches = true
        }
        branchesError = nil
        defer {
            if reset {
                isLoadingBranches = false
            } else {
                isLoadingMoreBranches = false
            }
        }
        do {
            let requestedPage = reset ? 1 : (branchesNextPage ?? 1)
            let page = try await client.branchesPage(
                owner: repo.ownerLogin,
                repo: repo.name,
                page: requestedPage
            )
            if reset {
                branches = page.items
            } else {
                let existing = Set(branches.map(\.name))
                branches.append(contentsOf: page.items.filter { !existing.contains($0.name) })
            }
            branchesNextPage = page.nextPage
            hasLoadedBranches = true
        } catch is CancellationError {
        } catch {
            branchesError = error.localizedDescription
        }
    }

    @MainActor
    private func branchCreated(_ name: String) {
        showToast("Created branch \(name).")
        Task {
            await loadBranches(reset: true)
        }
    }

    @MainActor
    private func branchRenamed(_ name: String) {
        showToast("Renamed branch to \(name).")
        Task {
            await loadBranches(reset: true)
        }
    }

    @MainActor
    private func deleteBranch(_ branch: Branch) async {
        guard branch.name != repo.defaultBranch else { return }
        guard deletingBranchName == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        deletingBranchName = branch.name
        defer { deletingBranchName = nil }
        do {
            try await client.deleteBranch(
                owner: repo.ownerLogin,
                repo: repo.name,
                branch: branch.name
            )
            branches.removeAll { $0.name == branch.name }
            Haptics.success()
            showToast("Deleted branch \(branch.name).")
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func refreshActions() async {
        await loadRuns(reset: true)
        await loadWorkflows()
    }

    @MainActor
    private func loadWorkflows() async {
        guard let client = app.client else {
            workflowsError = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoadingWorkflows else { return }
        isLoadingWorkflows = true
        workflowsError = nil
        defer { isLoadingWorkflows = false }
        do {
            workflows = try await client.workflows(owner: repo.ownerLogin, repo: repo.name)
            hasLoadedWorkflows = true
        } catch is CancellationError {
        } catch {
            workflowsError = error.localizedDescription
        }
    }

    /// Shows the start toast and refreshes the runs list once GitHub has had a moment to create the run.
    @MainActor
    private func workflowStarted(_ workflow: WorkflowDefinition, branch: String) {
        showToast("Started \(workflow.name) on \(branch).")
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await loadRuns(reset: true)
        }
    }

    @MainActor
    private func setWorkflowEnabled(_ workflow: WorkflowDefinition, enabled: Bool) async {
        guard togglingWorkflowID == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        togglingWorkflowID = workflow.id
        defer { togglingWorkflowID = nil }
        do {
            try await client.setWorkflowEnabled(
                owner: repo.ownerLogin,
                repo: repo.name,
                workflowID: workflow.id,
                enabled: enabled
            )
            if let index = workflows.firstIndex(where: { $0.id == workflow.id }) {
                workflows[index] = workflows[index].withState(enabled ? "active" : "disabled_manually")
            }
            Haptics.success()
            showToast(enabled ? "Enabled \(workflow.name)." : "Disabled \(workflow.name).")
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func rerunFailedJobs(_ run: WorkflowRun) async {
        guard run.isFailed else { return }
        guard rerunningRunID == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        rerunningRunID = run.id
        defer { rerunningRunID = nil }
        do {
            try await client.rerunFailedJobs(owner: repo.ownerLogin, repo: repo.name, runID: run.id)
            if let index = runs.firstIndex(where: { $0.id == run.id }) {
                runs[index] = runs[index].with(status: "queued", conclusion: nil)
            }
            Haptics.success()
            showToast("Asked GitHub to rerun failed jobs for run #\(run.runNumber).")
            Task {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await loadRuns(reset: true)
            }
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func cancelRun(_ run: WorkflowRun) async {
        guard run.canCancel else { return }
        guard cancelingRunID == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        cancelingRunID = run.id
        app.beginRepoUpdate(repo.id)
        defer {
            cancelingRunID = nil
            app.endRepoUpdate(repo.id)
        }
        do {
            try await client.cancelWorkflowRun(owner: repo.ownerLogin, repo: repo.name, runID: run.id)
            if let index = runs.firstIndex(where: { $0.id == run.id }) {
                runs[index] = runs[index].with(status: "completed", conclusion: "cancelled")
            }
            Haptics.success()
            showToast("Cancel requested for run #\(run.runNumber).")
        } catch {
            actionError = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    private func deleteRun(_ run: WorkflowRun) async {
        guard run.canDelete else { return }
        guard deletingRunID == nil, !isBulkDeleting else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        deletingRunID = run.id
        app.beginRepoUpdate(repo.id)
        defer {
            deletingRunID = nil
            app.endRepoUpdate(repo.id)
        }
        do {
            try await client.deleteWorkflowRun(owner: repo.ownerLogin, repo: repo.name, runID: run.id)
            runs.removeAll { $0.id == run.id }
            Haptics.success()
            showToast("Deleted run #\(run.runNumber).")
        } catch {
            actionError = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    private func deleteFailedRuns(_ targets: [WorkflowRun]) async {
        let deletable = targets.filter { $0.canDelete }
        guard !deletable.isEmpty else { return }
        guard deletingRunID == nil, !isBulkDeleting else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        isBulkDeleting = true
        bulkDeleteProgress = "Deleting 1 of \(deletable.count)…"
        app.beginRepoUpdate(repo.id)
        defer {
            isBulkDeleting = false
            bulkDeleteProgress = nil
            app.endRepoUpdate(repo.id)
        }
        var deleted = 0
        var failures: [String] = []
        for run in deletable {
            bulkDeleteProgress = "Deleting \(deleted + failures.count + 1) of \(deletable.count)…"
            if Task.isCancelled { break }
            do {
                try await client.deleteWorkflowRun(owner: repo.ownerLogin, repo: repo.name, runID: run.id)
                runs.removeAll { $0.id == run.id }
                deleted += 1
            } catch is CancellationError {
                break
            } catch {
                failures.append("#\(run.runNumber): \(error.localizedDescription)")
            }
        }
        if failures.isEmpty {
            Haptics.success()
            showToast(deleted == 1 ? "Deleted 1 run." : "Deleted \(deleted) runs.")
        } else {
            Haptics.warning()
            let summary = "Deleted \(deleted) of \(deletable.count) runs. \(failures.count) could not be deleted."
            actionError = ([summary] + failures).joined(separator: "\n")
        }
    }

    @MainActor
    private func openInSafari(_ urlString: String) {
        guard let url = URL(string: urlString) else {
            actionError = "This file has no usable link."
            return
        }
        safariItem = SafariItem(url: url)
    }

    @MainActor
    private func copyLink(_ urlString: String, note: String) {
        UIPasteboard.general.string = urlString
        Haptics.tap()
        showToast(note)
    }

    @MainActor
    private func saveReleaseAsset(_ asset: ReleaseAsset) {
        guard busyReleaseAssetID == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        busyReleaseAssetID = asset.id
        Task {
            defer { busyReleaseAssetID = nil }
            do {
                let fileURL = try await client.downloadFile(
                    from: asset.url,
                    accept: "application/octet-stream",
                    filename: asset.name
                )
                exportItem = ExportItem(urls: [fileURL])
            } catch is CancellationError {
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

// MARK: - Delete confirmation sheet

struct DeleteRepoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let repo: Repo
    let delete: @MainActor () async -> String?
    let onDeleted: @MainActor () -> Void

    @State private var typedName = ""
    @State private var isDeleting = false
    @State private var errorMessage: String?

    private var canDelete: Bool {
        !isDeleting && typedName.trimmingCharacters(in: .whitespacesAndNewlines) == repo.name
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.danger)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("This cannot be undone.")
                                .font(.headline)
                            Text("Deleting \(repo.fullName) removes the repository, all its releases, all its files, and its full commit history. Everyone with access loses it, and GitHub cannot restore it. This cannot be undone.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .appRowBackground()

                Section("Confirm") {
                    Text("To enable the delete button, type the repository name: \(repo.name)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField(repo.name, text: $typedName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isDeleting)
                    Button(role: .destructive) {
                        Task { await performDelete() }
                    } label: {
                        HStack(spacing: 8) {
                            if isDeleting {
                                ProgressView()
                                Text("Deleting…")
                            } else {
                                Label("Delete repository permanently", systemImage: "trash")
                            }
                        }
                    }
                    .disabled(!canDelete)
                }
                .appRowBackground()

                if let errorMessage {
                    Section("GitHub error") {
                        ErrorBanner(message: errorMessage)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .appScreenBackground()
            .navigationTitle("Delete repository")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isDeleting)
                }
            }
            .interactiveDismissDisabled(isDeleting)
        }
    }

    @MainActor
    private func performDelete() async {
        guard canDelete else { return }
        isDeleting = true
        errorMessage = nil
        let error = await delete()
        isDeleting = false
        if let error {
            errorMessage = error
        } else {
            onDeleted()
        }
    }
}

// MARK: - Release card

struct ReleaseCard: View {
    let release: Release
    let busyAssetID: Int?
    let isDeleting: Bool
    let onOpen: (ReleaseAsset) -> Void
    let onSave: (ReleaseAsset) -> Void
    let onCopy: (ReleaseAsset) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(release.shortLabel)
                        .font(.headline)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(release.tagName)
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.accent.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                        .foregroundStyle(AppTheme.accent)
                }

                HStack(spacing: 10) {
                    Label(Format.date(release.displayDate), systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if release.prerelease {
                        Pill(text: "Pre-release", color: AppTheme.warning)
                    }
                }

                Divider()

                if release.assets.isEmpty {
                    Text("This release has no files attached.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(release.assets) { asset in
                        ReleaseAssetRow(
                            asset: asset,
                            isBusy: busyAssetID == asset.id,
                            onOpen: { onOpen(asset) },
                            onSave: { onSave(asset) },
                            onCopy: { onCopy(asset) }
                        )
                        if asset.id != release.assets.last?.id {
                            Divider().opacity(0.6)
                        }
                    }
                }

                Divider()
                HStack(spacing: 16) {
                    Button(action: onEdit) {
                        Label("Edit release", systemImage: "pencil")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accent)
                    .disabled(isDeleting)
                    Spacer(minLength: 8)
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        if isDeleting {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Deleting release…")
                            }
                        } else {
                            Label("Delete release…", systemImage: "trash")
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .disabled(isDeleting)
                }
            }
        }
    }
}

struct ReleaseAssetRow: View {
    let asset: ReleaseAsset
    let isBusy: Bool
    let onOpen: () -> Void
    let onSave: () -> Void
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "doc.zipper")
                    .font(.title3)
                    .foregroundStyle(AppTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(assetMetadata)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Button(action: onOpen) {
                    Label("Open", systemImage: "safari")
                }
                Button(action: onSave) {
                    if isBusy {
                        Label("Saving…", systemImage: "hourglass")
                    } else {
                        Label("Save", systemImage: "arrow.down.to.line")
                    }
                }
                .disabled(isBusy)
                Button(action: onCopy) {
                    Label("Copy Link", systemImage: "link")
                }
            }
            .font(.caption.weight(.medium))
            .buttonStyle(.bordered)
            .controlSize(.small)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    private var assetMetadata: String {
        var parts = [Format.bytes(asset.size), Format.date(asset.displayDate)]
        if let downloads = asset.downloadCount, downloads > 0 {
            parts.append("\(downloads) \(downloads == 1 ? "download" : "downloads")")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Workflow run card

struct RunCard: View {
    @EnvironmentObject private var app: AppState
    let owner: String
    let repoName: String
    let run: WorkflowRun
    let isDeleting: Bool
    let isCanceling: Bool
    let isRerunning: Bool
    let onCancel: (() -> Void)?
    let onRerun: (() -> Void)?
    let onDelete: (() -> Void)?

    @State private var expanded = false
    @State private var showJobs = false
    @State private var artifacts: [Artifact] = []
    @State private var didLoad = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var busyArtifactID: Int?
    @State private var copiedArtifactID: Int?
    @State private var isDownloadingLogs = false
    @State private var exportItem: ExportItem?
    @State private var actionError: String?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(run.name ?? "Workflow") #\(run.runNumber)")
                            .font(.headline)
                            .lineLimit(2)
                        if let title = run.displayTitle, !title.isEmpty {
                            Text(title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Pill(text: run.statusText, color: run.statusColor)
                }

                HStack(spacing: 10) {
                    if let branch = run.headBranch, !branch.isEmpty {
                        Label(branch, systemImage: "arrow.triangle.branch")
                    }
                    Label(Format.date(run.createdAt), systemImage: "clock")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let url = URL(string: run.htmlURL) {
                    Link(destination: url) {
                        Label("Open run on GitHub", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.medium))
                    }
                }

                Divider()

                Button {
                    showJobs = true
                } label: {
                    HStack {
                        Label("Show jobs and steps", systemImage: "list.bullet.rectangle")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)

                if run.isCompleted {
                    Divider()
                    Button {
                        toggleExpanded()
                    } label: {
                        HStack {
                            Label(expanded ? "Hide artifacts" : "Show artifacts", systemImage: "shippingbox")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accent)

                    if expanded {
                        artifactsContent
                    }

                    Divider()
                    Button {
                        saveLogs()
                    } label: {
                        if isDownloadingLogs {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Saving logs…")
                            }
                        } else {
                            Label("Save logs (ZIP)", systemImage: "doc.zipper")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.accent)
                    .disabled(isDownloadingLogs)
                } else {
                    Text("Artifacts appear here when this run finishes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let onCancel, run.canCancel {
                    Divider()
                    Button(role: .destructive) {
                        onCancel()
                    } label: {
                        if isCanceling {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Canceling run…")
                            }
                        } else {
                            Label("Cancel this run…", systemImage: "stop.circle")
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .disabled(isCanceling || isDeleting)
                }

                if let onRerun, run.isFailed {
                    Divider()
                    Button {
                        onRerun()
                    } label: {
                        if isRerunning {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Rerunning failed jobs…")
                            }
                        } else {
                            Label("Rerun failed jobs…", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .disabled(isRerunning || isDeleting || isCanceling)
                }

                if let onDelete, run.canDelete {
                    Divider()
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        if isDeleting {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Deleting run…")
                            }
                        } else {
                            Label("Delete this run…", systemImage: "trash")
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .disabled(isDeleting || isRerunning)
                }
            }
        }
        .sheet(item: $exportItem) { item in
            DocumentExporter(urls: item.urls) {
                exportItem = nil
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showJobs) {
            RunJobsView(owner: owner, repoName: repoName, run: run)
                .environmentObject(app)
        }
        .alert("Could not finish", isPresented: alertPresented) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private var alertPresented: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )
    }

    @ViewBuilder
    private var artifactsContent: some View {
        if isLoading && artifacts.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                Text("Loading artifacts…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else if let errorMessage, artifacts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadArtifacts(force: true) }
                }
                .font(.footnote)
                .tint(AppTheme.accent)
            }
        } else if artifacts.isEmpty {
            Text("This run has no artifacts.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            ForEach(artifacts) { artifact in
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artifact.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text("\(Format.bytes(artifact.sizeInBytes)) · \(Format.date(artifact.createdAt))\(artifact.expired ? " · Expired" : "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Button {
                            saveArtifact(artifact)
                        } label: {
                            if busyArtifactID == artifact.id {
                                Label("Saving…", systemImage: "hourglass")
                            } else {
                                Label("Save ZIP", systemImage: "arrow.down.to.line")
                            }
                        }
                        .disabled(busyArtifactID != nil || artifact.expired)

                        Button {
                            copyArtifactLink(artifact)
                        } label: {
                            if copiedArtifactID == artifact.id {
                                Label("Copied", systemImage: "checkmark")
                            } else {
                                Label("Copy Link", systemImage: "link")
                            }
                        }
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                if artifact.id != artifacts.last?.id {
                    Divider().opacity(0.6)
                }
            }
        }
    }

    @MainActor
    private func toggleExpanded() {
        expanded.toggle()
        if expanded && !didLoad {
            Task { await loadArtifacts(force: false) }
        }
    }

    @MainActor
    private func loadArtifacts(force: Bool) async {
        if isLoading { return }
        if didLoad && !force { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            artifacts = try await client.artifacts(owner: owner, repo: repoName, runID: run.id)
            didLoad = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func saveArtifact(_ artifact: Artifact) {
        guard busyArtifactID == nil else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        busyArtifactID = artifact.id
        let filename = artifact.name.lowercased().hasSuffix(".zip") ? artifact.name : artifact.name + ".zip"
        Task {
            defer { busyArtifactID = nil }
            do {
                let fileURL = try await client.downloadFile(
                    from: artifact.archiveDownloadURL,
                    accept: "application/vnd.github+json",
                    filename: filename
                )
                exportItem = ExportItem(urls: [fileURL])
            } catch is CancellationError {
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func saveLogs() {
        guard !isDownloadingLogs else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        isDownloadingLogs = true
        Task {
            defer { isDownloadingLogs = false }
            do {
                let fileURL = try await client.downloadRunLogs(
                    owner: owner,
                    repo: repoName,
                    runID: run.id,
                    runNumber: run.runNumber
                )
                exportItem = ExportItem(urls: [fileURL])
            } catch is CancellationError {
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func copyArtifactLink(_ artifact: Artifact) {
        UIPasteboard.general.string = artifact.archiveDownloadURL
        copiedArtifactID = artifact.id
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if copiedArtifactID == artifact.id {
                copiedArtifactID = nil
            }
        }
    }
}

// MARK: - Workflow run display helpers

extension WorkflowRun {
    /// True for completed runs that failed or timed out. Used by the Failed run filter.
    var isFailed: Bool {
        guard isCompleted else { return false }
        switch conclusion ?? "" {
        case "failure", "startup_failure", "timed_out": return true
        default: return false
        }
    }

    var isRunning: Bool { !isCompleted }

    var statusText: String {
        if status == "completed" {
            switch conclusion ?? "" {
            case "success": return "Success"
            case "failure", "startup_failure": return "Failed"
            case "cancelled": return "Cancelled"
            case "skipped": return "Skipped"
            case "timed_out": return "Timed out"
            case "action_required": return "Action needed"
            case "neutral": return "Neutral"
            default: return "Completed"
            }
        }
        switch status {
        case "in_progress": return "Running"
        case "queued": return "Queued"
        case "waiting", "pending", "requested": return "Waiting"
        default: return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var statusColor: Color {
        if status == "completed" {
            switch conclusion ?? "" {
            case "success": return AppTheme.success
            case "failure", "timed_out", "startup_failure": return AppTheme.danger
            case "cancelled": return AppTheme.pink
            case "skipped": return .secondary
            default: return AppTheme.accent
            }
        }
        if status == "in_progress" { return AppTheme.accent }
        return AppTheme.warning
    }
}

// MARK: - Workflow jobs and steps

enum WorkflowStatus {
    static func text(status: String, conclusion: String?) -> String {
        if status == "completed" {
            switch conclusion ?? "" {
            case "success": return "Success"
            case "failure", "startup_failure": return "Failed"
            case "cancelled": return "Cancelled"
            case "skipped": return "Skipped"
            case "timed_out": return "Timed out"
            case "action_required": return "Action needed"
            case "neutral": return "Neutral"
            default: return "Completed"
            }
        }
        switch status {
        case "in_progress": return "Running"
        case "queued": return "Queued"
        case "waiting", "pending", "requested": return "Waiting"
        default: return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func color(status: String, conclusion: String?) -> Color {
        if status == "completed" {
            switch conclusion ?? "" {
            case "success": return AppTheme.success
            case "failure", "timed_out", "startup_failure": return AppTheme.danger
            case "cancelled": return AppTheme.pink
            case "skipped", "neutral": return .secondary
            default: return AppTheme.accent
            }
        }
        if status == "in_progress" { return AppTheme.accent }
        return AppTheme.warning
    }

    static func icon(status: String, conclusion: String?) -> String {
        if status == "completed" {
            switch conclusion ?? "" {
            case "success": return "checkmark.circle.fill"
            case "failure", "timed_out", "startup_failure": return "xmark.circle.fill"
            case "cancelled", "skipped", "neutral": return "minus.circle.fill"
            default: return "checkmark.circle.fill"
            }
        }
        if status == "in_progress" { return "arrow.triangle.2.circlepath.circle.fill" }
        return "clock.fill"
    }

    /// Time the job or step took, using GitHub's start and end times.
    static func durationText(startedAt: Date?, completedAt: Date?, status: String) -> String? {
        if let startedAt, let completedAt {
            let seconds = max(0, Int(completedAt.timeIntervalSince(startedAt).rounded()))
            return Format.duration(seconds)
        }
        switch status {
        case "queued", "waiting", "pending", "requested": return "Waiting to start"
        default: return nil
        }
    }
}

extension WorkflowJob {
    var statusText: String { WorkflowStatus.text(status: status, conclusion: conclusion) }
    var statusColor: Color { WorkflowStatus.color(status: status, conclusion: conclusion) }
    var isRunning: Bool { status == "in_progress" }
    var durationText: String? {
        WorkflowStatus.durationText(startedAt: startedAt, completedAt: completedAt, status: status)
    }
}

extension WorkflowStep {
    var statusText: String { WorkflowStatus.text(status: status, conclusion: conclusion) }
    var statusColor: Color { WorkflowStatus.color(status: status, conclusion: conclusion) }
    var statusIcon: String { WorkflowStatus.icon(status: status, conclusion: conclusion) }
    var isRunning: Bool { status == "in_progress" }
    var durationText: String? {
        WorkflowStatus.durationText(startedAt: startedAt, completedAt: completedAt, status: status)
    }
}

/// Shows the jobs of one workflow run and every step in each job, with status and time.
struct RunJobsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let run: WorkflowRun

    @State private var jobs: [WorkflowJob] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    runSummary
                }
                .appRowBackground()

                if isLoading && jobs.isEmpty {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(AppTheme.accent)
                            Text("Loading jobs…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .appRowBackground()
                } else if let errorMessage, jobs.isEmpty {
                    Section {
                        ErrorBanner(message: errorMessage)
                            .listRowBackground(Color.clear)
                        Button("Try again") {
                            Task { await loadJobs() }
                        }
                    }
                } else if jobs.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "No jobs yet",
                            systemImage: "hammer",
                            description: Text("GitHub has not started a job for this run yet. Pull down to refresh.")
                        )
                    }
                    .listRowBackground(Color.clear)
                } else {
                    if let errorMessage {
                        Section {
                            ErrorBanner(message: errorMessage)
                                .listRowBackground(Color.clear)
                        }
                    }
                    ForEach(jobs) { job in
                        jobSection(job)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .listRowSeparatorTint(AppTheme.separator)
            .navigationTitle("Jobs and steps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadJobs() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                    .accessibilityLabel("Refresh jobs from GitHub")
                }
            }
            .refreshable {
                await loadJobs()
            }
            .task {
                if !hasLoaded {
                    await loadJobs()
                }
            }
        }
    }

    private var runSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text("\(run.name ?? "Workflow") #\(run.runNumber)")
                    .font(.headline)
                Spacer(minLength: 8)
                Pill(text: run.statusText, color: run.statusColor)
            }
            if let title = run.displayTitle, !title.isEmpty {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 10) {
                if let branch = run.headBranch, !branch.isEmpty {
                    Label(branch, systemImage: "arrow.triangle.branch")
                }
                Label(Format.date(run.createdAt), systemImage: "clock")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let url = URL(string: run.htmlURL) {
                Link(destination: url) {
                    Label("Open run on GitHub", systemImage: "arrow.up.right.square")
                        .font(.caption.weight(.medium))
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func jobSection(_ job: WorkflowJob) -> some View {
        let steps = job.stepList
        Section {
            if steps.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: WorkflowStatus.icon(status: job.status, conclusion: job.conclusion))
                        .foregroundStyle(job.statusColor)
                        .frame(width: 24)
                    Text(emptyStepsText(job))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            } else {
                ForEach(steps) { step in
                    WorkflowStepRow(step: step)
                }
            }
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(job.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(job.statusText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(job.statusColor)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    if job.isRunning {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Running now")
                        }
                    } else if let duration = job.durationText {
                        Label(duration, systemImage: "stopwatch")
                    }
                    if let started = job.startedAt {
                        Label("Started \(Format.date(started))", systemImage: "clock")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let url = URL(string: job.htmlURL) {
                    Link("Open job on GitHub", destination: url)
                        .font(.caption.weight(.medium))
                }
            }
        }
        .appRowBackground()
    }

    private func emptyStepsText(_ job: WorkflowJob) -> String {
        if job.status == "queued" || job.status == "waiting" || job.status == "pending" || job.status == "requested" {
            return "GitHub has not started this job yet. Steps show here when it starts. Pull down to refresh."
        }
        if job.isRunning {
            return "GitHub has not listed the steps yet. Pull down to refresh."
        }
        return "GitHub did not list steps for this job."
    }

    @MainActor
    private func loadJobs() async {
        guard !isLoading else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            jobs = try await client.workflowJobs(owner: owner, repo: repoName, runID: run.id)
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct WorkflowStepRow: View {
    let step: WorkflowStep

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: step.statusIcon)
                .font(.body)
                .foregroundStyle(step.statusColor)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.name)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if step.isRunning {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Running now")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if let duration = step.durationText {
                    Text(duration)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if step.status == "completed", let name = step.conclusion, name != "success" {
                    Text(step.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [step.name, step.statusText]
        if let duration = step.durationText {
            parts.append(duration)
        }
        return parts.joined(separator: ", ")
    }
}


// MARK: - Workflows

struct WorkflowDefinitionRow: View {
    let workflow: WorkflowDefinition
    let isBusy: Bool
    let onRun: () -> Void
    let onToggleEnabled: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(workflow.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(workflow.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Pill(text: stateText, color: workflow.isActive ? AppTheme.success : AppTheme.warning)
            }

            HStack(spacing: 10) {
                Button(action: onRun) {
                    Label("Run workflow", systemImage: "play.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(AppTheme.accent)
                .disabled(!workflow.isActive)

                Button(action: onToggleEnabled) {
                    if isBusy {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(workflow.isActive ? AppTheme.warning : AppTheme.success)
                            Text(workflow.isActive ? "Disabling…" : "Enabling…")
                        }
                    } else {
                        Label(
                            workflow.isActive ? "Disable" : "Enable",
                            systemImage: workflow.isActive ? "pause.circle" : "play.circle"
                        )
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(workflow.isActive ? AppTheme.warning : AppTheme.success)
                .disabled(isBusy)
            }

            if let url = URL(string: workflow.htmlURL) {
                Link(destination: url) {
                    Label("Open workflow file on GitHub", systemImage: "arrow.up.right.square")
                        .font(.caption.weight(.medium))
                }
            }

            if !workflow.isActive {
                Text(stateNote)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
    }

    private var stateText: String {
        switch workflow.state {
        case "active": return "Active"
        case "disabled_manually", "disabled_inactivity": return "Disabled"
        default: return workflow.state.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private var stateNote: String {
        switch workflow.state {
        case "disabled_manually":
            return "This workflow is disabled on GitHub. Enable it to start it from RepoBox."
        case "disabled_inactivity":
            return "GitHub disabled this workflow for inactivity. Enable it to start it from RepoBox."
        default:
            return "This workflow is not active on GitHub, so it cannot be started here."
        }
    }
}

/// Lets the user choose a branch, confirm, and start one workflow with workflow_dispatch.
struct RunWorkflowSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let defaultBranch: String
    let workflow: WorkflowDefinition
    let onStarted: @MainActor (WorkflowDefinition, String) -> Void

    @State private var branches: [String] = []
    @State private var isLoadingBranches = false
    @State private var branchesError: String?
    @State private var selectedBranch: String
    @State private var isStarting = false
    @State private var errorMessage: String?
    @State private var showConfirm = false
    @State private var didLoadBranches = false

    init(
        owner: String,
        repoName: String,
        defaultBranch: String,
        workflow: WorkflowDefinition,
        onStarted: @escaping @MainActor (WorkflowDefinition, String) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.defaultBranch = defaultBranch
        self.workflow = workflow
        self.onStarted = onStarted
        _selectedBranch = State(initialValue: defaultBranch)
    }

    private var branchOptions: [String] {
        var options = [defaultBranch]
        for name in branches where !options.contains(name) {
            options.append(name)
        }
        return options
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Workflow") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(workflow.name)
                            .font(.headline)
                        Spacer(minLength: 8)
                        Pill(
                            text: workflow.isActive ? "Active" : "Disabled",
                            color: workflow.isActive ? AppTheme.success : AppTheme.warning
                        )
                    }
                    Text(workflow.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if !workflow.isActive {
                        Text("This workflow is disabled on GitHub. Enable it there before starting it from RepoBox.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .appRowBackground()

                Section {
                    if isLoadingBranches && branches.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading branches…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Picker("Branch", selection: $selectedBranch) {
                            ForEach(branchOptions, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    if let branchesError {
                        ErrorBanner(message: branchesError)
                            .listRowBackground(Color.clear)
                        Button("Try loading branches again") {
                            Task { await loadBranches() }
                        }
                    }
                } header: {
                    Text("Branch")
                } footer: {
                    Text("The workflow starts on this branch with the workflow_dispatch event.")
                }
                .appRowBackground()

                Section {
                    Button {
                        showConfirm = true
                    } label: {
                        HStack(spacing: 8) {
                            if isStarting {
                                ProgressView()
                                Text("Starting…")
                            } else {
                                Label("Start workflow", systemImage: "play.fill")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isStarting || selectedBranch.isEmpty || !workflow.isActive)
                } footer: {
                    Text("RepoBox asks you to confirm before it starts the workflow.")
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
            .navigationTitle("Run workflow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isStarting)
                }
            }
            .interactiveDismissDisabled(isStarting)
            .task {
                if !didLoadBranches {
                    didLoadBranches = true
                    await loadBranches()
                }
            }
            .confirmationDialog(
                "Start this workflow?",
                isPresented: $showConfirm,
                titleVisibility: .visible
            ) {
                Button("Start \(workflow.name)") {
                    Task { await start() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This starts \(workflow.name) on \(selectedBranch) in \(owner)/\(repoName).")
            }
        }
    }

    @MainActor
    private func loadBranches() async {
        guard !isLoadingBranches else { return }
        guard let client = app.client else {
            branchesError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingBranches = true
        branchesError = nil
        defer { isLoadingBranches = false }
        do {
            let list = try await client.branches(owner: owner, repo: repoName)
            branches = list.map(\.name)
            if !branchOptions.contains(selectedBranch) {
                selectedBranch = defaultBranch
            }
        } catch is CancellationError {
        } catch {
            branchesError = error.localizedDescription
        }
    }

    @MainActor
    private func start() async {
        guard !isStarting else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        guard !selectedBranch.isEmpty else { return }
        isStarting = true
        errorMessage = nil
        defer { isStarting = false }
        do {
            try await client.dispatchWorkflow(
                owner: owner,
                repo: repoName,
                workflowID: workflow.id,
                ref: selectedBranch
            )
            Haptics.success()
            let branch = selectedBranch
            onStarted(workflow, branch)
            dismiss()
        } catch is CancellationError {
        } catch let error as GitHubError {
            Haptics.error()
            errorMessage = workflowErrorText(error)
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }

    private func workflowErrorText(_ error: GitHubError) -> String {
        if case .http(let status, let message) = error,
           status == 422,
           message.lowercased().contains("workflow_dispatch") {
            return "This workflow has no workflow_dispatch trigger, so it cannot be started manually. Add workflow_dispatch: under the on: section of \(workflow.path) on GitHub, then try again."
        }
        return error.localizedDescription
    }
}

// MARK: - Branches

struct BranchRow: View {
    let branch: Branch
    let isDefault: Bool
    let isDeleting: Bool
    let onCopy: () -> Void
    let onRename: (() -> Void)?
    let onDelete: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "arrow.triangle.branch")
                .font(.subheadline)
                .foregroundStyle(isDefault ? AppTheme.accent : AppTheme.textSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(branch.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if isDefault {
                    Pill(text: "Default", color: AppTheme.accent)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Button(action: onCopy) {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(AppTheme.accent)
                .accessibilityLabel("Copy branch name \(branch.name)")

                if let onRename {
                    Button(action: onRename) {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.accent)
                    .disabled(isDeleting)
                    .accessibilityLabel("Rename branch \(branch.name)")
                }

                if let onDelete {
                    Button(role: .destructive, action: onDelete) {
                        if isDeleting {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(AppTheme.danger)
                        } else {
                            Image(systemName: "trash")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.danger)
                    .disabled(isDeleting)
                    .accessibilityLabel("Delete branch \(branch.name)")
                }
            }
        }
        .padding(.vertical, 4)
    }
}


// MARK: - Edit repository details

/// Edits the description with PATCH /repos/{owner}/{repo} and the topics with
/// PUT /repos/{owner}/{repo}/topics. Topic names are validated before they are added.
struct EditRepoDetailsSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let repo: Repo
    let needsTopicsLoad: Bool
    let onSaved: @MainActor (Repo, [String]) -> Void

    @State private var descriptionText: String
    @State private var initialTopics: [String]
    @State private var draftTopics: [String]
    @State private var topicInput = ""
    @State private var topicError: String?
    @State private var isLoadingTopics = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didLoadTopics = false

    init(
        repo: Repo,
        topics: [String],
        needsTopicsLoad: Bool,
        onSaved: @escaping @MainActor (Repo, [String]) -> Void
    ) {
        self.repo = repo
        self.needsTopicsLoad = needsTopicsLoad
        self.onSaved = onSaved
        let cleaned = topics.map { $0.lowercased() }
        _descriptionText = State(initialValue: repo.description ?? "")
        _initialTopics = State(initialValue: cleaned)
        _draftTopics = State(initialValue: cleaned)
    }

    private var trimmedTopicInput: String {
        topicInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var topicInputError: String? {
        let raw = trimmedTopicInput
        guard !raw.isEmpty else { return nil }
        return topicProblem(for: normalizedTopic(raw))
    }

    private var canAddTopic: Bool {
        !isSaving && !isLoadingTopics && !trimmedTopicInput.isEmpty && topicInputError == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Description") {
                    TextField("Description (optional)", text: $descriptionText, axis: .vertical)
                        .lineLimit(3...6)
                        .disabled(isSaving)
                }
                .appRowBackground()

                Section {
                    if isLoadingTopics {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading topics…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        if draftTopics.isEmpty {
                            Text("No topics yet. Topics help people find this repository.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(draftTopics, id: \.self) { topic in
                                HStack(spacing: 8) {
                                    Text("#\(topic)")
                                        .font(.subheadline.weight(.semibold).monospaced())
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Button(role: .destructive) {
                                        draftTopics.removeAll { $0 == topic }
                                        topicError = nil
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(AppTheme.danger)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isSaving)
                                    .accessibilityLabel("Remove topic \(topic)")
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        HStack(spacing: 8) {
                            TextField("Add a topic", text: $topicInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .onSubmit { _ = addPendingTopic() }
                                .onChange(of: topicInput) { _, _ in
                                    topicError = nil
                                }
                            Button("Add") {
                                _ = addPendingTopic()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(AppTheme.accent)
                            .disabled(!canAddTopic)
                        }
                        if let message = topicInputError ?? topicError {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(AppTheme.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } header: {
                    Text("Topics")
                } footer: {
                    Text("Up to 20 topics, each 50 characters or fewer. Use lowercase letters, numbers, and hyphens, and start and end with a letter or number.")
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
            .navigationTitle("Edit repository")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(isSaving || isLoadingTopics)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .task {
                if !didLoadTopics {
                    didLoadTopics = true
                    if needsTopicsLoad {
                        await loadTopics()
                    }
                }
            }
        }
    }

    private func normalizedTopic(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while value.hasPrefix("#") {
            value.removeFirst()
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func topicProblem(for value: String) -> String? {
        if value.isEmpty {
            return "Enter a topic name."
        }
        if value.count > 50 {
            return "Topics can be at most 50 characters long."
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        if value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Use only lowercase letters, numbers, and hyphens."
        }
        if value.hasPrefix("-") || value.hasSuffix("-") {
            return "Start and end a topic with a letter or number, not a hyphen."
        }
        if draftTopics.contains(value) {
            return "That topic is already added."
        }
        if draftTopics.count >= 20 {
            return "A repository can have up to 20 topics."
        }
        return nil
    }

    @MainActor
    private func addPendingTopic() -> Bool {
        let raw = trimmedTopicInput
        guard !raw.isEmpty else { return true }
        let value = normalizedTopic(raw)
        if let problem = topicProblem(for: value) {
            topicError = problem
            return false
        }
        draftTopics.append(value)
        topicInput = ""
        topicError = nil
        return true
    }

    @MainActor
    private func loadTopics() async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoadingTopics else { return }
        isLoadingTopics = true
        errorMessage = nil
        defer { isLoadingTopics = false }
        do {
            let list = try await client.topics(owner: repo.ownerLogin, repo: repo.name)
                .map { $0.lowercased() }
            initialTopics = list
            draftTopics = list
        } catch is CancellationError {
        } catch {
            errorMessage = "Could not load this repository's topics: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        if !trimmedTopicInput.isEmpty {
            guard addPendingTopic() else { return }
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        let cleanDescription = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalDescription = (repo.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let descriptionChanged = cleanDescription != originalDescription
        let topicsChanged = draftTopics != initialTopics
        guard descriptionChanged || topicsChanged else {
            dismiss()
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        var latestRepo = repo
        var latestTopics = initialTopics
        var descriptionSaved = false
        do {
            if descriptionChanged {
                latestRepo = try await client.updateDescription(
                    owner: repo.ownerLogin,
                    repo: repo.name,
                    description: cleanDescription
                )
                descriptionSaved = true
                onSaved(latestRepo, latestTopics)
            }
            if topicsChanged {
                latestTopics = try await client.setTopics(
                    owner: repo.ownerLogin,
                    repo: repo.name,
                    topics: draftTopics
                )
                onSaved(latestRepo, latestTopics)
            }
            Haptics.success()
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            if descriptionSaved && topicsChanged {
                errorMessage = "Description saved, but the topics could not be updated: \(error.localizedDescription)"
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }
}


// MARK: - README

/// Shows the repository README fetched as raw Markdown from GitHub.
struct ReadmeView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var markdown: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false

    private var readmeURL: URL? {
        URL(string: repo.htmlURL + "#readme")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(repo.fullName)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("README")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let readmeURL {
                    Link(destination: readmeURL) {
                        Label("Open README on GitHub", systemImage: "arrow.up.right.square")
                    }
                    .accessibilityLabel("Open README on GitHub")
                }
            }
        }
        .refreshable {
            await loadReadme(force: true)
        }
        .task {
            if !hasLoaded {
                await loadReadme(force: false)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && markdown == nil {
            ProgressView("Loading README…")
                .tint(AppTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else if let errorMessage, markdown == nil {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadReadme(force: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let markdown {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            Card {
                MarkdownView(markdown: markdown)
            }
        } else {
            Card {
                ContentUnavailableView(
                    "No README",
                    systemImage: "book",
                    description: Text("This repository does not have a README file yet. Add one on GitHub to see it here.")
                )
            }
        }
    }

    @MainActor
    private func loadReadme(force: Bool) async {
        guard !isLoading else { return }
        if hasLoaded && !force { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let text = try await client.readme(owner: repo.ownerLogin, repo: repo.name)
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                markdown = text
            } else {
                markdown = nil
            }
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct MarkdownBlock: Identifiable {
    let id = UUID()
    let kind: Kind

    enum Kind {
        case heading(level: Int, text: String)
        case paragraph(String)
        case listItem(indent: Int, marker: String, text: String)
        case code(String)
        case quote(String)
        case rule
    }

    init(_ kind: Kind) {
        self.kind = kind
    }
}

/// Small GitHub-flavored Markdown helper: splits Markdown into headings, paragraphs, lists,
/// blockquotes, code blocks, and rules, and leaves inline emphasis, links, and code to
/// AttributedString's inline Markdown parser.
enum MarkdownParser {
    static func blocks(from markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var index = 0
        var paragraphLines: [String] = []

        func flushParagraph() {
            let text = paragraphLines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                blocks.append(MarkdownBlock(.paragraph(text)))
            }
            paragraphLines.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                index += 1
                var codeLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(MarkdownBlock(.code(codeLines.joined(separator: "\n"))))
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if isHorizontalRule(trimmed) {
                flushParagraph()
                blocks.append(MarkdownBlock(.rule))
                index += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(MarkdownBlock(.heading(level: heading.level, text: heading.text)))
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoteLines: [String] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    var content = String(current.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    index += 1
                }
                blocks.append(MarkdownBlock(.quote(quoteLines.joined(separator: " "))))
                continue
            }

            if let item = parseListItem(trimmed) {
                flushParagraph()
                let leadingSpaces = line.prefix { $0 == " " || $0 == "\t" }.count
                let indent = min(4, leadingSpaces / 2)
                blocks.append(MarkdownBlock(.listItem(indent: indent, marker: item.marker, text: item.text)))
                index += 1
                continue
            }

            paragraphLines.append(trimmed)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var level = 0
        for character in line {
            if character == "#" {
                level += 1
            } else {
                break
            }
        }
        guard level >= 1, level <= 6 else { return nil }
        let rest = line.dropFirst(level)
        guard rest.isEmpty || rest.hasPrefix(" ") else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func parseListItem(_ line: String) -> (marker: String, text: String)? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
            return ("•", String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        var digits = ""
        var rest = line[...]
        while let first = rest.first, first.isNumber {
            digits.append(first)
            rest = rest.dropFirst()
        }
        if !digits.isEmpty, rest.hasPrefix(".") {
            let after = rest.dropFirst()
            if after.hasPrefix(" ") {
                return ("\(digits).", String(after.dropFirst()).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }
}

enum MarkdownInline {
    /// Parses inline Markdown (links, emphasis, inline code) and styles code and links for the app theme.
    static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var result = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        let codeRanges = result.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let intent = run.inlinePresentationIntent, intent.contains(.code) else { return nil }
            return run.range
        }
        for range in codeRanges {
            result[range].foregroundColor = AppTheme.gold
            result[range].font = .system(.subheadline, design: .monospaced)
        }
        let linkRanges = result.runs.compactMap { run -> Range<AttributedString.Index>? in
            run.link == nil ? nil : run.range
        }
        for range in linkRanges {
            result[range].foregroundColor = AppTheme.accent
            result[range].underlineStyle = .single
        }
        return result
    }
}

struct MarkdownView: View {
    let markdown: String
    private let blocks: [MarkdownBlock]

    init(markdown: String) {
        self.markdown = markdown
        self.blocks = MarkdownParser.blocks(from: markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case .heading(let level, let text):
            Text(MarkdownInline.attributed(text))
                .font(headingFont(level))
                .foregroundStyle(AppTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .tint(AppTheme.accent)
                .padding(.top, level <= 2 ? 4 : 0)
        case .paragraph(let text):
            Text(MarkdownInline.attributed(text))
                .font(.body)
                .foregroundStyle(AppTheme.text)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .tint(AppTheme.accent)
        case .listItem(let indent, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker)
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(marker == "•" ? AppTheme.accent : AppTheme.textSecondary)
                    .frame(minWidth: 18, alignment: .trailing)
                Text(MarkdownInline.attributed(text))
                    .font(.body)
                    .foregroundStyle(AppTheme.text)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(AppTheme.accent)
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(AppTheme.text)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.backgroundBottom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
        case .quote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(AppTheme.accent.opacity(0.7))
                    .frame(width: 3)
                Text(MarkdownInline.attributed(text))
                    .font(.body)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(AppTheme.accent)
            }
            .padding(.leading, 4)
        case .rule:
            Rectangle()
                .fill(AppTheme.separator)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title2.weight(.bold)
        case 2: return .title3.weight(.bold)
        case 3: return .headline.weight(.bold)
        case 4: return .subheadline.weight(.bold)
        default: return .footnote.weight(.bold)
        }
    }
}


// MARK: - Commits

/// Lists the default branch's commits 30 at a time, with Load more and copy/open actions.
struct CommitsView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var commits: [CommitSummary] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var safariItem: SafariItem?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(repo.fullName)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Commits")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loadCommits(reset: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading || isLoadingMore)
                .accessibilityLabel("Refresh commits")
            }
        }
        .refreshable {
            await loadCommits(reset: true)
        }
        .task {
            if !hasLoaded {
                await loadCommits(reset: true)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast)
            }
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && commits.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading commits…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, commits.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadCommits(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if commits.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    "No commits yet",
                    systemImage: "smallcircle.filled.circle",
                    description: Text("This repository is empty. Push code to see its commit history here.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(commits) { commit in
                CommitCard(
                    commit: commit,
                    onOpen: { openCommit(commit) },
                    onCopySHA: { copySHA(commit) }
                )
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadCommits(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more commits…" : "Load more commits")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadCommits(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoading, !isLoadingMore else { return }
        if reset {
            isLoading = true
        } else {
            guard nextPage != nil else { return }
            isLoadingMore = true
        }
        errorMessage = nil
        defer {
            if reset {
                isLoading = false
            } else {
                isLoadingMore = false
            }
        }
        do {
            let requestedPage = reset ? 1 : (nextPage ?? 1)
            let page = try await client.commits(
                owner: repo.ownerLogin,
                repo: repo.name,
                page: requestedPage
            )
            if reset {
                commits = page.items
            } else {
                let existing = Set(commits.map(\.sha))
                commits.append(contentsOf: page.items.filter { !existing.contains($0.sha) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch let error as GitHubError {
            if case .http(let status, _) = error, status == 409 {
                // GitHub replies 409 Conflict when the repository has no commits yet.
                if reset {
                    commits = []
                    nextPage = nil
                    errorMessage = nil
                    hasLoaded = true
                }
            } else {
                errorMessage = error.localizedDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func openCommit(_ commit: CommitSummary) {
        guard let url = URL(string: commit.htmlURL) else {
            errorMessage = "This commit has no usable GitHub link."
            return
        }
        safariItem = SafariItem(url: url)
    }

    @MainActor
    private func copySHA(_ commit: CommitSummary) {
        UIPasteboard.general.string = commit.sha
        Haptics.tap()
        showToast("Commit SHA copied.")
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

struct CommitCard: View {
    let commit: CommitSummary
    let onOpen: () -> Void
    let onCopySHA: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Button(action: onOpen) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "smallcircle.filled.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 26, height: 26)
                            .background(
                                AppTheme.accent.opacity(0.20),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
                            )
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(commit.title)
                                .font(.headline)
                                .foregroundStyle(AppTheme.text)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(metadata)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open commit \(commit.shortSHA) on GitHub")

                Button(action: onCopySHA) {
                    Text(commit.shortSHA)
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AppTheme.accent.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy commit SHA \(commit.shortSHA)")
            }
        }
    }

    private var metadata: String {
        var parts = [commit.authorDisplayName]
        if let date = commit.date {
            parts.append(Format.date(date))
        }
        return parts.joined(separator: " · ")
    }
}


// MARK: - Issues

enum IssueStateFilter: String, CaseIterable, Identifiable {
    case open = "Open"
    case closed = "Closed"

    var id: String { rawValue }

    var apiValue: String {
        self == .open ? "open" : "closed"
    }
}

/// Lists repository issues for the chosen state and creates new issues.
/// Search field shared by the Issues and Pull requests screens.
struct ListSearchBar: View {
    let placeholder: String
    @Binding var text: String
    let matchSummary: String

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(AppTheme.textSecondary)
                    TextField(placeholder, text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(AppTheme.text)
                    if !text.isEmpty {
                        Button {
                            text = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.cardBottom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
                if !trimmed.isEmpty {
                    HStack(spacing: 8) {
                        Text(matchSummary)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer(minLength: 8)
                        Button("Clear") {
                            text = ""
                        }
                        .font(.caption.weight(.semibold))
                        .tint(AppTheme.accent)
                    }
                }
            }
        }
    }
}

struct IssuesView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var issues: [Issue] = []
    @State private var stateFilter: IssueStateFilter = .open
    @State private var searchQuery = ""
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var showNewIssue = false
    @State private var toast: String?

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredIssues: [Issue] {
        let query = trimmedQuery
        guard !query.isEmpty else { return issues }
        let numberQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
        return issues.filter { issue in
            if !numberQuery.isEmpty, String(issue.number).contains(numberQuery) {
                return true
            }
            if issue.title.localizedCaseInsensitiveContains(query) {
                return true
            }
            if issue.authorDisplayName.localizedCaseInsensitiveContains(query) {
                return true
            }
            return issue.labels.contains { $0.name.localizedCaseInsensitiveContains(query) }
        }
    }

    private var issueMatchSummary: String {
        "\(filteredIssues.count) of \(issues.count) \(issues.count == 1 ? "issue" : "issues")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("State", selection: $stateFilter) {
                    ForEach(IssueStateFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                ListSearchBar(
                    placeholder: "Search issues",
                    text: $searchQuery,
                    matchSummary: issueMatchSummary
                )
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Issues")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewIssue = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New issue")
            }
        }
        .refreshable {
            await loadIssues(reset: true)
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadIssues(reset: true)
            }
        }
        .onChange(of: stateFilter) { _, _ in
            issues = []
            nextPage = nil
            errorMessage = nil
            hasLoaded = false
            isLoadingMore = false
            isLoading = true
            Task { await loadIssues(reset: true) }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast)
            }
        }
        .sheet(isPresented: $showNewIssue) {
            NewIssueSheet(owner: repo.ownerLogin, repoName: repo.name) { issue in
                issueCreated(issue)
            }
            .environmentObject(app)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && issues.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading issues…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, issues.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadIssues(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if issues.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    stateFilter == .open ? "No open issues" : "No closed issues",
                    systemImage: stateFilter == .open ? "checkmark.circle" : "archivebox",
                    description: Text(stateFilter == .open
                        ? "This repository has no open issues. Tap plus to create one."
                        : "This repository has no closed issues yet.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if filteredIssues.isEmpty {
                Card {
                    ContentUnavailableView {
                        Label("No matching issues", systemImage: "magnifyingglass")
                    } description: {
                        Text("No loaded issue matches “\(trimmedQuery)”.")
                    } actions: {
                        Button("Clear search") {
                            searchQuery = ""
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ForEach(filteredIssues) { issue in
                    NavigationLink {
                        IssueDetailView(repo: repo, issue: issue)
                            .environmentObject(app)
                    } label: {
                        IssueCard(issue: issue)
                    }
                    .buttonStyle(.plain)
                }
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadIssues(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more issues…" : "Load more issues")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadIssues(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        let requestedState = stateFilter.apiValue
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard !isLoadingMore, let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                if requestedState == stateFilter.apiValue {
                    isLoading = false
                }
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.issues(
                owner: repo.ownerLogin,
                repo: repo.name,
                state: requestedState,
                page: requestedPage
            )
            guard requestedState == stateFilter.apiValue else { return }
            let fresh = page.items.filter { !$0.isPullRequest }
            if reset {
                issues = fresh
            } else {
                let existing = Set(issues.map(\.id))
                issues.append(contentsOf: fresh.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            if requestedState == stateFilter.apiValue {
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func issueCreated(_ issue: Issue) {
        showToast("Created issue #\(issue.number).")
        if stateFilter == .open {
            Task { await loadIssues(reset: true) }
        } else {
            stateFilter = .open
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

struct IssueCard: View {
    let issue: Issue

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Text("#\(issue.number)")
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.accent.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                        .foregroundStyle(AppTheme.accent)
                    Text(issue.title)
                        .font(.headline)
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 10) {
                    Label(issue.authorDisplayName, systemImage: "person.crop.circle")
                    Label(Format.date(issue.createdAt), systemImage: "clock")
                    Spacer(minLength: 8)
                    Label("\(issue.comments)", systemImage: "bubble.left")
                        .accessibilityLabel("\(issue.comments) \(issue.comments == 1 ? "comment" : "comments")")
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                if !issue.labels.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(issue.labels) { label in
                                Pill(text: label.name, color: AppTheme.plum)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

struct NewIssueSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let onCreated: @MainActor (Issue) -> Void

    @State private var titleText = ""
    @State private var bodyText = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var trimmedTitle: String {
        titleText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Issue title", text: $titleText)
                        .disabled(isSubmitting)
                }
                .appRowBackground()

                Section("Body") {
                    TextField("Describe the issue (optional)", text: $bodyText, axis: .vertical)
                        .lineLimit(6...14)
                        .disabled(isSubmitting)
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
            .navigationTitle("New issue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Create")
                        }
                    }
                    .disabled(isSubmitting || trimmedTitle.isEmpty)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
        }
    }

    @MainActor
    private func create() async {
        guard !isSubmitting else { return }
        let title = trimmedTitle
        guard !title.isEmpty else {
            errorMessage = "Add a title for the issue before you create it."
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let issue = try await client.createIssue(
                owner: owner,
                repo: repoName,
                title: title,
                body: bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            Haptics.success()
            onCreated(issue)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Repository files

/// Browses the repository's default branch folders and files with a breadcrumb path.
struct RepoFilesView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var currentPath = ""
    @State private var items: [RepoContentItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var busyFileID: String?
    @State private var safariItem: SafariItem?
    @State private var exportItem: ExportItem?

    private var pathComponents: [String] {
        currentPath.split(separator: "/").map(String.init)
    }

    private var currentFolderName: String {
        pathComponents.last ?? ""
    }

    private var folderTitle: String {
        currentFolderName.isEmpty ? "Files" : currentFolderName
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                breadcrumb
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle(folderTitle)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadContents()
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadContents()
            }
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
        .sheet(item: $exportItem) { item in
            DocumentExporter(urls: item.urls) {
                exportItem = nil
            }
            .ignoresSafeArea()
        }
    }

    private var breadcrumb: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    navigate(to: "")
                } label: {
                    breadcrumbChip(repo.name, isCurrent: currentPath.isEmpty, isRoot: true)
                }
                .buttonStyle(.plain)

                ForEach(Array(pathComponents.enumerated()), id: \.offset) { index, component in
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                    let target = pathComponents.prefix(index + 1).joined(separator: "/")
                    Button {
                        navigate(to: target)
                    } label: {
                        breadcrumbChip(
                            component,
                            isCurrent: index == pathComponents.count - 1,
                            isRoot: false
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func breadcrumbChip(_ title: String, isCurrent: Bool, isRoot: Bool) -> some View {
        HStack(spacing: 4) {
            if isRoot {
                Image(systemName: "folder")
                    .font(.caption2.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(isCurrent ? AppTheme.accent.opacity(0.22) : AppTheme.card, in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                isCurrent ? AppTheme.accent.opacity(0.55) : AppTheme.cardBorder,
                lineWidth: 1
            )
        )
        .foregroundStyle(isCurrent ? AppTheme.accent : AppTheme.textSecondary)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && items.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading files…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, items.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadContents() }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if items.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    currentPath.isEmpty ? "No files yet" : "This folder is empty",
                    systemImage: "folder",
                    description: Text(currentPath.isEmpty
                        ? "This repository has no files on its default branch yet."
                        : "This folder has no files or subfolders.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(items) { item in
                if item.isDirectory {
                    Button {
                        navigate(to: item.path)
                    } label: {
                        FolderRow(item: item)
                    }
                    .buttonStyle(.plain)
                } else {
                    FileRow(
                        item: item,
                        isBusy: busyFileID == item.id,
                        onOpen: { openFile(item) },
                        onSave: { saveFile(item) }
                    )
                }
            }
        }
    }

    @MainActor
    private func navigate(to path: String) {
        guard path != currentPath else { return }
        currentPath = path
        items = []
        errorMessage = nil
        hasLoaded = false
        Task { await loadContents() }
    }

    @MainActor
    private func loadContents() async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        let requestedPath = currentPath
        isLoading = true
        errorMessage = nil
        defer {
            if requestedPath == currentPath {
                isLoading = false
            }
        }
        do {
            let list = try await client.contents(
                owner: repo.ownerLogin,
                repo: repo.name,
                path: requestedPath,
                ref: repo.defaultBranch
            )
            guard requestedPath == currentPath else { return }
            items = sortItems(list)
            hasLoaded = true
        } catch is CancellationError {
        } catch let error as GitHubError {
            guard requestedPath == currentPath else { return }
            if case .http(let status, _) = error, status == 404, requestedPath.isEmpty {
                // GitHub replies 404 at the root when the default branch has no files yet.
                items = []
                errorMessage = nil
                hasLoaded = true
            } else {
                errorMessage = error.localizedDescription
            }
        } catch {
            guard requestedPath == currentPath else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func sortItems(_ list: [RepoContentItem]) -> [RepoContentItem] {
        list.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    @MainActor
    private func openFile(_ item: RepoContentItem) {
        guard let link = item.htmlURL, let url = URL(string: link) else {
            errorMessage = "This file has no usable GitHub link."
            return
        }
        safariItem = SafariItem(url: url)
    }

    @MainActor
    private func saveFile(_ item: RepoContentItem) {
        guard busyFileID == nil else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        busyFileID = item.id
        Task {
            defer { busyFileID = nil }
            do {
                let fileURL = try await client.downloadContentsFile(
                    owner: repo.ownerLogin,
                    repo: repo.name,
                    path: item.path,
                    ref: repo.defaultBranch
                )
                exportItem = ExportItem(urls: [fileURL])
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct FileIconBadge: View {
    let systemName: String
    let tint: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(tint.opacity(0.20), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tint.opacity(0.45), lineWidth: 1)
            )
    }
}

struct FolderRow: View {
    let item: RepoContentItem

    var body: some View {
        Card {
            HStack(spacing: 12) {
                FileIconBadge(systemName: "folder.fill", tint: AppTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("Folder")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
    }
}

struct FileRow: View {
    let item: RepoContentItem
    let isBusy: Bool
    let onOpen: () -> Void
    let onSave: () -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    FileIconBadge(systemName: "doc.text", tint: AppTheme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.text)
                            .lineLimit(2)
                        Text(sizeText)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer(minLength: 8)
                }
                HStack(spacing: 8) {
                    Button(action: onOpen) {
                        Label("Open", systemImage: "safari")
                    }
                    Button(action: onSave) {
                        if isBusy {
                            Label("Saving…", systemImage: "hourglass")
                        } else {
                            Label("Save", systemImage: "arrow.down.to.line")
                        }
                    }
                    .disabled(isBusy)
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }

    private var sizeText: String {
        if let size = item.size {
            return Format.bytes(size)
        }
        return item.type.capitalized
    }
}


// MARK: - Pull requests

enum PullRequestStateFilter: String, CaseIterable, Identifiable {
    case open = "Open"
    case closed = "Closed"

    var id: String { rawValue }

    var apiValue: String {
        self == .open ? "open" : "closed"
    }
}

/// Lists open or closed pull requests 30 at a time and opens them on GitHub.
struct PullRequestsView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var pullRequests: [PullRequest] = []
    @State private var stateFilter: PullRequestStateFilter = .open
    @State private var searchQuery = ""
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var safariItem: SafariItem?
    @State private var showNewPullRequest = false
    @State private var toast: String?

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredPullRequests: [PullRequest] {
        let query = trimmedQuery
        guard !query.isEmpty else { return pullRequests }
        let numberQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
        return pullRequests.filter { pull in
            if !numberQuery.isEmpty, String(pull.number).contains(numberQuery) {
                return true
            }
            if pull.title.localizedCaseInsensitiveContains(query) {
                return true
            }
            if pull.authorDisplayName.localizedCaseInsensitiveContains(query) {
                return true
            }
            if pull.headBranch.localizedCaseInsensitiveContains(query) {
                return true
            }
            return pull.baseBranch.localizedCaseInsensitiveContains(query)
        }
    }

    private var pullRequestMatchSummary: String {
        "\(filteredPullRequests.count) of \(pullRequests.count) \(pullRequests.count == 1 ? "pull request" : "pull requests")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("State", selection: $stateFilter) {
                    ForEach(PullRequestStateFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                ListSearchBar(
                    placeholder: "Search pull requests",
                    text: $searchQuery,
                    matchSummary: pullRequestMatchSummary
                )
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Pull requests")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewPullRequest = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New pull request")
            }
        }
        .refreshable {
            await loadPullRequests(reset: true)
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadPullRequests(reset: true)
            }
        }
        .onChange(of: stateFilter) { _, _ in
            pullRequests = []
            nextPage = nil
            errorMessage = nil
            hasLoaded = false
            isLoadingMore = false
            isLoading = true
            Task { await loadPullRequests(reset: true) }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast)
            }
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showNewPullRequest) {
            NewPullRequestSheet(
                owner: repo.ownerLogin,
                repoName: repo.name,
                defaultBranch: repo.defaultBranch
            ) {
                pullRequestCreated()
            }
            .environmentObject(app)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && pullRequests.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading pull requests…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, pullRequests.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadPullRequests(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if pullRequests.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    stateFilter == .open ? "No open pull requests" : "No closed pull requests",
                    systemImage: "arrow.triangle.branch",
                    description: Text(stateFilter == .open
                        ? "This repository has no open pull requests."
                        : "This repository has no closed pull requests yet.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if filteredPullRequests.isEmpty {
                Card {
                    ContentUnavailableView {
                        Label("No matching pull requests", systemImage: "magnifyingglass")
                    } description: {
                        Text("No loaded pull request matches “\(trimmedQuery)”.")
                    } actions: {
                        Button("Clear search") {
                            searchQuery = ""
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ForEach(filteredPullRequests) { pull in
                    Button {
                        openPullRequest(pull)
                    } label: {
                        PullRequestCard(pull: pull)
                    }
                    .buttonStyle(.plain)
                }
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadPullRequests(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more pull requests…" : "Load more pull requests")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadPullRequests(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        let requestedState = stateFilter.apiValue
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard !isLoadingMore, let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                if requestedState == stateFilter.apiValue {
                    isLoading = false
                }
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.pullRequests(
                owner: repo.ownerLogin,
                repo: repo.name,
                state: requestedState,
                page: requestedPage
            )
            guard requestedState == stateFilter.apiValue else { return }
            if reset {
                pullRequests = page.items
            } else {
                let existing = Set(pullRequests.map(\.id))
                pullRequests.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            if requestedState == stateFilter.apiValue {
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func openPullRequest(_ pull: PullRequest) {
        guard let url = URL(string: pull.htmlURL) else {
            errorMessage = "This pull request has no usable GitHub link."
            return
        }
        safariItem = SafariItem(url: url)
    }

    @MainActor
    private func pullRequestCreated() {
        showToast("Pull request created.")
        if stateFilter == .open {
            Task { await loadPullRequests(reset: true) }
        } else {
            stateFilter = .open
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

struct PullRequestCard: View {
    let pull: PullRequest

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Text("#\(pull.number)")
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.accent.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                        .foregroundStyle(AppTheme.accent)
                    Text(pull.title)
                        .font(.headline)
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if pull.isDraft {
                        Pill(text: "Draft", color: AppTheme.warning)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.caption)
                    Text(pull.branchLine)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.leading)
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)

                HStack(spacing: 10) {
                    Label(pull.authorDisplayName, systemImage: "person.crop.circle")
                    Label(Format.date(pull.createdAt), systemImage: "clock")
                    Spacer(minLength: 8)
                    Label("\(pull.commentCount)", systemImage: "bubble.left")
                        .accessibilityLabel("\(pull.commentCount) \(pull.commentCount == 1 ? "comment" : "comments")")
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }
}


// MARK: - Actions variables

private enum VariableSheetTarget: Identifiable {
    case create
    case edit(ActionVariable)

    var id: String {
        switch self {
        case .create:
            return "create"
        case .edit(let variable):
            return "edit-\(variable.name)"
        }
    }

    var existing: ActionVariable? {
        if case .edit(let variable) = self { return variable }
        return nil
    }
}

/// Lists Actions variables 30 at a time and creates, edits, or deletes them.
struct ActionsVariablesView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var variables: [ActionVariable] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var sheetTarget: VariableSheetTarget?
    @State private var pendingDelete: ActionVariable?
    @State private var deletingName: String?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Variables")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    sheetTarget = .create
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New variable")
            }
        }
        .refreshable {
            await loadVariables(reset: true)
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadVariables(reset: true)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast)
            }
        }
        .sheet(item: $sheetTarget) { target in
            VariableEditorSheet(
                owner: repo.ownerLogin,
                repoName: repo.name,
                existing: target.existing
            ) { name, value in
                variableSaved(name: name, value: value, editingName: target.existing?.name)
            }
            .environmentObject(app)
        }
        .confirmationDialog(
            "Delete this variable?",
            isPresented: deletePresented,
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { variable in
            Button("Delete variable", role: .destructive) {
                pendingDelete = nil
                Task { await deleteVariable(variable) }
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: { variable in
            Text("This deletes \(variable.name) from \(repo.name). Workflows that use it will read an empty value. This cannot be undone.")
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && variables.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading variables…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, variables.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadVariables(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if variables.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    "No variables yet",
                    systemImage: "slider.horizontal.3",
                    description: Text("This repository has no Actions variables. Tap plus to create one.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(variables) { variable in
                VariableCard(
                    variable: variable,
                    isDeleting: deletingName == variable.name,
                    onEdit: { sheetTarget = .edit(variable) },
                    onDelete: { pendingDelete = variable }
                )
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadVariables(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more variables…" : "Load more variables")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadVariables(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard !isLoadingMore, let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                isLoading = false
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.variables(
                owner: repo.ownerLogin,
                repo: repo.name,
                page: requestedPage
            )
            if reset {
                variables = page.items
            } else {
                let existing = Set(variables.map(\.name))
                variables.append(contentsOf: page.items.filter { !existing.contains($0.name) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func variableSaved(name: String, value: String, editingName: String?) {
        if let editingName, let index = variables.firstIndex(where: { $0.name == editingName }) {
            variables[index] = variables[index].withValue(value)
            showToast("Updated \(editingName).")
        } else {
            variables.removeAll { $0.name == name }
            variables.append(ActionVariable(name: name, value: value, createdAt: nil, updatedAt: nil))
            variables.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            showToast("Created \(name).")
        }
    }

    @MainActor
    private func deleteVariable(_ variable: ActionVariable) async {
        guard deletingName == nil else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        deletingName = variable.name
        errorMessage = nil
        defer { deletingName = nil }
        do {
            try await client.deleteVariable(
                owner: repo.ownerLogin,
                repo: repo.name,
                name: variable.name
            )
            variables.removeAll { $0.name == variable.name }
            Haptics.success()
            showToast("Deleted \(variable.name).")
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

struct VariableCard: View {
    let variable: ActionVariable
    let isDeleting: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(variable.name)
                    .font(.caption.monospaced().weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.accent.opacity(0.20), in: Capsule())
                    .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                    .foregroundStyle(AppTheme.accent)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(variable.value.isEmpty ? "Empty value" : variable.value)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button(action: onEdit) {
                        Label("Edit", systemImage: "pencil")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.accent)
                    .disabled(isDeleting)

                    Button(role: .destructive, action: onDelete) {
                        if isDeleting {
                            HStack(spacing: 5) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Deleting…")
                            }
                        } else {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.danger)
                    .disabled(isDeleting)
                }
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }
}

struct VariableEditorSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let existing: ActionVariable?
    let onSaved: @MainActor (String, String) -> Void

    @State private var nameText: String
    @State private var valueText: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        owner: String,
        repoName: String,
        existing: ActionVariable?,
        onSaved: @escaping @MainActor (String, String) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.existing = existing
        self.onSaved = onSaved
        _nameText = State(initialValue: existing?.name ?? "")
        _valueText = State(initialValue: existing?.value ?? "")
    }

    private var isEditing: Bool { existing != nil }

    private var trimmedName: String {
        nameText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameProblem: String? {
        let name = trimmedName
        if name.isEmpty { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        if name.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Use only uppercase letters, numbers, and underscores."
        }
        if name.hasPrefix("GITHUB_") {
            return "Names cannot start with GITHUB_."
        }
        return nil
    }

    private var canSave: Bool {
        !isSaving && (isEditing || (!trimmedName.isEmpty && nameProblem == nil))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Variable name (for example API_URL)", text: $nameText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .disabled(isSaving || isEditing)
                    if let nameProblem {
                        Text(nameProblem)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !isEditing {
                        Text("Use uppercase letters, numbers, and underscores. Names cannot start with GITHUB_.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .appRowBackground()

                Section("Value") {
                    TextField("Variable value", text: $valueText, axis: .vertical)
                        .lineLimit(2...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isSaving)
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
            .navigationTitle(isEditing ? "Edit variable" : "New variable")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        let name = trimmedName
        if !isEditing {
            guard !name.isEmpty else {
                errorMessage = "Add a variable name before saving."
                return
            }
            if let problem = nameProblem {
                errorMessage = problem
                return
            }
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            if let existing {
                try await client.updateVariable(
                    owner: owner,
                    repo: repoName,
                    name: existing.name,
                    value: valueText
                )
                Haptics.success()
                onSaved(existing.name, valueText)
            } else {
                try await client.createVariable(
                    owner: owner,
                    repo: repoName,
                    name: name,
                    value: valueText
                )
                Haptics.success()
                onSaved(name, valueText)
            }
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - New release

/// Creates a release with POST /repos/{owner}/{repo}/releases.
struct NewReleaseSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let onCreated: @MainActor () -> Void

    @State private var tagName = ""
    @State private var titleText = ""
    @State private var notesText = ""
    @State private var isDraft = false
    @State private var isPrerelease = false
    @State private var isPublishing = false
    @State private var errorMessage: String?

    private var trimmedTag: String {
        tagName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tag name (for example v1.0.0)", text: $tagName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isPublishing)
                    Text("GitHub creates the tag at the default branch if it does not exist yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("Tag")
                }
                .appRowBackground()

                Section("Title") {
                    TextField("Release title (optional)", text: $titleText)
                        .disabled(isPublishing)
                }
                .appRowBackground()

                Section("Release notes") {
                    TextField("Describe this release (optional)", text: $notesText, axis: .vertical)
                        .lineLimit(5...12)
                        .disabled(isPublishing)
                }
                .appRowBackground()

                Section("Options") {
                    Toggle("Draft", isOn: $isDraft)
                        .disabled(isPublishing)
                    Toggle("Pre-release", isOn: $isPrerelease)
                        .disabled(isPublishing)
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
            .navigationTitle("New release")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isPublishing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await publish() }
                    } label: {
                        if isPublishing {
                            ProgressView()
                        } else {
                            Text("Publish")
                        }
                    }
                    .disabled(isPublishing || trimmedTag.isEmpty)
                    .accessibilityLabel("Publish release")
                }
            }
            .interactiveDismissDisabled(isPublishing)
        }
    }

    @MainActor
    private func publish() async {
        guard !isPublishing else { return }
        let tag = trimmedTag
        guard !tag.isEmpty else {
            errorMessage = "Add a tag name before publishing the release."
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isPublishing = true
        errorMessage = nil
        defer { isPublishing = false }
        do {
            try await client.createRelease(
                owner: owner,
                repo: repoName,
                tagName: tag,
                name: titleText.trimmingCharacters(in: .whitespacesAndNewlines),
                body: notesText.trimmingCharacters(in: .whitespacesAndNewlines),
                draft: isDraft,
                prerelease: isPrerelease
            )
            Haptics.success()
            onCreated()
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Issue details

/// Shows one issue with its comments, a comment composer, and Close/Reopen actions.
struct IssueDetailView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var issue: Issue
    @State private var isLoadingIssue = false
    @State private var issueError: String?

    @State private var comments: [IssueComment] = []
    @State private var isLoadingComments = false
    @State private var isLoadingMoreComments = false
    @State private var commentsError: String?
    @State private var hasLoadedComments = false
    @State private var nextPage: Int?

    @State private var commentText = ""
    @State private var isPostingComment = false
    @State private var stateBusy = false
    @State private var pendingState: String?
    @State private var actionError: String?
    @State private var showEditIssue = false
    @State private var showLabelPicker = false
    @State private var toast: String?

    init(repo: Repo, issue: Issue) {
        self.repo = repo
        _issue = State(initialValue: issue)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let actionError {
                    ErrorBanner(message: actionError)
                }
                if let issueError {
                    Card {
                        ErrorBanner(message: issueError)
                        Button("Try again") {
                            Task { await loadIssue() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                issueHeaderCard
                commentsSection
                commentComposer
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Issue #\(issue.number)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") {
                    showEditIssue = true
                }
                .accessibilityLabel("Edit issue")
            }
        }
        .refreshable {
            await loadIssue()
            await loadComments(reset: true)
        }
        .task {
            await loadIssue()
            if !hasLoadedComments && !isLoadingComments {
                await loadComments(reset: true)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast)
            }
        }
        .sheet(isPresented: $showEditIssue) {
            EditIssueSheet(
                owner: repo.ownerLogin,
                repoName: repo.name,
                issue: issue
            ) { updated in
                issueEdited(updated)
            }
            .environmentObject(app)
        }
        .sheet(isPresented: $showLabelPicker) {
            IssueLabelsSheet(
                owner: repo.ownerLogin,
                repoName: repo.name,
                issue: issue
            ) { updated in
                issueLabelsUpdated(updated)
            }
            .environmentObject(app)
        }
        .confirmationDialog(
            stateConfirmTitle,
            isPresented: stateConfirmPresented,
            titleVisibility: .visible
        ) {
            Button(stateConfirmButtonTitle, role: pendingState == "closed" ? .destructive : nil) {
                if let target = pendingState {
                    pendingState = nil
                    Task { await applyState(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                pendingState = nil
            }
        } message: {
            Text(stateConfirmMessage)
        }
    }

    private var issueHeaderCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Text("#\(issue.number)")
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.accent.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                        .foregroundStyle(AppTheme.accent)
                    Text(issue.title)
                        .font(.headline)
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 10) {
                    Label(issue.authorDisplayName, systemImage: "person.crop.circle")
                    Label(Format.date(issue.createdAt), systemImage: "clock")
                    Spacer(minLength: 8)
                    if isLoadingIssue {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(AppTheme.accent)
                    }
                    Pill(
                        text: issue.state == "closed" ? "Closed" : "Open",
                        color: issue.state == "closed" ? AppTheme.pink : AppTheme.success
                    )
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                if !issue.labels.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(issue.labels) { label in
                                Pill(text: label.name, color: AppTheme.plum)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let bodyText = issue.body?.trimmingCharacters(in: .whitespacesAndNewlines), !bodyText.isEmpty {
                    Text(bodyText)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } else {
                    Text("This issue has no description.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Divider()

                HStack(spacing: 12) {
                    Button {
                        showLabelPicker = true
                    } label: {
                        Label("Edit labels", systemImage: "tag")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.accent)

                    Button {
                        pendingState = issue.state == "closed" ? "open" : "closed"
                    } label: {
                        if stateBusy {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(issue.state == "closed" ? "Reopening…" : "Closing…")
                            }
                        } else {
                            Label(
                                issue.state == "closed" ? "Reopen issue…" : "Close issue…",
                                systemImage: issue.state == "closed" ? "arrow.uturn.backward.circle" : "checkmark.circle"
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(issue.state == "closed" ? AppTheme.success : AppTheme.danger)
                    .disabled(stateBusy)
                }
            }
        }
    }

    @ViewBuilder
    private var commentsSection: some View {
        if isLoadingComments && comments.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading comments…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let commentsError, comments.isEmpty {
            Card {
                ErrorBanner(message: commentsError)
                Button("Try again") {
                    Task { await loadComments(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if comments.isEmpty && hasLoadedComments {
            Card {
                ContentUnavailableView(
                    "No comments yet",
                    systemImage: "bubble.left",
                    description: Text("Be the first to comment on this issue.")
                )
            }
        } else {
            if let commentsError {
                Card {
                    ErrorBanner(message: commentsError)
                    Button("Try again") {
                        Task { await loadComments(reset: comments.isEmpty) }
                    }
                    .buttonStyle(.bordered)
                }
            }
            ForEach(comments) { comment in
                IssueCommentCard(comment: comment)
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadComments(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMoreComments {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMoreComments ? "Loading more comments…" : "Load more comments")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMoreComments)
                }
            }
        }
    }

    private var commentComposer: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add a comment")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.text)
                TextField("Write a comment", text: $commentText, axis: .vertical)
                    .lineLimit(3...8)
                    .disabled(isPostingComment)
                    .foregroundStyle(AppTheme.text)
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        Task { await postComment() }
                    } label: {
                        if isPostingComment {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Sending…")
                            }
                        } else {
                            Label("Send", systemImage: "paperplane.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isPostingComment || commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var stateConfirmPresented: Binding<Bool> {
        Binding(
            get: { pendingState != nil },
            set: { if !$0 { pendingState = nil } }
        )
    }

    private var stateConfirmTitle: String {
        pendingState == "closed" ? "Close this issue?" : "Reopen this issue?"
    }

    private var stateConfirmButtonTitle: String {
        pendingState == "closed" ? "Close issue" : "Reopen issue"
    }

    private var stateConfirmMessage: String {
        if pendingState == "closed" {
            return "Closing \(issue.title) marks it as closed. You can reopen it anytime."
        }
        return "Reopening \(issue.title) marks it as open again."
    }

    @MainActor
    private func loadIssue() async {
        guard !isLoadingIssue else { return }
        guard let client = app.client else {
            issueError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingIssue = true
        issueError = nil
        defer { isLoadingIssue = false }
        do {
            issue = try await client.issue(owner: repo.ownerLogin, repo: repo.name, number: issue.number)
        } catch is CancellationError {
        } catch {
            issueError = error.localizedDescription
        }
    }

    @MainActor
    private func loadComments(reset: Bool) async {
        guard let client = app.client else {
            commentsError = GitHubError.noToken.errorDescription
            return
        }
        guard !isLoadingComments, !isLoadingMoreComments else { return }
        let requestedPage: Int
        if reset {
            isLoadingComments = true
            requestedPage = 1
            commentsError = nil
        } else {
            guard let next = nextPage else { return }
            isLoadingMoreComments = true
            requestedPage = next
        }
        defer {
            if reset {
                isLoadingComments = false
            } else {
                isLoadingMoreComments = false
            }
        }
        do {
            let page = try await client.issueComments(
                owner: repo.ownerLogin,
                repo: repo.name,
                number: issue.number,
                page: requestedPage
            )
            if reset {
                comments = page.items
            } else {
                let existing = Set(comments.map(\.id))
                comments.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoadedComments = true
        } catch is CancellationError {
        } catch {
            commentsError = error.localizedDescription
        }
    }

    @MainActor
    private func postComment() async {
        guard !isPostingComment else { return }
        let body = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        isPostingComment = true
        actionError = nil
        defer { isPostingComment = false }
        do {
            _ = try await client.createIssueComment(
                owner: repo.ownerLogin,
                repo: repo.name,
                number: issue.number,
                body: body
            )
            commentText = ""
            Haptics.success()
            showToast("Comment posted.")
            await loadComments(reset: true)
        } catch is CancellationError {
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func applyState(_ target: String) async {
        guard !stateBusy else { return }
        guard let client = app.client else {
            actionError = GitHubError.noToken.errorDescription
            return
        }
        stateBusy = true
        actionError = nil
        defer { stateBusy = false }
        do {
            let updated = try await client.setIssueState(
                owner: repo.ownerLogin,
                repo: repo.name,
                number: issue.number,
                state: target
            )
            issue = updated.withState(target)
            Haptics.success()
            showToast(target == "closed" ? "Issue closed." : "Issue reopened.")
        } catch is CancellationError {
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }

    @MainActor
    private func issueEdited(_ updated: Issue) {
        issue = updated
        Haptics.success()
        showToast("Issue updated.")
    }

    @MainActor
    private func issueLabelsUpdated(_ updated: Issue) {
        issue = updated
        Haptics.success()
        showToast("Issue labels updated.")
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

struct IssueCommentCard: View {
    let comment: IssueComment

    private var trimmedBody: String {
        (comment.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Label(comment.authorDisplayName, systemImage: "person.crop.circle")
                    Label(Format.date(comment.createdAt), systemImage: "clock")
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                if trimmedBody.isEmpty {
                    Text("No comment text.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    Text(trimmedBody)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }
}


// MARK: - New branch

/// Creates a branch from a starting branch with POST /repos/{owner}/{repo}/git/refs.
struct NewBranchSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let defaultBranch: String
    let onCreated: @MainActor (String) -> Void

    @State private var branchName = ""
    @State private var branches: [Branch] = []
    @State private var selectedBase: String
    @State private var isLoadingBranches = false
    @State private var branchesError: String?
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var didLoad = false

    init(
        owner: String,
        repoName: String,
        defaultBranch: String,
        onCreated: @escaping @MainActor (String) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.defaultBranch = defaultBranch
        self.onCreated = onCreated
        _selectedBase = State(initialValue: defaultBranch)
    }

    private var trimmedName: String {
        branchName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameProblem: String? {
        let name = trimmedName
        if name.isEmpty { return nil }
        if name.contains(" ") || name.contains("\t") {
            return "Branch names cannot contain spaces."
        }
        if name.contains("..") {
            return "Branch names cannot contain two dots (..)."
        }
        return nil
    }

    private var selectedBranch: Branch? {
        branches.first { $0.name == selectedBase }
    }

    private var canCreate: Bool {
        !isCreating && !isLoadingBranches && !trimmedName.isEmpty && nameProblem == nil && selectedBranch?.sha != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("New branch name (for example feature/login)", text: $branchName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isCreating)
                    if let nameProblem {
                        Text(nameProblem)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Branch names cannot contain spaces or two dots (..) in a row.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("Branch name")
                }
                .appRowBackground()

                Section {
                    if isLoadingBranches && branches.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading branches…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Picker("Starting branch", selection: $selectedBase) {
                            ForEach(branches) { branch in
                                Text(branch.name == defaultBranch ? "\(branch.name) (default)" : branch.name)
                                    .tag(branch.name)
                            }
                        }
                        .pickerStyle(.navigationLink)
                        .disabled(isCreating)
                    }
                    if let branchesError {
                        ErrorBanner(message: branchesError)
                            .listRowBackground(Color.clear)
                        Button("Try loading branches again") {
                            Task { await loadBranches() }
                        }
                    }
                } header: {
                    Text("Starting branch")
                } footer: {
                    Text("The new branch starts at the latest commit on this branch.")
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
            .navigationTitle("New branch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isCreating {
                            ProgressView()
                        } else {
                            Text("Create")
                        }
                    }
                    .disabled(!canCreate)
                }
            }
            .interactiveDismissDisabled(isCreating)
            .task {
                if !didLoad {
                    didLoad = true
                    await loadBranches()
                }
            }
        }
    }

    @MainActor
    private func loadBranches() async {
        guard !isLoadingBranches else { return }
        guard let client = app.client else {
            branchesError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingBranches = true
        branchesError = nil
        defer { isLoadingBranches = false }
        do {
            let list = try await client.branches(owner: owner, repo: repoName)
            branches = list
            if !list.contains(where: { $0.name == selectedBase }) {
                selectedBase = list.first(where: { $0.name == defaultBranch })?.name
                    ?? list.first?.name
                    ?? defaultBranch
            }
        } catch is CancellationError {
        } catch {
            branchesError = error.localizedDescription
        }
    }

    @MainActor
    private func create() async {
        guard !isCreating else { return }
        let name = trimmedName
        guard !name.isEmpty else {
            errorMessage = "Add a branch name before creating it."
            return
        }
        if let nameProblem {
            errorMessage = nameProblem
            return
        }
        guard let base = selectedBranch, let sha = base.sha else {
            errorMessage = "Choose a starting branch to create the new branch from."
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            try await client.createBranch(owner: owner, repo: repoName, name: name, sha: sha)
            Haptics.success()
            onCreated(name)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Rename branch

/// Renames a branch with POST /repos/{owner}/{repo}/branches/{branch}/rename.
struct RenameBranchSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let branch: Branch
    let onRenamed: @MainActor (String) -> Void

    @State private var branchName: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        owner: String,
        repoName: String,
        branch: Branch,
        onRenamed: @escaping @MainActor (String) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.branch = branch
        self.onRenamed = onRenamed
        _branchName = State(initialValue: branch.name)
    }

    private var trimmedName: String {
        branchName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameProblem: String? {
        let name = trimmedName
        if name.isEmpty { return nil }
        if name.contains(" ") || name.contains("\t") {
            return "Branch names cannot contain spaces."
        }
        if name.contains("..") {
            return "Branch names cannot contain two dots (..)."
        }
        return nil
    }

    private var canSave: Bool {
        !isSaving && !trimmedName.isEmpty && nameProblem == nil && trimmedName != branch.name
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Current branch") {
                    Text(branch.name)
                        .font(.subheadline.monospaced())
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                .appRowBackground()

                Section {
                    TextField("New branch name", text: $branchName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isSaving)
                    if let nameProblem {
                        Text(nameProblem)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Branch names cannot contain spaces or two dots (..) in a row.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("New branch name")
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
            .navigationTitle("Rename branch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        let newName = trimmedName
        guard !newName.isEmpty else {
            errorMessage = "Add a new branch name before saving."
            return
        }
        if let nameProblem {
            errorMessage = nameProblem
            return
        }
        guard newName != branch.name else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await client.renameBranch(
                owner: owner,
                repo: repoName,
                branch: branch.name,
                newName: newName
            )
            Haptics.success()
            onRenamed(newName)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Labels

/// Lists repository labels 30 at a time and creates or deletes them.
struct RepoLabelsView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var labels: [RepoLabel] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var showNewLabel = false
    @State private var editingLabel: RepoLabel?
    @State private var pendingDelete: RepoLabel?
    @State private var deletingName: String?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Labels")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewLabel = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New label")
            }
        }
        .refreshable {
            await loadLabels(reset: true)
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadLabels(reset: true)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast)
            }
        }
        .sheet(isPresented: $showNewLabel) {
            NewLabelSheet(owner: repo.ownerLogin, repoName: repo.name) { label in
                labelCreated(label)
            }
            .environmentObject(app)
        }
        .sheet(item: $editingLabel) { label in
            EditLabelSheet(owner: repo.ownerLogin, repoName: repo.name, existing: label) { updated in
                labelEdited(updated)
            }
            .environmentObject(app)
        }
        .confirmationDialog(
            "Delete this label?",
            isPresented: deletePresented,
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { label in
            Button("Delete label", role: .destructive) {
                pendingDelete = nil
                Task { await deleteLabel(label) }
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: { label in
            Text("This deletes \(label.name) from \(repo.name). Issues that use it lose the label. This cannot be undone.")
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && labels.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading labels…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, labels.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadLabels(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if labels.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    "No labels yet",
                    systemImage: "tag",
                    description: Text("This repository has no labels. Tap plus to create one.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(labels) { label in
                LabelCard(
                    label: label,
                    isDeleting: deletingName == label.name,
                    onEdit: { editingLabel = label },
                    onDelete: { pendingDelete = label }
                )
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadLabels(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more labels…" : "Load more labels")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadLabels(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        guard !isLoading, !isLoadingMore else { return }
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                isLoading = false
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.labels(
                owner: repo.ownerLogin,
                repo: repo.name,
                page: requestedPage
            )
            if reset {
                labels = page.items
            } else {
                let existing = Set(labels.map(\.id))
                labels.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func labelCreated(_ label: RepoLabel) {
        labels.removeAll { $0.name.caseInsensitiveCompare(label.name) == .orderedSame }
        labels.append(label)
        labels.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        showToast("Created label \(label.name).")
    }

    @MainActor
    private func labelEdited(_ label: RepoLabel) {
        if let index = labels.firstIndex(where: { $0.id == label.id }) {
            labels[index] = label
        } else {
            labels.removeAll { $0.name.caseInsensitiveCompare(label.name) == .orderedSame }
            labels.append(label)
            labels.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        showToast("Updated label \(label.name).")
    }

    @MainActor
    private func deleteLabel(_ label: RepoLabel) async {
        guard deletingName == nil else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        deletingName = label.name
        errorMessage = nil
        defer { deletingName = nil }
        do {
            try await client.deleteLabel(
                owner: repo.ownerLogin,
                repo: repo.name,
                name: label.name
            )
            labels.removeAll { $0.id == label.id }
            Haptics.success()
            showToast("Deleted label \(label.name).")
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text {
                toast = nil
            }
        }
    }
}

struct LabelCard: View {
    let label: RepoLabel
    let isDeleting: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var colorHex: String {
        (label.color ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(Color(hex: colorHex, fallback: AppTheme.accent))
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(AppTheme.cardBorder, lineWidth: 1))
                        .accessibilityLabel("Color \(colorHex.isEmpty ? "unknown" : "#\(colorHex)")")
                    Text(label.name)
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.accent.opacity(0.20), in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1))
                        .foregroundStyle(AppTheme.accent)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                }

                if let description = label.description?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Button(action: onEdit) {
                        Label("Edit", systemImage: "pencil")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.accent)
                    .disabled(isDeleting)
                    .accessibilityLabel("Edit label \(label.name)")

                    Button(role: .destructive, action: onDelete) {
                        if isDeleting {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(AppTheme.danger)
                        } else {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(AppTheme.danger)
                    .disabled(isDeleting)
                    .accessibilityLabel("Delete label \(label.name)")
                }
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }
}

struct NewLabelSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let onCreated: @MainActor (RepoLabel) -> Void

    @State private var nameText = ""
    @State private var colorText = ""
    @State private var descriptionText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        nameText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedColor: String {
        var value = colorText.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        return value.lowercased()
    }

    private var colorProblem: String? {
        let raw = colorText.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return nil }
        let value = normalizedColor
        if value.count != 6 {
            return "Use exactly six hex characters, for example ff8800."
        }
        let allowed = CharacterSet(charactersIn: "0123456789abcdef")
        if value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Use only hex characters 0-9 and a-f."
        }
        return nil
    }

    private var canSave: Bool {
        !isSaving && !trimmedName.isEmpty && !normalizedColor.isEmpty && colorProblem == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Label name", text: $nameText)
                        .disabled(isSaving)
                }
                .appRowBackground()

                Section {
                    TextField("Color (six hex characters)", text: $colorText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isSaving)
                    if let colorProblem {
                        Text(colorProblem)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Six hex characters, for example ff8800.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("Color")
                }
                .appRowBackground()

                Section("Description") {
                    TextField("Description (optional)", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...5)
                        .disabled(isSaving)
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
            .navigationTitle("New label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        let name = trimmedName
        guard !name.isEmpty else {
            errorMessage = "Add a label name before saving."
            return
        }
        let color = normalizedColor
        guard !color.isEmpty else {
            errorMessage = "Add a six-character hex color before saving."
            return
        }
        if let problem = colorProblem {
            errorMessage = problem
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let label = try await client.createLabel(
                owner: owner,
                repo: repoName,
                name: name,
                color: color,
                description: descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            Haptics.success()
            onCreated(label)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Contributors

/// Lists repository contributors 30 at a time and opens their GitHub profiles.
struct ContributorsView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var contributors: [Contributor] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var safariItem: SafariItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Contributors")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadContributors(reset: true)
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadContributors(reset: true)
            }
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && contributors.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading contributors…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, contributors.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadContributors(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if contributors.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    "No contributors yet",
                    systemImage: "person.3",
                    description: Text("This repository has no contributors yet.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(contributors) { contributor in
                Button {
                    openProfile(contributor)
                } label: {
                    ContributorCard(contributor: contributor)
                }
                .buttonStyle(.plain)
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadContributors(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more contributors…" : "Load more contributors")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadContributors(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        guard !isLoading, !isLoadingMore else { return }
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                isLoading = false
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.contributors(
                owner: repo.ownerLogin,
                repo: repo.name,
                page: requestedPage
            )
            if reset {
                contributors = page.items
            } else {
                let existing = Set(contributors.map(\.id))
                contributors.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func openProfile(_ contributor: Contributor) {
        guard let url = contributor.profileURL else {
            errorMessage = "This contributor has no GitHub profile link."
            return
        }
        safariItem = SafariItem(url: url)
    }
}

struct ContributorCard: View {
    let contributor: Contributor

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 3) {
                    Text(contributor.displayName)
                        .font(.headline)
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(contributor.contributions) \(contributor.contributions == 1 ? "contribution" : "contributions")")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let avatarString = contributor.avatarURL, let url = URL(string: avatarString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    avatarPlaceholder
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
        } else {
            avatarPlaceholder
        }
    }

    private var avatarPlaceholder: some View {
        Image(systemName: "person.crop.circle.fill")
            .font(.title2)
            .foregroundStyle(AppTheme.accent)
            .frame(width: 44, height: 44)
            .background(AppTheme.accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
            )
    }
}


// MARK: - New pull request

/// Creates a pull request with POST /repos/{owner}/{repo}/pulls.
struct NewPullRequestSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let defaultBranch: String
    let onCreated: @MainActor () -> Void

    @State private var titleText = ""
    @State private var bodyText = ""
    @State private var draft = false
    @State private var branches: [Branch] = []
    @State private var selectedBase: String
    @State private var selectedHead: String
    @State private var isLoadingBranches = false
    @State private var branchesError: String?
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var didLoad = false

    init(
        owner: String,
        repoName: String,
        defaultBranch: String,
        onCreated: @escaping @MainActor () -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.defaultBranch = defaultBranch
        self.onCreated = onCreated
        _selectedBase = State(initialValue: defaultBranch)
        _selectedHead = State(initialValue: defaultBranch)
    }

    private var trimmedTitle: String {
        titleText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var headBaseProblem: String? {
        guard !branches.isEmpty else { return nil }
        if selectedHead == selectedBase {
            return "The head branch must be different from the base branch."
        }
        return nil
    }

    private var canCreate: Bool {
        !isCreating
            && !isLoadingBranches
            && !trimmedTitle.isEmpty
            && !selectedBase.isEmpty
            && !selectedHead.isEmpty
            && selectedHead != selectedBase
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Pull request title", text: $titleText)
                        .disabled(isCreating)
                }
                .appRowBackground()

                Section("Body") {
                    TextField("Describe the pull request (optional)", text: $bodyText, axis: .vertical)
                        .lineLimit(5...12)
                        .disabled(isCreating)
                }
                .appRowBackground()

                Section {
                    if isLoadingBranches && branches.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading branches…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else if branches.isEmpty {
                        Text("No branches available.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Base branch", selection: $selectedBase) {
                            ForEach(branches) { branch in
                                Text(branchTitle(branch)).tag(branch.name)
                            }
                        }
                        .pickerStyle(.navigationLink)
                        .disabled(isCreating)

                        Picker("Head branch", selection: $selectedHead) {
                            ForEach(branches) { branch in
                                Text(branchTitle(branch)).tag(branch.name)
                            }
                        }
                        .pickerStyle(.navigationLink)
                        .disabled(isCreating)
                    }
                    if let headBaseProblem {
                        Text(headBaseProblem)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let branchesError {
                        ErrorBanner(message: branchesError)
                            .listRowBackground(Color.clear)
                        Button("Try loading branches again") {
                            Task { await loadBranches() }
                        }
                    }
                } header: {
                    Text("Branches")
                } footer: {
                    Text("The pull request compares the head branch against the base branch.")
                }
                .appRowBackground()

                Section("Options") {
                    Toggle("Draft pull request", isOn: $draft)
                        .disabled(isCreating)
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
            .navigationTitle("New pull request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isCreating {
                            ProgressView()
                        } else {
                            Text("Create")
                        }
                    }
                    .disabled(!canCreate)
                }
            }
            .interactiveDismissDisabled(isCreating)
            .task {
                if !didLoad {
                    didLoad = true
                    await loadBranches()
                }
            }
        }
    }

    private func branchTitle(_ branch: Branch) -> String {
        branch.name == defaultBranch ? "\(branch.name) (default)" : branch.name
    }

    @MainActor
    private func loadBranches() async {
        guard !isLoadingBranches else { return }
        guard let client = app.client else {
            branchesError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingBranches = true
        branchesError = nil
        defer { isLoadingBranches = false }
        do {
            let list = try await client.branches(owner: owner, repo: repoName)
            branches = list
            if !list.contains(where: { $0.name == selectedBase }) {
                selectedBase = list.first(where: { $0.name == defaultBranch })?.name
                    ?? list.first?.name
                    ?? defaultBranch
            }
            if !list.contains(where: { $0.name == selectedHead }) || selectedHead == selectedBase {
                if let other = list.first(where: { $0.name != selectedBase }) {
                    selectedHead = other.name
                } else {
                    selectedHead = selectedBase
                }
            }
        } catch is CancellationError {
        } catch {
            branchesError = error.localizedDescription
        }
    }

    @MainActor
    private func create() async {
        guard !isCreating else { return }
        let title = trimmedTitle
        guard !title.isEmpty else {
            errorMessage = "Add a title for the pull request before creating it."
            return
        }
        guard selectedHead != selectedBase else {
            errorMessage = "Choose a head branch that is different from the base branch."
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            try await client.createPullRequest(
                owner: owner,
                repo: repoName,
                title: title,
                head: selectedHead,
                base: selectedBase,
                body: bodyText.trimmingCharacters(in: .whitespacesAndNewlines),
                draft: draft
            )
            Haptics.success()
            onCreated()
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Edit label

/// Updates a label with PATCH /repos/{owner}/{repo}/labels/{label_name}.
struct EditLabelSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let existing: RepoLabel
    let onSaved: @MainActor (RepoLabel) -> Void

    @State private var nameText: String
    @State private var colorText: String
    @State private var descriptionText: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        owner: String,
        repoName: String,
        existing: RepoLabel,
        onSaved: @escaping @MainActor (RepoLabel) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.existing = existing
        self.onSaved = onSaved
        _nameText = State(initialValue: existing.name)
        _colorText = State(initialValue: existing.color ?? "")
        _descriptionText = State(initialValue: existing.description ?? "")
    }

    private var trimmedName: String {
        nameText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedColor: String {
        var value = colorText.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        return value.lowercased()
    }

    private var colorProblem: String? {
        let raw = colorText.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return nil }
        let value = normalizedColor
        if value.count != 6 {
            return "Use exactly six hex characters, for example ff8800."
        }
        let allowed = CharacterSet(charactersIn: "0123456789abcdef")
        if value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Use only hex characters 0-9 and a-f."
        }
        return nil
    }

    private var canSave: Bool {
        !isSaving && !trimmedName.isEmpty && !normalizedColor.isEmpty && colorProblem == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Label name", text: $nameText)
                        .disabled(isSaving)
                }
                .appRowBackground()

                Section {
                    TextField("Color (six hex characters)", text: $colorText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isSaving)
                    if let colorProblem {
                        Text(colorProblem)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Six hex characters, for example ff8800.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("Color")
                }
                .appRowBackground()

                Section("Description") {
                    TextField("Description (optional)", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...5)
                        .disabled(isSaving)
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
            .navigationTitle("Edit label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        let name = trimmedName
        guard !name.isEmpty else {
            errorMessage = "Add a label name before saving."
            return
        }
        let color = normalizedColor
        guard !color.isEmpty else {
            errorMessage = "Add a six-character hex color before saving."
            return
        }
        if let problem = colorProblem {
            errorMessage = problem
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let updated = try await client.updateLabel(
                owner: owner,
                repo: repoName,
                name: existing.name,
                newName: name,
                color: color,
                description: descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            Haptics.success()
            onSaved(updated)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Edit release

/// Updates a release's title, notes, draft, and pre-release flags with PATCH /repos/{owner}/{repo}/releases/{id}.
struct EditReleaseSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let release: Release
    let onSaved: @MainActor (Release) -> Void

    @State private var titleText: String
    @State private var notesText: String
    @State private var isDraft: Bool
    @State private var isPrerelease: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        owner: String,
        repoName: String,
        release: Release,
        onSaved: @escaping @MainActor (Release) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.release = release
        self.onSaved = onSaved
        _titleText = State(initialValue: release.name ?? "")
        _notesText = State(initialValue: release.body ?? "")
        _isDraft = State(initialValue: release.draft)
        _isPrerelease = State(initialValue: release.prerelease)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tag") {
                    Text(release.tagName)
                        .font(.subheadline.monospaced())
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .appRowBackground()

                Section("Title") {
                    TextField("Release title (optional)", text: $titleText)
                        .disabled(isSaving)
                }
                .appRowBackground()

                Section("Release notes") {
                    TextField("Describe this release (optional)", text: $notesText, axis: .vertical)
                        .lineLimit(5...12)
                        .disabled(isSaving)
                }
                .appRowBackground()

                Section("Options") {
                    Toggle("Draft", isOn: $isDraft)
                        .disabled(isSaving)
                    Toggle("Pre-release", isOn: $isPrerelease)
                        .disabled(isSaving)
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
            .navigationTitle("Edit release")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let updated = try await client.updateRelease(
                owner: owner,
                repo: repoName,
                releaseID: release.id,
                name: titleText.trimmingCharacters(in: .whitespacesAndNewlines),
                body: notesText.trimmingCharacters(in: .whitespacesAndNewlines),
                draft: isDraft,
                prerelease: isPrerelease
            )
            Haptics.success()
            onSaved(updated)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Edit issue

/// Updates an issue's title and body with PATCH /repos/{owner}/{repo}/issues/{issue_number}.
struct EditIssueSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let issue: Issue
    let onSaved: @MainActor (Issue) -> Void

    @State private var titleText: String
    @State private var bodyText: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        owner: String,
        repoName: String,
        issue: Issue,
        onSaved: @escaping @MainActor (Issue) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.issue = issue
        self.onSaved = onSaved
        _titleText = State(initialValue: issue.title)
        _bodyText = State(initialValue: issue.body ?? "")
    }

    private var trimmedTitle: String {
        titleText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !isSaving && !trimmedTitle.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Issue title", text: $titleText)
                        .disabled(isSaving)
                }
                .appRowBackground()

                Section("Description") {
                    TextField("Describe the issue (optional)", text: $bodyText, axis: .vertical)
                        .lineLimit(6...14)
                        .disabled(isSaving)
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
            .navigationTitle("Edit issue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        let title = trimmedTitle
        guard !title.isEmpty else {
            errorMessage = "Add a title for the issue before saving."
            return
        }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let updated = try await client.updateIssue(
                owner: owner,
                repo: repoName,
                number: issue.number,
                title: title,
                body: bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            Haptics.success()
            onSaved(updated)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}


// MARK: - Issue labels

/// Lets the user choose which repository labels an issue has, with PATCH /repos/{owner}/{repo}/issues/{issue_number}.
struct IssueLabelsSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let owner: String
    let repoName: String
    let issue: Issue
    let onSaved: @MainActor (Issue) -> Void

    @State private var labels: [RepoLabel] = []
    @State private var selectedNames: Set<String>
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        owner: String,
        repoName: String,
        issue: Issue,
        onSaved: @escaping @MainActor (Issue) -> Void
    ) {
        self.owner = owner
        self.repoName = repoName
        self.issue = issue
        self.onSaved = onSaved
        _selectedNames = State(initialValue: Set(issue.labels.map(\.name)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(AppBackground())
            .navigationTitle("Issue labels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(isSaving || isLoading)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .task {
                if !hasLoaded && !isLoading {
                    await loadLabels(reset: true)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && labels.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading labels…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, labels.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadLabels(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if labels.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    "No labels",
                    systemImage: "tag",
                    description: Text("This repository has no labels to choose from.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(labels) { label in
                IssueLabelOptionRow(
                    label: label,
                    isSelected: selectedNames.contains(label.name)
                ) {
                    toggle(label.name)
                }
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadLabels(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more labels…" : "Load more labels")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func toggle(_ name: String) {
        if selectedNames.contains(name) {
            selectedNames.remove(name)
        } else {
            selectedNames.insert(name)
        }
    }

    @MainActor
    private func loadLabels(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        guard !isLoading, !isLoadingMore else { return }
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                isLoading = false
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.labels(
                owner: owner,
                repo: repoName,
                page: requestedPage
            )
            if reset {
                labels = page.items
            } else {
                let existing = Set(labels.map(\.id))
                labels.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let names = selectedNames.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            let updated = try await client.setIssueLabels(
                owner: owner,
                repo: repoName,
                number: issue.number,
                labels: names
            )
            Haptics.success()
            onSaved(updated)
            dismiss()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}

struct IssueLabelOptionRow: View {
    let label: RepoLabel
    let isSelected: Bool
    let onToggle: () -> Void

    private var colorHex: String {
        (label.color ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Button(action: onToggle) {
            Card {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Color(hex: colorHex, fallback: AppTheme.accent))
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(AppTheme.cardBorder, lineWidth: 1))
                    Text(label.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? AppTheme.success : AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label.name), \(isSelected ? "selected" : "not selected")")
    }
}


// MARK: - Repository activity

/// Lists recent repository events 30 at a time and opens their GitHub links when available.
struct RepoActivityView: View {
    @EnvironmentObject private var app: AppState
    let repo: Repo

    @State private var events: [RepoEvent] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var nextPage: Int?
    @State private var safariItem: SafariItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadEvents(reset: true)
        }
        .task {
            if !hasLoaded && !isLoading {
                await loadEvents(reset: true)
            }
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && events.isEmpty {
            Card {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Loading activity…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        } else if let errorMessage, events.isEmpty {
            Card {
                ErrorBanner(message: errorMessage)
                Button("Try again") {
                    Task { await loadEvents(reset: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if events.isEmpty && hasLoaded {
            Card {
                ContentUnavailableView(
                    "No activity yet",
                    systemImage: "waveform.path.ecg",
                    description: Text("This repository has no recent public activity.")
                )
            }
        } else {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            ForEach(events) { event in
                if event.linkURL != nil {
                    Button {
                        openEvent(event)
                    } label: {
                        ActivityEventCard(event: event)
                    }
                    .buttonStyle(.plain)
                } else {
                    ActivityEventCard(event: event)
                }
            }
            if nextPage != nil {
                Card {
                    Button {
                        Task { await loadEvents(reset: false) }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .tint(AppTheme.accent)
                            }
                            Text(isLoadingMore ? "Loading more activity…" : "Load more activity")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    @MainActor
    private func loadEvents(reset: Bool) async {
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            isLoading = false
            return
        }
        guard !isLoading, !isLoadingMore else { return }
        let requestedPage: Int
        if reset {
            isLoading = true
            requestedPage = 1
            errorMessage = nil
        } else {
            guard let next = nextPage else { return }
            isLoadingMore = true
            requestedPage = next
        }
        defer {
            if reset {
                isLoading = false
            } else {
                isLoadingMore = false
            }
        }
        do {
            let page = try await client.events(
                owner: repo.ownerLogin,
                repo: repo.name,
                page: requestedPage
            )
            if reset {
                events = page.items
            } else {
                let existing = Set(events.map(\.id))
                events.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            }
            nextPage = page.nextPage
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func openEvent(_ event: RepoEvent) {
        guard let url = event.linkURL else { return }
        safariItem = SafariItem(url: url)
    }
}

struct ActivityEventCard: View {
    let event: RepoEvent

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: event.iconName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 32, height: 32)
                    .background(AppTheme.accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(AppTheme.accent.opacity(0.45), lineWidth: 1)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(event.actorLogin) \(event.readableLabel)")
                        .font(.headline)
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text(Format.date(event.createdAt))
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
    }
}
