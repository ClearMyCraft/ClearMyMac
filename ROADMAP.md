# ClearMyMac & Clear My Craft Roadmap

ClearMyMac is built in public under the [**Clear My Craft**](https://clearmycraft.com) organization. Ideas, architectural feedback, and pull requests are welcome in [Issues](https://github.com/ClearMyCraft/ClearMyMac/issues) and [Discussions](https://github.com/ClearMyCraft/ClearMyMac/discussions).

## ClearMyMac (macOS)

### 1. Scanner & Uninstaller Knowledge Base (Continuous · Great for First PRs)
- [x] **AI Tools & Coding Agent Cleanup (`AIToolsScanner`)**: Caches, VM sandboxes, opt-in memories/transcripts, local LLM weights, and linked git worktrees across Claude Code, ChatGPT/Codex, Gemini, Grok, Cursor/Windsurf/Copilot, and Ollama/LM Studio/HuggingFace
- [ ] Expand `AIToolsScanner` predicates for additional CLI & IDE agents (`Aider`, `Cline`, `Roo Code`, `Zed AI`, `Continue`, `goose`, `OpenCode`)
- [ ] Expand `JunkScanning` predicates for developer toolchains (`Xcode` simulators/device support, `Homebrew`, `Docker`/`OrbStack` build caches, `Rust`/`Cargo`, `Gradle`, `CocoaPods`, `pnpm`/`npm`/`bun`, Python `uv`/`pip` caches) with explicit safe-to-rebuild descriptions
- [ ] Expand `UninstallerScanning` bundle-ID and `~/Library` path mappings for popular macOS creative, developer, and productivity apps — strictly separating safe caches/support leftovers from user project files or licenses
- [ ] Dry-run CLI / JSON export mode for power users and automated auditing

### 2. Protection & Open-Engine Malware Scanning
- [ ] Integrate transparent open-source malware/adware scanning rules (YARA / community macOS adware persistence signatures across `LaunchAgents`, `LaunchDaemons`, configuration profiles, and browser hijacks) running 100% offline
- [ ] Quarantine & Trash-first remediation workflow with full path disclosure

### 3. Automation & macOS Integration
- [ ] Opt-in, ultra-lightweight scheduled health reminders (zero persistent root daemons)
- [ ] Finder Quick Action / Finder Extension ("Inspect in Space Lens" / "Uninstall with Leftovers")
- [ ] Native macOS **Shortcuts** & App Intents support

### 4. Global Localization & Accessibility
- [ ] Externalize UI strings Catalog (`Localizable.xcstrings`) for community translations (European, CJK, Arabic/Persian/Hebrew RTL, Indic, and Latin American locales)
- [ ] Comprehensive VoiceOver rotor labels, keyboard-only traversal across Space Lens trees, and Reduced Motion / Increase Contrast audits

---

## Sibling Platforms (`Clear My Craft` Ecosystem)

We are inviting founding open-source contributors around the world to co-architect native, zero-telemetry sibling utilities sharing our 5 cleanup safety laws and aurora liquid-glass identity (<https://clearmycraft.com/roadmap>):

- **Clear My Windows / PC:** Temp & installer caches, Win32/MSIX leftover detection, startup impact inspector, and interactive disk treemap without adware.
- **Clear My Linux:** Systemd journals, orphaned package/Flatpak/Snap caches, container layers, and `~/.cache` toolchain cleanup with dry-run CLI & desktop GUI.
- **Clear My Android:** Zero-network residual cache cleanup, orphaned APKs, and on-device duplicate media detection.
- **Clear My iPhone:** 100% local duplicate burst grouping, oversized video/screenshot clutter sweep, and iOS storage lens without cloud uploads.
- **Clear My Android TV:** D-pad native remote UI to reclaim tight 8–32 GB Smart TV flash storage from runaway streaming caches and sideloaded APKs.
