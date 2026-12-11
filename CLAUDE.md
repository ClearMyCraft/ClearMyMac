# ClearMyMac — AI & Contributor Guidelines

Flagship open-source macOS cleaner (`Swift 6`, `SwiftUI`, `macOS 14+` runtime, `Xcode 26` / `macOS 26` Liquid Glass SDK) in the [**Clear My Craft**](https://clearmycraft.com) family.

## Non-Negotiable Safety Rules

1. **User-confirmed only:** Never remove, move, or truncate any file without presenting it in the UI and receiving explicit user confirmation.
2. **Trash-first (`CleaningCore`):** Always move items to the macOS Trash rather than permanently unlinking whenever possible.
3. **Protected boundaries:** Never target SIP/system paths, keychains, SSH/GPG keys, browser credentials, licenses, or user documents.
4. **100% offline:** Zero telemetry, analytics SDKs, crash beacons, or network calls in any scanner or UI flow.
5. **Tests & synthetic screenshots:** Run `swift test` and `./build_app.sh` before submitting changes. Any UI screenshots committed to `docs/screenshots/` must come from `scripts/screenshots.sh` (`--demo` mode) — never from a real Mac's personal filesystem.

## Brand Assets

- `Resources/LogoSource.png` & `Resources/LogoMark.png` are ClearMyMac's 3D Mac display mark (processed by `Tools/MakeIcon.swift`).
- `docs/brand/` holds the parent **Clear My Craft** 3D hexagonal crystal crest and sibling platform icons (`docs/brand/BRAND.md`).
