import SwiftUI

struct CreatedRepo: Identifiable {
    let id = UUID()
    let repo: Repo
    let templateTitle: String
}

enum RepoTemplateChoice: Hashable {
    case starter(StarterTemplate)
    case blank

    static var all: [RepoTemplateChoice] {
        StarterTemplate.allCases.map { .starter($0) } + [.blank]
    }

    var title: String {
        switch self {
        case .starter(let starter): return starter.title
        case .blank: return "Blank template"
        }
    }

    var shortName: String {
        switch self {
        case .starter(let starter): return starter.shortName
        case .blank: return "Blank template"
        }
    }

    var systemImage: String {
        switch self {
        case .starter(let starter): return starter.systemImage
        case .blank: return "doc.text"
        }
    }

    var details: String {
        switch self {
        case .starter(let starter):
            return starter.details
        case .blank:
            return "Adds only a blank workflow (.github/workflows/blank.yml) and a blank-template.txt file in the subfolder you choose. Use it to set up where your files go."
        }
    }
}

struct CreateRepoView: View {
    @EnvironmentObject private var app: AppState
    @Binding var selectedTab: AppTab
    @Environment(\.openURL) private var openURL

    @State private var name = ""
    @State private var details = ""
    @State private var isPrivate = false
    @State private var template: RepoTemplateChoice = .starter(.swiftUI)
    @State private var subfolder = ""
    @State private var isCreating = false
    @State private var progressText: String?
    @State private var errorMessage: String?
    @State private var created: CreatedRepo?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// GitHub repository names may use letters, numbers, hyphens, underscores, and periods.
    private var nameIssue: String? {
        let value = trimmedName
        if value.isEmpty { return nil }
        if value.count > 100 { return "Use 100 characters or fewer." }
        if value == "." || value == ".." { return "Choose a name other than . or .." }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        if value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Use only letters, numbers, hyphens (-), underscores (_), and periods (.)."
        }
        return nil
    }

    private var canCreate: Bool {
        !isCreating && !trimmedName.isEmpty && nameIssue == nil && app.hasToken
    }

    /// Optional subfolder for the files. Keeps only safe path parts.
    private var cleanSubfolder: String {
        subfolder
            .split(separator: "/")
            .map { part in
                part.trimmingCharacters(in: .whitespacesAndNewlines)
                    .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." || $0 == " " }
            }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
            .joined(separator: "/")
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
                    if let nameIssue {
                        Text(nameIssue)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
                        ForEach(RepoTemplateChoice.all, id: \.self) { item in
                            Label(item.title, systemImage: item.systemImage).tag(item)
                        }
                    }
                    Text(template.details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .appRowBackground()

                Section("Subfolder") {
                    TextField("Subfolder (optional, for example MyApp)", text: $subfolder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Files go in this subfolder so you know where to upload them. Leave empty to put files at the top of the repository. The workflow file always goes in .github/workflows so GitHub Actions runs it.")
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
                    .disabled(!canCreate)

                    if let progressText {
                        Text(progressText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("RepoBox creates the repository and commits the selected files. The Swift and Expo starters add a workflow that builds an unsigned IPA and publishes release 1.0.<run_number> when it passes.")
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
                Text("\(info.repo.fullName) is ready with the \(info.templateTitle) starter. Open the repository or the Actions tab to see the files.")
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
        let folder = cleanSubfolder
        isCreating = true
        errorMessage = nil
        progressText = "Creating repository…"

        Task {
            defer {
                isCreating = false
                progressText = nil
            }
            var createdRepo: Repo?
            var currentPath = ""
            do {
                let repo = try await client.createRepository(
                    name: cleanName,
                    details: cleanDetails.isEmpty ? nil : cleanDetails,
                    isPrivate: isPrivate
                )
                createdRepo = repo
                app.upsert(repo: repo)

                let files = templateFiles(for: chosenTemplate, folder: folder)
                for (index, file) in files.enumerated() {
                    currentPath = file.path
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

                Haptics.success()
                name = ""
                details = ""
                subfolder = ""
                created = CreatedRepo(repo: repo, templateTitle: chosenTemplate.title)
            } catch {
                Haptics.error()
                if let repo = createdRepo {
                    errorMessage = "\(repo.fullName) was created, but RepoBox could not add \(currentPath): \(error.localizedDescription) Open the repository on GitHub to see which files were added."
                } else {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// Builds the file list for the chosen template and subfolder.
    /// Starter files go in the subfolder when one is set. The workflow stays in .github/workflows
    /// at the top of the repository, with its paths updated to the subfolder.
    private func templateFiles(for choice: RepoTemplateChoice, folder: String) -> [TemplateFile] {
        let prefix = folder.isEmpty ? "" : folder + "/"
        switch choice {
        case .blank:
            let whereText = folder.isEmpty ? "the repository" : "the folder \(folder)"
            return [
                TemplateFile(path: ".github/workflows/blank.yml", content: """
                name: Blank workflow

                on:
                  workflow_dispatch:

                jobs:
                  blank:
                    runs-on: ubuntu-latest
                    steps:
                      - uses: actions/checkout@v4
                      - name: Blank step
                        run: echo "Upload your files in \(whereText). Edit this workflow to add your build steps."
                """),
                TemplateFile(path: prefix + "blank-template.txt", content: """
                Upload your files in this folder.
                Delete this file when you are done.
                """)
            ]
        case .starter(let starter):
            return starter.files.map { file in
                guard !folder.isEmpty else { return file }
                if file.path.hasPrefix(".github/") {
                    return TemplateFile(path: file.path, content: adjustedWorkflow(file.content, starter: starter, prefix: prefix))
                }
                var content = file.content
                switch starter {
                case .swiftUI:
                    content = content.replacingOccurrences(of: "`StarterApp/", with: "`\(prefix)StarterApp/")
                case .expo:
                    content = content
                        .replacingOccurrences(of: "`App.tsx`", with: "`\(prefix)App.tsx`")
                        .replacingOccurrences(of: "`app.json`", with: "`\(prefix)app.json`")
                        .replacingOccurrences(of: "`package.json`", with: "`\(prefix)package.json`")
                }
                return TemplateFile(path: prefix + file.path, content: content)
            }
        }
    }

    private func adjustedWorkflow(_ content: String, starter: StarterTemplate, prefix: String) -> String {
        var text = content
        switch starter {
        case .swiftUI:
            text = text.replacingOccurrences(of: "working-directory: StarterApp", with: "working-directory: \(prefix)StarterApp")
            text = text.replacingOccurrences(of: "APP=\"StarterApp/build/", with: "APP=\"\(prefix)StarterApp/build/")
        case .expo:
            text = text.replacingOccurrences(of: "working-directory: ios", with: "working-directory: \(prefix)ios")
            text = text.replacingOccurrences(of: "APP=\"ios/build/", with: "APP=\"\(prefix)ios/build/")
        }
        return text
    }
}
