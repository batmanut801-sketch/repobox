import SwiftUI

struct CreatedRepo: Identifiable {
    let id = UUID()
    let repo: Repo
    let templateTitle: String
}

struct CreateRepoView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab
    @Environment(\.openURL) private var openURL

    @State private var name = ""
    @State private var details = ""
    @State private var isPrivate = false
    @State private var template: StarterTemplate = .swiftUI
    @State private var isCreating = false
    @State private var progressText: String?
    @State private var errorMessage: String?
    @State private var created: CreatedRepo?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var createdPresented: Binding<Bool> {
        Binding(
            get: { created != nil },
            set: { if !$0 { created = nil } }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if !app.hasToken {
                    Section {
                        Label("Add a GitHub token in Tokens before you create a repository.", systemImage: "key.fill")
                            .foregroundStyle(AppTheme.warning)
                        Button("Open Tokens") {
                            selectedTab = .tokens
                        }
                    }
                    .appRowBackground()
                }

                Section("Repository") {
                    TextField("Name (for example my-ios-app)", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Description (optional)", text: $details, axis: .vertical)
                        .lineLimit(2...4)
                }
                .appRowBackground()

                Section("Visibility") {
                    Picker("Visibility", selection: $isPrivate) {
                        Text("Public").tag(false)
                        Text("Private").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if isPrivate {
                        Label("Private: only you and invited collaborators can see it. On the Free plan, private repositories use your included Actions minutes, and macOS minutes cost more than Linux minutes.", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Public: anyone can see the code. macOS build minutes are free for public repositories on the Free plan.", systemImage: "globe")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .appRowBackground()

                Section("Starter template") {
                    Picker("Template", selection: $template) {
                        ForEach(StarterTemplate.allCases) { item in
                            Label(item.title, systemImage: item.systemImage).tag(item)
                        }
                    }
                    Text(template.details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .appRowBackground()

                Section {
                    Button {
                        createRepository()
                    } label: {
                        HStack(spacing: 8) {
                            if isCreating {
                                ProgressView()
                                Text("Creating…")
                            } else {
                                Label("Create repository", systemImage: "plus.circle.fill")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isCreating || trimmedName.isEmpty || !app.hasToken)

                    if let progressText {
                        Text(progressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("RepoBox creates the repository, commits the starter files, and adds a workflow that builds an unsigned IPA and publishes release 1.0.<run_number> when it passes.")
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
            .navigationTitle("Create repository")
            .alert("Repository created", isPresented: createdPresented, presenting: created) { info in
                Button("Open Actions") {
                    if let url = URL(string: "\(info.repo.htmlURL)/actions") {
                        openURL(url)
                    }
                }
                Button("Open Repository") {
                    if let url = URL(string: info.repo.htmlURL) {
                        openURL(url)
                    }
                }
                Button("OK", role: .cancel) {}
            } message: { info in
                Text("\(info.repo.fullName) is ready with the \(info.templateTitle) starter. The build workflow starts on push and publishes release 1.0.<run_number> when it passes. Open the Actions tab to watch it.")
            }
        }
    }

    @MainActor
    private func createRepository() {
        guard !isCreating else { return }
        let cleanName = trimmedName
        guard !cleanName.isEmpty else { return }
        guard let client = app.client else {
            errorMessage = GitHubError.noToken.errorDescription
            return
        }
        let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenTemplate = template
        isCreating = true
        errorMessage = nil
        progressText = "Creating repository…"

        Task {
            defer {
                isCreating = false
                progressText = nil
            }
            do {
                let repo = try await client.createRepository(
                    name: cleanName,
                    details: cleanDetails.isEmpty ? nil : cleanDetails,
                    isPrivate: isPrivate
                )
                app.upsert(repo: repo)

                let files = chosenTemplate.files
                for (index, file) in files.enumerated() {
                    progressText = "Committing file \(index + 1) of \(files.count): \(file.path)"
                    try await client.putFile(
                        owner: repo.ownerLogin,
                        repo: repo.name,
                        path: file.path,
                        content: file.content,
                        message: "Add \(chosenTemplate.shortName): \(file.path)",
                        branch: index == 0 ? nil : repo.defaultBranch
                    )
                }

                name = ""
                details = ""
                created = CreatedRepo(repo: repo, templateTitle: chosenTemplate.title)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
