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

    @State private var runs: [WorkflowRun] = []
    @State private var isLoadingRuns = false
    @State private var runsError: String?
    @State private var hasLoadedRuns = false

    @State private var pendingPrivate: Bool?
    @State private var visibilityBusy = false
    @State private var visibilityError: String?
    @State private var actionError: String?

    @State private var showDeleteSheet = false

    @State private var pendingRunDelete: PendingRunDelete?
    @State private var deletingRunID: Int?
    @State private var isBulkDeleting = false
    @State private var bulkDeleteProgress: String?

    @State private var safariItem: SafariItem?
    @State private var exportItem: ExportItem?
    @State private var busyReleaseAssetID: Int?
    @State private var toast: String?

    enum DetailTab: String, CaseIterable, Identifiable {
        case releases = "Releases"
        case actions = "Actions"
        var id: String { rawValue }
    }

    private enum PendingRunDelete {
        case single(WorkflowRun)
        case all([WorkflowRun])
    }

    init(repo: Repo) {
        _repo = State(initialValue: repo)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerCard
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
                }

                dangerZoneCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(AppBackground())
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if tab == .releases {
                await loadReleases()
            } else {
                await loadRuns()
            }
        }
        .task {
            if !hasLoadedReleases {
                await loadReleases()
            }
        }
        .onChange(of: tab) { _, newValue in
            guard newValue == .actions, !hasLoadedRuns, !isLoadingRuns else { return }
            Task { await loadRuns() }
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
        .sheet(item: $exportItem) { item in
            DocumentExporter(urls: item.urls) {
                exportItem = nil
            }
            .ignoresSafeArea()
        }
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
        .alert("Could not finish", isPresented: alertPresented) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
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
                Pill(text: repo.isPrivate ? "Private" : "Public", color: repo.isPrivate ? AppTheme.orange : AppTheme.teal)
            }

            HStack(spacing: 14) {
                Label(repo.defaultBranch, systemImage: "arrow.triangle.branch")
                if let updated = repo.pushedAt ?? repo.updatedAt {
                    Label(Format.date(updated), systemImage: "clock")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let url = URL(string: repo.htmlURL) {
                Link(destination: url) {
                    Label("Open on GitHub", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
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
            ForEach(releases) { release in
                ReleaseCard(
                    release: release,
                    busyAssetID: busyReleaseAssetID,
                    onOpen: { asset in openInSafari(asset.browserDownloadURL) },
                    onSave: { asset in saveReleaseAsset(asset) },
                    onCopy: { asset in copyLink(asset.browserDownloadURL, note: "Download link copied.") }
                )
            }
        }
    }

    // MARK: - Workflow runs

    @ViewBuilder
    private var actionsSection: some View {
        if isLoadingRuns && runs.isEmpty {
            loadingCard("Loading workflow runs…")
        } else if let error = runsError, runs.isEmpty {
            errorCard(error) {
                Task { await loadRuns() }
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
            if !deletableRuns.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Clean up failed and cancelled runs", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))
                        Text("Only failed and cancelled runs can be deleted. Running, queued, and successful runs stay.")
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
            ForEach(runs) { run in
                let deleteAction: (() -> Void)? = run.canDelete ? { pendingRunDelete = .single(run) } : nil
                RunCard(
                    owner: repo.ownerLogin,
                    repoName: repo.name,
                    run: run,
                    isDeleting: deletingRunID == run.id || (isBulkDeleting && run.canDelete),
                    onDelete: deleteAction
                )
            }
        }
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
            if tab == .releases {
                await loadReleases()
            } else {
                await loadRuns()
            }
        } catch {
            visibilityError = error.localizedDescription
        }
    }

    @MainActor
    private func loadReleases() async {
        guard let client = app.client else {
            releasesError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingReleases = true
        releasesError = nil
        defer { isLoadingReleases = false }
        do {
            let list = try await client.releases(owner: repo.ownerLogin, repo: repo.name)
            releases = list
                .filter { !$0.draft }
                .sorted { $0.displayDate > $1.displayDate }
            hasLoadedReleases = true
        } catch is CancellationError {
        } catch {
            releasesError = error.localizedDescription
        }
    }

    @MainActor
    private func loadRuns() async {
        guard let client = app.client else {
            runsError = GitHubError.noToken.errorDescription
            return
        }
        isLoadingRuns = true
        runsError = nil
        defer { isLoadingRuns = false }
        do {
            let list = try await client.workflowRuns(owner: repo.ownerLogin, repo: repo.name)
            runs = list.sorted { $0.createdAt > $1.createdAt }
            hasLoadedRuns = true
        } catch is CancellationError {
        } catch {
            runsError = error.localizedDescription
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
            showToast("Deleted run #\(run.runNumber).")
        } catch {
            actionError = error.localizedDescription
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
            showToast(deleted == 1 ? "Deleted 1 run." : "Deleted \(deleted) runs.")
        } else {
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
    let onOpen: (ReleaseAsset) -> Void
    let onSave: (ReleaseAsset) -> Void
    let onCopy: (ReleaseAsset) -> Void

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
                    if release.prerelease {
                        Text("Pre-release")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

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
                    Text("\(Format.bytes(asset.size)) · \(Format.date(asset.displayDate))")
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
}

// MARK: - Workflow run card

struct RunCard: View {
    @EnvironmentObject private var app: AppState
    let owner: String
    let repoName: String
    let run: WorkflowRun
    let isDeleting: Bool
    let onDelete: (() -> Void)?

    @State private var expanded = false
    @State private var showJobs = false
    @State private var artifacts: [Artifact] = []
    @State private var didLoad = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var busyArtifactID: Int?
    @State private var copiedArtifactID: Int?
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
                } else {
                    Text("Artifacts appear here when this run finishes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                    .disabled(isDeleting)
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
