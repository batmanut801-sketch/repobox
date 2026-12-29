# RepoBox

A native SwiftUI app for iPhone (iOS 17+) that talks to the GitHub REST API with a personal access token. It helps you find build artifacts, change repository visibility, delete a repository, create a repository with a build-ready starter, and manage the GitHub tokens it uses.

- Bundle ID: `com.webrap.repobox`
- Display name: RepoBox
- Language: English
- Dependencies: none (SwiftUI, Foundation, Security, SafariServices)

## What it does

- **Look:** a near-black charcoal background with a very faint warm tint and bright warm-white text. Related warm and jewel tones are used for accents: deeper copper for buttons and spinners, deeper jade for public items and success, deeper amber for private items, rose for warnings and cancelled runs, plum and gold for Settings sections. It follows the phone light or dark mode, with soft warm off-white colors in light mode.
- **Repositories:** Lists your repositories in a searchable list with a Public/Private pill. Pull to refresh.
- **Releases and files:** For a repository, the Releases tab shows every release newest first (for example `1.0.19`) with its short label (release name), date, and each file (asset) with its name, size, and date. For each file you can:
  - **Open:** opens the download link in Safari.
  - **Save:** downloads the file with your token, then opens the Files picker so you can save it to Downloads or On My iPhone.
  - **Copy Link:** copies the download link.
- **Workflow runs (Actions):** The Actions tab shows recent workflow runs with status (Running, Queued, Success, Failed, and so on), branch, and date. Tap **Show jobs and steps** on a run to see each job and its steps, with a green check or red cross for the status and the time each step took (for example `1m 18s`, `45s`, `2s`). Pull down to refresh a run that is still going. For a finished run, tap **Show artifacts** to list its artifacts. You can save an artifact as a ZIP to the Files app or copy its API link. Failed and cancelled runs show **Delete this run…** with a confirmation. A **Delete failed/cancelled runs…** button deletes all failed and cancelled runs for the repository after a confirmation. The app sends `DELETE /repos/{owner}/{repo}/actions/runs/{run_id}` for each run. Runs that are running, queued, or successful never show a delete option.
- **Visibility switch:** Each repository has one **Private repository** switch. A clear warning says that making a repository public shows all its files, releases, and commit history to everyone. Every change needs confirmation. The app sends `PATCH /repos/{owner}/{repo}` with `private: true` or `false` and shows the GitHub API error message if it fails.
- **Delete repository:** At the bottom of the repository detail screen, **Delete this repository…** opens a confirmation sheet. It warns that the repository, its releases, files, and history go away and cannot be undone. The delete button stays disabled until you type the repository name. The app sends `DELETE /repos/{owner}/{repo}`. On success it removes the repository from the list and shows a short message; on failure it shows the GitHub API error (for example HTTP 403 when the token has no `delete_repo` scope, or HTTP 404).
- **Create repository:** A form for name, description, Public/Private (default Public), an optional subfolder, and a starter template. The app calls `POST /user/repos`, then commits each file with the contents API (`PUT /repos/{owner}/{repo}/contents/{path}`). If you set a subfolder, the files go in that folder so you know where to upload them. The workflow file always goes in `.github/workflows` at the top of the repository, with its paths set to the subfolder. The Swift and Expo starters include a GitHub Actions workflow with `workflow_dispatch` and `push` on `main`, so it is runnable at once. The first push publishes release `1.0.1` when the build passes.
  - **Swift iOS app:** a small SwiftUI app with an Xcode project and a workflow that builds an unsigned arm64 IPA (`StarterApp-unsigned.ipa`) and publishes release `1.0.<run_number>`.
  - **Expo app:** a small Expo (React Native) app with an iOS workflow that runs `npx expo prebuild --platform ios`, builds an unsigned IPA (`ExpoStarter-unsigned.ipa`), and publishes release `1.0.<run_number>`.
  - **Blank template:** adds only a blank workflow (`.github/workflows/blank.yml`) that you can edit and a `blank-template.txt` file in the subfolder you choose. It shows where to upload your files and does not build an app.
- **Tokens:** The Tokens tab lists the GitHub tokens saved in RepoBox. For each token it shows the name, the type (Classic, Fine-grained, or App/OAuth token), the scopes or permissions, the date you added it, the expiry date, and a plain-English list of what it can and cannot do (for example `repo: read and push code, private repos`, `delete_repo: delete repositories`, `workflow: edit GitHub Actions files`, `read:user: read your profile`). Tap a token to switch the active token, rename it, refresh its details from GitHub, or remove it from the app. RepoBox uses the active token for every action.
- **Add a token:** The Add token sheet asks which job you need the token for and explains the scopes in plain words:
  - **All RepoBox jobs (recommended):** `repo`, `workflow`, `delete_repo`.
  - **Push code and create repositories:** `repo`, `workflow`.
  - **Make a repository public or private:** `repo`.
  - **Delete repositories:** `repo`, `delete_repo`.
  - **Read releases and repositories only:** `repo` for a classic token (read-only needs a fine-grained token).
  - **Edit GitHub Actions workflow files:** `repo`, `workflow`.
  It then opens the GitHub token page with the note, the scopes, and a 90-day expiry filled in. After you create the token on GitHub, paste it into RepoBox. RepoBox checks it with GitHub before it saves it. A fine-grained token link is also offered for each job, with a note that GitHub may refuse some actions with fine-grained tokens.
