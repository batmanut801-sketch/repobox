# RepoBox

A native SwiftUI app for iPhone (iOS 17+) that talks to the GitHub REST API with a personal access token. It helps you find build artifacts, change repository visibility, delete a repository, and create a repository with a build-ready starter.

- Bundle ID: `com.webrap.repobox`
- Display name: RepoBox
- Language: English
- Dependencies: none (SwiftUI, Foundation, Security, SafariServices)

## What it does

- **Repositories:** Lists your repositories in a searchable list with a Public/Private pill. Pull to refresh.
- **Releases and files:** For a repository, the Releases tab shows every release newest first (for example `ipa-9`) with its short label (release name), date, and each file (asset) with its name, size, and date. For each file you can:
  - **Open:** opens the download link in Safari.
  - **Save:** downloads the file with your token, then opens the Files picker so you can save it to Downloads or On My iPhone.
  - **Copy Link:** copies the download link.
- **Workflow runs (Actions):** The Actions tab shows recent workflow runs with status (Running, Queued, Success, Failed, and so on), branch, and date. For a finished run, tap **Show artifacts** to list its artifacts. You can save an artifact as a ZIP to the Files app or copy its API link.
- **Visibility switch:** Each repository has one **Private repository** switch. A clear warning says that making a repository public shows all its files, releases, and commit history to everyone. Every change needs confirmation. The app sends `PATCH /repos/{owner}/{repo}` with `private: true` or `false` and shows the GitHub API error message if it fails.
- **Delete repository:** At the bottom of the repository detail screen, **Delete this repository…** opens a confirmation sheet. It warns that the repository, its releases, files, and history go away and cannot be undone. The delete button stays disabled until you type the repository name. The app sends `DELETE /repos/{owner}/{repo}`. On success it removes the repository from the list and shows a short message; on failure it shows the GitHub API error (for example HTTP 403 when the token has no `delete_repo` scope, or HTTP 404).
- **Create repository:** A form for name, description, Public/Private (default Public), and a starter template. The app calls `POST /user/repos`, then commits each starter file with the contents API (`PUT /repos/{owner}/{repo}/contents/{path}`). Each starter includes a GitHub Actions workflow with `workflow_dispatch` and `push` on `main`, so it is runnable at once. The first push publishes release `ipa-1` when the build passes.
  - **Swift iOS app:** a small SwiftUI app with an Xcode project and a workflow that builds an unsigned arm64 IPA (`StarterApp-unsigned.ipa`) and publishes release `ipa-<run_number>`.
  - **Expo app:** a small Expo (React Native) app with an iOS workflow that runs `npx expo prebuild --platform ios`, builds an unsigned IPA (`ExpoStarter-unsigned.ipa`), and publishes release `ipa-<run_number>`.
- **Settings:** Paste and save the token (Keychain only), test it with `GET /user` to see the login name, and remove it. The screen explains the token scopes.

## GitHub token

Create a **classic** personal access token at <https://github.com/settings/tokens/new> with these scopes:

- `repo`: list private repositories, read releases and Actions, change visibility, create repositories.
- `workflow`: commit workflow files when creating a repository from a starter.
- `delete_repo`: delete repositories. Without it, deleting a repository fails with HTTP 403.

Fine-grained tokens may fail on some actions, such as creating repositories or changing visibility.

The token is stored in the iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, not synced) and is never written to files or logs. Repository data stays in memory only; nothing is cached on disk.

## Build and release

The workflow at `.github/workflows/build-ipa.yml` runs on push to `main` and on manual dispatch:

1. Runs `xcodebuild` for the `RepoBox` scheme in Release for generic iOS with code signing disabled. Version is `1.0.<run_number>` and build is `<run_number>`.
2. Copies `RepoBox.app` into `Payload/` and zips it as `RepoBox-unsigned.ipa`.
3. Uploads the artifact `RepoBox-unsigned-ipa`.
4. Publishes release tag `ipa-<run_number>` with the asset `RepoBox-unsigned.ipa`.

The IPA is unsigned and arm64. Sign it with your own certificate and provisioning profile before you install it.

## Limits

- The IPA is unsigned. You must sign it yourself.
- Release asset **Open** uses the browser download link in Safari. For a private repository, Safari needs its own GitHub login session. **Save** works for private repositories because the app sends the token.
- Workflow artifact **Copy Link** copies the API archive link (`https://api.github.com/.../artifacts/{id}/zip`). That link needs a token; use **Save ZIP** or **Open run on GitHub** in a browser instead.
- Draft releases are hidden. Lists show the most recent 30 releases and 20 workflow runs.
- Repository lists are limited to the first 100 repositories returned by GitHub.
- Changing visibility can be refused by GitHub (for example by plan limits or organization policy). The app shows the exact API message.
- Deleting a repository needs the `delete_repo` scope on a classic token and admin rights on the repository. If the token lacks the scope or rights, GitHub replies 403 (or 404 for a private repository the token cannot see) and the app shows that message.
- The Expo starter is heavier: the first workflow run downloads npm packages and CocoaPods, and it takes longer than the Swift starter.
- There is no background refresh or push notification. Data loads when you open a screen or pull to refresh.

## Support

I'm here helping the community and would appreciate your help. Venmo me at <https://venmo.com/u/Frank-Contreras-80>
