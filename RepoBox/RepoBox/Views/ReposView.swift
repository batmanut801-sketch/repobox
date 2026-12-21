import SwiftUI

struct ReposView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab
    @State private var query = ""

    private var filteredRepos: [Repo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return app.repos }
        return app.repos.filter { repo in
            repo.name.localizedCaseInsensitiveContains(trimmed)
                || repo.fullName.localizedCaseInsensitiveContains(trimmed)
                || (repo.description ?? "").localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            content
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
        .task {
            if app.hasToken && !app.hasLoadedRepos {
                await app.loadRepos()
            }
        }
        .onChange(of: app.hasToken) { _, hasToken in
            if hasToken && !app.hasLoadedRepos {
                Task { await app.loadRepos() }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !app.hasToken {
            ContentUnavailableView {
                Label("Add your GitHub token", systemImage: "key.fill")
            } description: {
                Text("Open Settings and paste a classic token with the repo and workflow scopes.")
            } actions: {
                Button("Open Settings") {
                    selectedTab = .settings
                }
                .buttonStyle(.borderedProminent)
            }
        } else if app.repos.isEmpty && app.isLoadingRepos && !app.hasLoadedRepos {
            ProgressView("Loading repositories…")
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
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredRepos) { repo in
                        NavigationLink {
                            RepoDetailView(repo: repo)
                        } label: {
                            RepoRow(repo: repo)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: "Search repositories")
            .refreshable {
                await app.loadRepos()
            }
        }
    }
}

struct RepoRow: View {
    let repo: Repo

    private var tint: Color {
        repo.isPrivate ? AppTheme.warning : AppTheme.accent
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: repo.isPrivate ? "lock.fill" : "globe")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(repo.name)
                        .font(.headline)
                        .lineLimit(1)
                    Pill(text: repo.isPrivate ? "Private" : "Public", color: repo.isPrivate ? .orange : .green)
                }
                if let description = repo.description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
        if let updated = repo.updatedAt ?? repo.pushedAt {
            parts.append("Updated \(Format.date(updated))")
        }
        return parts.joined(separator: " · ")
    }
}
