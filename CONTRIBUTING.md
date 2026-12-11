# Contributing to ClearMyMac

Thanks for helping make ClearMyMac better! Bug reports, ideas, docs and code are all welcome.

## Getting started

Requirements: macOS 14 or later to run, and **Xcode 26** (Swift 6.2+) to build, because the interface uses the macOS 26 SDK.

```bash
git clone https://github.com/ClearMyCraft/clearmymac.git
cd clearmymac
swift test           # run the unit tests
./build_app.sh       # build build/ClearMyMac.app
open build/ClearMyMac.app
```

You can also open `Package.swift` in Xcode and run the `ClearMyMac` scheme.

## Project layout

| Path | What lives there |
| --- | --- |
| `Sources/ClearMyMac` | The SwiftUI app: sections, glass UI kit, engines that drive each screen |
| `Sources/ScanningCore` | Shared scan model: tasks, predicates, results |
| `Sources/CleaningCore` | Safe file removal (Trash first) |
| `Sources/JunkScanning` | System junk, caches and logs knowledge base |
| `Sources/SpaceLensScanning` | Disk-usage tree scanner |
| `Sources/UninstallerScanning` | App discovery and leftover finder |
| `Sources/ToolkitScanning` | Startup items, processes, privacy traces, browser extensions, cloud storage, clutter |
| `Tests/` | Unit tests |
| `Tools/MakeIcon.swift` | Generates the app icon from `Resources/LogoSource.png` |

## Ground rules for cleanup code

ClearMyMac deletes files, so safety comes first:

1. **Never delete without the user seeing and confirming it.**
2. **Move to the Trash** instead of deleting permanently whenever possible.
3. **Stay out of system-protected locations** and anything that belongs to macOS itself.
4. **Nothing leaves the Mac.** No analytics, no network calls for scanning.
5. Add a test for new scanning rules where you can.

## Screenshots

Never put screenshots of your own Mac in the repo. Run `scripts/screenshots.sh`: it launches the app in demo mode
(made-up data, all destructive actions disabled) and writes every image to `docs/screenshots/`.
It needs Screen Recording permission for your terminal.

## Pull requests

1. Fork the repo and create a branch from `main`.
2. Keep each PR focused on one change.
3. Make sure `swift test` and `./build_app.sh` pass. CI runs both.
4. Add a line under **Unreleased** in `CHANGELOG.md` for user-facing changes.
5. Fill in the PR template.

## Licensing of contributions

ClearMyMac is licensed under the **GNU GPL v3.0 or later**. By submitting a contribution you agree that it is
licensed under the same terms. Code you bring in from other projects must be GPL-3.0-compatible
(for example MIT, BSD, Apache-2.0, LGPL, GPL-2.0-or-later or GPL-3.0), and must keep its original copyright notice.

## Releases (maintainers)

Every release is built automatically on GitHub-hosted macOS runners. Nothing has to be built by hand.

- **Nightly:** every push to `main` publishes a rolling **Nightly** pre-release with a fresh `.dmg` and `.zip`.
- **Stable version:** open **Actions → Auto release → Run workflow**, pick `patch`, `minor` or `major`
  (optionally a pre-release suffix such as `beta.1`). The workflow works out the next version from the latest tag,
  creates the tag, then tests, builds a universal app, packages it and publishes the GitHub release.
- **Manual tag:** pushing a tag such as `v0.2.0` does the same for that exact version.

Release notes come from the matching section of `CHANGELOG.md` plus GitHub's auto-generated list of merged PRs,
so move the **Unreleased** notes under the new version heading before cutting a stable release.

Optional signing and notarization are switched on by adding these repository secrets:
`MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD`, `MACOS_SIGN_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.
