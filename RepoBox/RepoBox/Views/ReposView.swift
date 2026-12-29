import SwiftUI

struct ReposView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab
    @State private var query = ""

    private var filteredRepos: [Repo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = trimmed.isEmpty
            ? app.repos
            : app.repos.filter { repo in
                repo.name.localizedCaseInsensitiveContains(trimmed)
                    || repo.fullName.localizedCaseInsensitiveContains(trimmed)
                    || (repo.description ?? "").localizedCaseInsensitiveContains(trimmed)
            }
        return list.sorted { $0.sortDate > $1.sortDate }
    }

    var body: some View {
        NavigationStack {
            content
                .background(AppBackground())
                .navigationTitle("Repositories")
                .toolbar {
                    if app.hasToken {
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
                if filteredRepos.isEmpty {
                    Text("No repositories match “\(query)” .")
                        .foregroundStyle(AppTheme.textSecondary)
                        .listRowBackground(AppTheme.card)
                } else {
                    ForEach(filteredRepos) { repo in
                        NavigationLink {
                            RepoDetailView(repo: repo)
                        } label: {
                            RepoRow(repo: repo, isUpdating: app.updatingRepoIDs.contains(repo.id))
                        }
                        .listRowBackground(AppTheme.card)
                    }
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
                    Pill(text: repo.isPrivate ? "Private" : "Public", color: repo.isPrivate ? AppTheme.orange : AppTheme.teal)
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
