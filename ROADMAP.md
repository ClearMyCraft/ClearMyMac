# ClearMyMac & Clear My Craft Roadmap

ClearMyMac is built in public under the [**Clear My Craft**](https://clearmycraft.com) organization. Ideas, architectural feedback, and pull requests are welcome in [Issues](https://github.com/ClearMyCraft/ClearMyMac/issues) and [Discussions](https://github.com/ClearMyCraft/ClearMyMac/discussions).

## ClearMyMac (macOS)

### 1. Scanner & Uninstaller Knowledge Base (Continuous · Great for First PRs)
- [x] **AI Tools & Coding Agent Cleanup (`AIToolsScanner`)**: Caches, VM sandboxes, opt-in memories/transcripts, local LLM weights, and linked git worktrees across Claude Code, ChatGPT/Codex, Gemini, Grok, Cursor/Windsurf/Copilot, and Ollama/LM Studio/HuggingFace
- [x] Expand `AIToolsScanner` predicates for additional CLI & IDE agents (`Aider`, `Cline`, `Roo Code`, `Zed AI`, `Continue`, `goose`, `OpenCode`)
- [x] Expand `JunkScanning` & `ToolkitScanning` predicates for developer toolchains & per-project build directories (`node_modules`, `.next`, `dist`, `build`, `target`, `.venv`, `Pods`, `.gradle`, `.build`) with explicit `"Why safe"` descriptions, 30-day untouched defaults, and uncommitted git protection
- [x] Expand `UninstallerScanning` bundle-ID and `~/Library` path mappings for popular macOS creative, developer, and productivity apps — strictly separating safe caches/support leftovers from user project files or licenses
- [x] Dry-run CLI / JSON export mode (`--cli --dry-run --json`) for power users and automated auditing

### 2. Protection, History & System Data Transparency
- [x] Plain-language `"System Data"` explainer with macOS known-bug detectors (4K Aerial caches, staged `/Library/Updates`, diagnostic reports, CloudDocs staging)
- [x] Cleanup History ledger with 1-click Restore from Trash, `.txt` audit export, and Storage Trend deltas
- [x] Transparent 100% offline adware & persistence scanner across `LaunchAgents`, `LaunchDaemons`, configuration profiles, PAC proxies, and browser policy overrides (`AdwarePersistenceScanner`)
- [x] Opt-in non-App-Store update checker (Appcast XML feeds & Homebrew Casks, off by default, check-only without auto-installing)

### 3. Automation & macOS Integration
- [x] Opt-in, ultra-lightweight scheduled preview reminders & low-storage alerts (`LaunchAgent`, zero persistent root daemons, never deletes unattended)
- [x] Zero-polling `O_EVTONLY` Trash Sentinel detecting newly trashed `.app` bundles for leftover `~/Library` cleanup
- [x] Finder Quick Actions & `NSServices` integration ("Inspect in ClearMyMac Space Lens" & "Uninstall with ClearMyMac")
- [x] Direct Apple Photos Library (`PhotoKit`) burst similarity scanning & on-device `MediaSqueezer` (`ImageIO` + hardware `HEVC`)
- [ ] Native macOS **Shortcuts** & App Intents support

### 4. Global Localization & Accessibility
- [x] Live 6-language UI localization (`en`, `es`, `de`, `fr`, `ja`, `zh-Hans`) with automatic macOS locale detection & instant override
- [ ] Expand community translations to additional RTL and European/Indic locales
- [x] Comprehensive VoiceOver rotor labels, keyboard-only traversal across Space Lens trees, and Reduced Motion / Increase Contrast audits

---

Part of [**Clear My Craft**](https://clearmycraft.com) — see the multi-platform roadmap (Windows, Linux, Android, iPhone, Android TV) at <https://clearmycraft.com/roadmap>.
