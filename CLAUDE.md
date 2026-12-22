# ClearMyMac

macOS 14+ cleaner, uninstaller and disk explorer. Swift 6, SwiftUI, no third-party packages; builds with Xcode 26 for the macOS 26 Liquid Glass look. Part of [Clear My Craft](https://clearmycraft.com), alongside ClearMyWindows, ClearMyiPhone and ClearMyAndroid.

People run this app on the only copy of their work. When speed, polish or a bigger "junk found" number competes with safety, safety wins.

## Commands

```bash
swift test --parallel                    # unit tests
./build_app.sh                           # build/ClearMyMac.app for this Mac
UNIVERSAL=1 ./build_app.sh               # Apple silicon and Intel, as CI does
open build/ClearMyMac.app --args --demo  # sample data, touches nothing on disk
```

Run the tests and the build before opening a pull request.

## Where things live

- `Sources/ScanningCore`: scan models, progress, the fast directory walker.
- `Sources/CleaningCore`: the only place that removes files. `ProtectedPaths` is its last check, `CleanupHistoryStore` records what was removed.
- `Sources/JunkScanning`, `UninstallerScanning`, `SpaceLensScanning`, `ToolkitScanning`: what to offer, and what is selected by default. No SwiftUI here, so all of it can be tested.
- `Sources/ClearMyMac`: the SwiftUI app and the `--cli` runner.
- `docs/ARCHITECTURE.md` explains how the pieces fit; `docs/ADDING_RULES.md` walks through a new cleanup rule.

Put a new decision in a scanner module with a test, and keep views free of judgement.

## Rules

Read these before touching the matching code:

- `.claude/rules/safety.md`: selecting, removing, Git checks, network use.
- `.claude/rules/copy-and-localization.md`: any text a person can see.

## Finishing a change

- Add a line under **Unreleased** in `CHANGELOG.md` when a user would notice the change.
- Take screenshots with `scripts/screenshots.sh`, which uses `--demo`. Never commit one from a real Mac.
- `Resources/LogoSource.png` and `Resources/LogoMark.png` are the app's mark, processed by `Tools/MakeIcon.swift`. The family's brand rules are in the [website repository](https://github.com/ClearMyCraft/ClearMyCraftCom/blob/main/.claude/rules/brand.md).
