# Contributing to ClearMyMac

Thanks for helping make **ClearMyMac** better! Bug reports, cleanup rule proposals, translations, docs, and Swift pull requests are all welcome.

## Good Places to Start

- **Add a cache rule** in `Sources/JunkScanning` with a unit test verifying matched paths and safe exclusions. See [docs/ADDING_RULES.md](docs/ADDING_RULES.md).
- **Improve app leftover detection** in `Sources/UninstallerScanning` for popular macOS apps that leave files in `~/Library`.
- **Add unit tests** for edge-case paths, symlinks, and filters in `ScanningCore` and `CleaningCore`.
- **Improve accessibility & translations** (VoiceOver labels, keyboard navigation, Reduced Motion, or new languages).

Don't write Swift? You can still [propose a cleanup rule](https://github.com/ClearMyCraft/ClearMyMac/issues/new/choose) by documenting the exact cache or leftover paths an app uses.

## Local Setup

Requirements: macOS 14+ to run, and **Xcode 26** (Swift 6.2+) to build.

```bash
git clone https://github.com/ClearMyCraft/ClearMyMac.git
cd ClearMyMac
swift test --parallel
./build_app.sh
open build/ClearMyMac.app --args --demo
```

You can also open `Package.swift` directly in Xcode and run the `ClearMyMac` scheme.

## Project Layout

| Path | Purpose |
| --- | --- |
| `Sources/ClearMyMac` | SwiftUI app, screens, and UI state |
| `Sources/ScanningCore` | Shared scan models, predicates, and directory walker |
| `Sources/CleaningCore` | Safe Trash-first file removal |
| `Sources/JunkScanning` | System, app, and developer cache rules |
| `Sources/SpaceLensScanning` | Disk-usage folder tree scanner |
| `Sources/UninstallerScanning` | App discovery and `~/Library` leftover matching |
| `Sources/ToolkitScanning` | AI tools, startup items, privacy, clutter, cloud caches, persistence audit |
| `Tests/` | Unit tests |
| `Tools/MakeIcon.swift` | Generates the app icon from `Resources/LogoSource.png` |

## Safety Rules

Because ClearMyMac deletes real files, every PR must follow these rules:

1. **Always require user confirmation.** Never remove or modify files without showing them and waiting for explicit confirmation.
2. **Move to Trash first** whenever possible instead of permanent deletion.
3. **Never touch protected or sensitive data** — stay out of macOS system folders, keychains, SSH/GPG keys, credentials, licenses, and personal documents.
4. **Stay offline by default.** No analytics, crash beacons, or hidden network calls.
5. **Add unit tests** for new scanner rules, and use `scripts/screenshots.sh` (`--demo` mode) for any committed screenshots so personal paths never appear in the repo.

## Pull Requests

1. Fork the repo and create a branch from `main`.
2. Keep each PR focused on one change.
3. Make sure `swift test --parallel` and `./build_app.sh` pass.
4. Add a short entry under **Unreleased** in `CHANGELOG.md` for user-facing changes.
5. Follow our [Code of Conduct](https://github.com/ClearMyCraft/.github/blob/main/CODE_OF_CONDUCT.md).

## Maintainer Releases

Releases are built automatically on GitHub Actions:

- **Nightly:** Every code push to `main` updates the rolling **Nightly** pre-release with a universal `.dmg`, `.zip`, and `SHA256SUMS.txt`.
- **Stable:** Run **Actions → Auto release → Run workflow** and choose `patch`, `minor`, or `major` (or push a tag like `v0.3.0`). Move **Unreleased** items in `CHANGELOG.md` under the new version heading first.
- **Optional signing/notarization secrets:** `MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD`, `MACOS_SIGN_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.

## License

ClearMyMac is licensed under [**GPL-3.0-or-later**](LICENSE). By submitting a contribution, you agree to license it under the same terms.
