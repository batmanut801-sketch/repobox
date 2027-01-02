import SwiftUI

enum RepoVisibilityFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case publicOnly = "Public"
    case privateOnly = "Private"

    var id: String { rawValue }
}

enum RepoSortOrder: String, CaseIterable, Identifiable {
    case recentlyUpdated = "Recently updated"
    case name = "Name (A–Z)"

    var id: String { rawValue }
}

struct ReposView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab
    @State private var query = ""
    @State private var visibilityFilter: RepoVisibilityFilter = .all
    @State private var languageFilter: String?
    @State private var pinnedOnly = false
    @State private var sortOrder: RepoSortOrder = .recentlyUpdated

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFiltering: Bool {
        visibilityFilter != .all || languageFilter != nil || pinnedOnly || sortOrder != .recentlyUpdated || !trimmedQuery.isEmpty
    }

    /// Languages present in the loaded repositories, sorted by name.
    private var availableLanguages: [String] {
        let languages = app.repos.compactMap { repo -> String? in
            guard let language = repo.language?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !language.isEmpty else { return nil }
            return language
        }
        return Array(Set(languages)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var filteredRepos: [Repo] {
        let matches = app.repos.filter { repo in
            let matchesQuery = trimmedQuery.isEmpty
                || repo.name.localizedCaseInsensitiveContains(trimmedQuery)
                || repo.fullName.localizedCaseInsensitiveContains(trimmedQuery)
                || (repo.description ?? "").localizedCaseInsensitiveContains(trimmedQuery)
                || (repo.language ?? "").localizedCaseInsensitiveContains(trimmedQuery)
            let matchesVisibility: Bool
            switch visibilityFilter {
            case .all:
                matchesVisibility = true
            case .publicOnly:
                matchesVisibility = !repo.isPrivate
            case .privateOnly:
                matchesVisibility = repo.isPrivate
            }
            let matchesLanguage: Bool
            if let languageFilter {
                let repoLanguage = repo.language?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                matchesLanguage = repoLanguage.caseInsensitiveCompare(languageFilter) == .orderedSame
            } else {
                matchesLanguage = true
            }
            let matchesPinned = !pinnedOnly || app.pinnedRepoIDs.contains(repo.id)
            return matchesQuery && matchesVisibility && matchesLanguage && matchesPinned
        }
        switch sortOrder {
        case .recentlyUpdated:
            return matches.sorted { $0.sortDate > $1.sortDate }
        case .name:
            return matches.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    private var listHeader: String {
        let total = app.repos.count
        let shown = filteredRepos.count
        if shown == total {
            return "\(total) \(total == 1 ? "repository" : "repositories")"
        }
        return "\(shown) of \(total) repositories"
    }

    private var emptyFilterText: String {
        if !trimmedQuery.isEmpty {
            if pinnedOnly {
                return "No pinned repositories match “\(trimmedQuery)”."
            }
            if let languageFilter {
                return "No \(languageFilter) repositories match “\(trimmedQuery)”."
            }
            return "No repositories match “\(trimmedQuery)”."
        }
        if pinnedOnly {
            return "No pinned repositories."
        }
        if let languageFilter {
            return "No \(languageFilter) repositories."
        }
        switch visibilityFilter {
        case .all: return "No repositories."
        case .publicOnly: return "No public repositories."
        case .privateOnly: return "No private repositories."
        }
    }

    var body: some View {
        NavigationStack {
            content
                .background(AppBackground())
                .navigationTitle("Repositories")
                .toolbar {
                    if app.hasToken {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Section("Show") {
                                    ForEach(RepoVisibilityFilter.allCases) { option in
                                        Button {
                                            visibilityFilter = option
                                        } label: {
                                            if visibilityFilter == option {
                                                Label(option.rawValue, systemImage: "checkmark")
                                            } else {
                                                Text(option.rawValue)
                                            }
                                        }
                                    }
                                }
                                Section("Language") {
                                    Button {
                                        languageFilter = nil
                                    } label: {
                                        if languageFilter == nil {
                                            Label("All languages", systemImage: "checkmark")
                                        } else {
                                            Text("All languages")
                                        }
                                    }
                                    if availableLanguages.isEmpty {
                                        Text("No languages in loaded repositories")
                                    } else {
                                        ForEach(availableLanguages, id: \.self) { language in
                                            Button {
                                                languageFilter = language
                                            } label: {
                                                if languageFilter == language {
                                                    Label(language, systemImage: "checkmark")
                                                } else {
                                                    Text(language)
                                                }
                                            }
                                        }
                                    }
                                }
                                Section("Pinned") {
                                    Button {
                                        pinnedOnly.toggle()
                                    } label: {
                                        if pinnedOnly {
                                            Label("Pinned only", systemImage: "checkmark")
                                        } else {
                                            Text("Pinned only")
                                        }
                                    }
                                }
                                Section("Sort") {
                                    ForEach(RepoSortOrder.allCases) { option in
                                        Button {
                                            sortOrder = option
                                        } label: {
                                            if sortOrder == option {
                                                Label(option.rawValue, systemImage: "checkmark")
                                            } else {
                                                Text(option.rawValue)
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: isFiltering
                                      ? "line.3.horizontal.decrease.circle.fill"
                                      : "line.3.horizontal.decrease.circle")
                            }
                            .accessibilityLabel("Filter and sort repositories")
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                Task { await app.loadRepos() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .disabled(app.isLoadingRepos)
                            .accessibilityLabel("Refresh repositories")
                        }
                    }
                }
        }
        .overlay(alignment: .bottom) {
            if let notice = app.notice {
                ToastView(text: notice)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.notice)
        .task(id: app.activeTokenID) {
            if app.hasToken && !app.hasLoadedRepos {
                await app.loadRepos()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !app.hasToken {
            ContentUnavailableView {
                Label("Add your GitHub token", systemImage: "key.fill")
            } description: {
                Text("Open Tokens to add a GitHub token. RepoBox shows you which token you need.")
            } actions: {
                Button("Open Tokens") {
                    selectedTab = .tokens
                }
                .buttonStyle(.borderedProminent)
            }
        } else if app.repos.isEmpty && app.isLoadingRepos && !app.hasLoadedRepos {
            ProgressView("Loading repositories…")
                .tint(AppTheme.accent)
        } else if app.repos.isEmpty, let error = app.reposError, !app.hasLoadedRepos {
            ScrollView {
                VStack(spacing: 14) {
                    ErrorBanner(message: error)
                    Button("Try again") {
                        Task { await app.loadRepos() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        } else if app.repos.isEmpty && app.hasLoadedRepos {
            ContentUnavailableView(
                "No repositories",
                systemImage: "folder",
                description: Text("Create a repository in the Create tab.")
            )
        } else {
            List {
                if let error = app.reposError {
                    Section {
                        ErrorBanner(message: error)
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    if filteredRepos.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(emptyFilterText)
                                .foregroundStyle(AppTheme.textSecondary)
                            if isFiltering {
                                Button("Clear filters") {
                                    query = ""
                                    visibilityFilter = .all
                                    languageFilter = nil
                                    pinnedOnly = false
                                    sortOrder = .recentlyUpdated
                                }
                                .font(.footnote.weight(.semibold))
                                .tint(AppTheme.accent)
                            }
                        }
                        .listRowBackground(AppTheme.card)
                    } else {
                        ForEach(filteredRepos) { repo in
                            let isPinned = app.pinnedRepoIDs.contains(repo.id)
                            NavigationLink {
                                RepoDetailView(repo: repo)
                            } label: {
                                RepoRow(
                                    repo: repo,
                                    isUpdating: app.updatingRepoIDs.contains(repo.id),
                                    isPinned: isPinned
                                )
                            }
                            .listRowBackground(AppTheme.card)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    app.togglePinned(repo.id)
                                    Haptics.tap()
                                } label: {
                                    Label(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.fill" : "pin")
                                }
                                .tint(AppTheme.gold)
                            }
                        }
                    }
                } header: {
                    Text(listHeader)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .listRowSeparatorTint(AppTheme.separator)
            .searchable(text: $query, prompt: "Search repositories")
            .refreshable {
                await app.loadRepos()
            }
        }
    }
}

struct RepoRow: View {
    let repo: Repo
    let isUpdating: Bool
    let isPinned: Bool

    private var tint: Color {
        repo.isPrivate ? AppTheme.orange : AppTheme.accentSecondary
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            HStack(spacing: 8) {
                // Fixed-width slot: the spinner appears here without moving the icon or the text.
                ZStack {
                    if isUpdating {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(AppTheme.accent)
                            .accessibilityLabel("Updating \(repo.name)")
                    }
                }
                .frame(width: 16, height: 26)
                Image(systemName: repo.isPrivate ? "lock.fill" : "globe")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(tint.opacity(0.45), lineWidth: 1)
                    )
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(repo.name)
                        .font(.headline)
                        .foregroundStyle(AppTheme.text)
                        .lineLimit(1)
                    if isPinned {
                        Pill(text: "Pinned", color: AppTheme.gold)
                    }
                    Pill(text: repo.isPrivate ? "Private" : "Public", color: repo.isPrivate ? AppTheme.orange : AppTheme.teal)
                    if repo.isArchived {
                        Pill(text: "Archived", color: AppTheme.plum)
                    }
                }
                if let description = repo.description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let language = repo.language, !language.isEmpty {
            parts.append(language)
        }
        if repo.updatedAt != nil || repo.pushedAt != nil {
            parts.append("Updated \(Format.date(repo.sortDate))")
        }
        return parts.joined(separator: " · ")
    }
}