- **Settings:** Shows the active token, opens the Tokens tab, explains privacy, and shows the support note.

## What GitHub allows (and what it does not)

RepoBox is honest about the GitHub API limits:

- **No token list:** GitHub does not let an app list the tokens on your account. The Tokens screen shows only the tokens you saved in RepoBox. To see every token, open <https://github.com/settings/tokens>.
- **No token creation by API:** GitHub does not let an app create a classic personal access token. RepoBox opens the GitHub token page with the right values filled in, and you create the token and paste it into the app.
- **Creation date:** GitHub does not send the creation date of a token to apps. RepoBox shows the date you added the token instead, and states that the GitHub creation date is not available.
- **Expiry date:** GitHub sends the expiry date in the `github-authentication-token-expiration` reply header when a token has an expiry. RepoBox reads it when you refresh the token. If the header is missing, the token has no expiry set (or GitHub could not be reached).
- **Classic scopes:** GitHub sends the classic scopes in the `X-OAuth-Scopes` reply header. RepoBox reads them and explains each scope in plain words.
- **Fine-grained permissions:** GitHub does not report fine-grained token permissions to apps. RepoBox shows that the permissions are not readable and lists what RepoBox needs (Contents, Actions, Administration, Workflows), so you can check the token on GitHub.
- **Changed scopes:** If you change a token's scopes on GitHub, tap **Refresh from GitHub** in the token details to read the new scopes.
- **Remove from app is not revoke:** Removing a token from RepoBox deletes it from the Keychain on this phone. It does not revoke the token on GitHub. Revoke it at <https://github.com/settings/tokens> if you no longer need it.

## GitHub tokens and storage

For all RepoBox jobs, create a **classic** personal access token at <https://github.com/settings/tokens/new> with these scopes:

- `repo`: list private repositories, read releases and Actions, change visibility, create repositories, push starter files.
- `workflow`: commit workflow files when creating a repository from a starter or editing workflows.
- `delete_repo`: delete repositories. Without it, deleting a repository fails with HTTP 403.

Fine-grained tokens may fail on some actions, such as creating repositories, and they work only on the repositories you select. See the **Limits** section.

Each saved token is stored in the iOS Keychain as its own item (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, not synced). Token names, the active token id, and token details (login, scopes, expiry, dates) are saved on this phone in UserDefaults; those values are not secret. Tokens are never written to files or logs and are never shown again after you save them. Repository data stays in memory only; nothing is cached on disk. Tokens pasted into the Add token sheet are checked with `GET /user` before they are saved.

## Build and release

The workflow at `.github/workflows/build-ipa.yml` runs on push to `main` and on manual dispatch:

1. Runs `xcodebuild` for the `RepoBox` scheme in Release for generic iOS with code signing disabled. Version is `1.0.<run_number>` and build is `<run_number>`.
2. Copies `RepoBox.app` into `Payload/` and zips it as `RepoBox-unsigned.ipa`.
3. Uploads the artifact `RepoBox-unsigned-ipa`.
4. Publishes release tag `1.0.<run_number>` with the asset `RepoBox-unsigned.ipa`.

The IPA is unsigned and arm64. Sign it with your own certificate and provisioning profile before you install it.

## Limits

- The IPA is unsigned. You must sign it yourself.
- Release asset **Open** uses the browser download link in Safari. For a private repository, Safari needs its own GitHub login session. **Save** works for private repositories because the app sends the token.
- Workflow artifact **Copy Link** copies the API archive link (`https://api.github.com/.../artifacts/{id}/zip`). That link needs a token; use **Save ZIP** or **Open run on GitHub** in a browser instead.
- Draft releases are hidden. Lists show the most recent 30 releases and 20 workflow runs. A run shows up to 100 jobs, and a job shows the steps GitHub reports for it. GitHub does not give a separate log for each step in the API; use **Open job on GitHub** for full logs.
- Repository lists are limited to the first 100 repositories returned by GitHub.
- Changing visibility can be refused by GitHub (for example by plan limits or organization policy). The app shows the exact API message.
- Deleting a repository needs the `delete_repo` scope on a classic token and admin rights on the repository. If the token lacks the scope or rights, GitHub replies 403 (or 404 for a private repository the token cannot see) and the app shows that message.
- Deleting a workflow run needs write access to Actions on the repository (`repo` scope on a classic token, and Actions: write on a fine-grained token). It removes the run with its logs and artifacts and cannot be undone. Only failed and cancelled runs can be deleted. The Actions tab shows the most recent 20 runs, so older runs are not in that list.
- The Expo starter is heavier: the first workflow run downloads npm packages and CocoaPods, and it takes longer than the Swift starter.
- There is no background refresh or push notification. Data loads when you open a screen or pull to refresh.
- Tokens: GitHub does not let apps list tokens or create a classic token by API. The app cannot show the creation date of a token and cannot read fine-grained permissions. A classic `repo` scope allows both reading and writing; for read-only access, use a fine-grained token with Contents: read and Actions: read. If a token expires or is revoked, refresh it or switch to another token; a 401 means GitHub did not accept the token.
- Switching the active token clears the loaded repository list and reloads it with the new token. Data on other screens loads again as you open them.

## License

MIT License. See [LICENSE](LICENSE).

## Support

I'm here helping the community and would appreciate your help. Venmo me at <https://venmo.com/u/Frank-Contreras-80>
