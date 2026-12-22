---
paths:
  - "Sources/ClearMyMac/**"
  - "Resources/Localizations/**"
  - "Resources/Info.plist"
  - "README.md"
---

# Text and localization

- Every visible string goes through `localizer.tr(...)` and needs an entry in all six languages (`en`, `es`, `de`, `fr`, `ja`, `zh-Hans`), in both `Sources/ClearMyMac/Localization.swift` and `Resources/Localizations/*.lproj/Localizable.strings`.
- Text with a number or name in it is translated by the patterns in `translateDynamicPattern`. Changing the English sentence breaks its pattern, so change both.
- Write what happens to the person's things, in plain words, and say why something is safe to remove.
- Buttons name the action ("Move to Trash"), never "OK".
- Alarm is not a feature. No "threat" or "critical" unless the app measured it.
- Mark machine-written translations in the pull request so a native speaker can check them.
- Give icon-only buttons an accessibility label, keep every action reachable by keyboard, and respect Reduce Motion and Increase Contrast.
