# Contributing to ClearMyMac

Thanks for helping make **ClearMyMac** better! Bug reports, cleanup rule proposals, translations, docs, and Swift code from anywhere in the world are welcome.

## Good First Contributions

Looking for an approachable place to jump in?

- **🧹 Add a safe developer or app cache rule** in `Sources/JunkScanning` (with a unit test in `Tests/` verifying both matching paths and safe exclusions).
- **📦 Improve leftover detection** in `Sources/UninstallerScanning` for a popular macOS app that scatters files across `~/Library`.
- **🧪 Expand unit test coverage** for edge-case paths, symlinks, and predicate combinations in `ScanningCore` and `CleaningCore`.
- **♿ Polish accessibility & keyboard navigation** (VoiceOver labels, keyboard shortcuts, Reduced Motion, Dynamic Type).

Not ready to write Swift yet? [Open a Cleanup Rule Proposal](https://github.com/ClearMyCraft/ClearMyMac/issues/new/choose) documenting the exact cache/leftover paths an app leaves behind!

## Getting started

Requirements: macOS 14 or later to run, and **Xcode 26** (Swift 6.2+) to build, because the interface uses the macOS 26 SDK.

```bash
git clone https://github.com/ClearMyCraft/ClearMyMac.git
cd ClearMyMac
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
| `docs/brand/` | Official Clear My Craft crest & sibling platform icons (see `docs/brand/BRAND.md`) |

## Ground rules for cleanup code

ClearMyMac deletes files, so safety comes first:

1. **Never delete without the user seeing and confirming it.**
2. **Move to the Trash** instead of deleting permanently whenever possible.
3. **Stay out of system-protected locations** and anything that belongs to macOS itself (or user documents, credentials, keychains, SSH keys, and app licenses).
4. **Nothing leaves the Mac.** No analytics, no network calls for scanning.
5. **Add a unit test** for new scanning rules where you can.

## Screenshots

Never put screenshots of your own Mac in the repo. Run `scripts/screenshots.sh`: it launches the app in `--demo` mode (synthetic sample data, all destructive actions disabled) and writes every image to `docs/screenshots/`. It needs Screen Recording permission for your terminal.

## Pull requests

1. Fork the repo and create a branch from `main`.
2. Keep each PR focused on one change.
3. Make sure `swift test` and `./build_app.sh` pass. CI runs both.
4. Add a line under **Unreleased** in `CHANGELOG.md` for user-facing changes.
5. Fill in the PR template, and follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## Licensing of contributions

ClearMyMac is licensed under the **GNU GPL v3.0 or later**. By submitting a contribution you agree that it is licensed under the same terms. Code you bring in from other projects must be GPL-3.0-compatible (for example MIT, BSD, Apache-2.0, LGPL, GPL-2.0-or-later or GPL-3.0), and must keep its original copyright notice.

## Releases (maintainers)

Every release is built automatically on GitHub-hosted macOS runners. Nothing has to be built by hand.

- **Nightly:** every code push to `main` publishes a rolling **Nightly** pre-release with a fresh universal `.dmg`, `.zip`, and `SHA256SUMS.txt`.
- **Stable version:** open **Actions → Auto release → Run workflow**, pick `patch`, `minor` or `major` (optionally a pre-release suffix such as `beta.1`). The workflow works out the next version from the latest tag, creates the tag, then tests, builds a universal app, packages it and publishes the GitHub release.
- **Manual tag:** pushing a tag such as `v0.2.0` does the same for that exact version.

Release notes come from the matching section of `CHANGELOG.md` plus GitHub's auto-generated list of merged PRs, so move the **Unreleased** notes under the new version heading before cutting a stable release.

Optional signing and notarization are switched on by adding these repository secrets:
`MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD`, `MACOS_SIGN_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.
