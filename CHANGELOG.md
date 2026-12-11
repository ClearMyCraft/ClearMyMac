# Changelog

All notable changes to ClearMyMac are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **AI Tools**: Dedicated cleanup section for AI desktop apps & CLI coding agents (**Claude Desktop & Claude Code**, **OpenAI ChatGPT & Codex**, **Google Gemini & Antigravity**, **xAI Grok**, **Cursor, Windsurf & Copilot**, and **Ollama, LM Studio & HuggingFace**).
  - Separates safe-by-default reconstructible caches, logs, and VM sandboxes from strictly opt-in agent git worktrees, local memories/session transcripts/generated media, and downloaded LLM weights.
  - Discovers central agent worktree pools (`~/.codex/worktrees`, `~/.cursor/worktrees`, `~/.claude/worktrees`), in-repo `.claude/worktrees`, external linked `<repo>/.git/worktrees/*/gitdir` checkouts, and stale deleted worktree metadata, flagging branches with uncommitted local edits.
  - Hard-excludes logins, API keys, MCP configs, and rule files (`auth.json`, `.credentials.json`, `settings.json`, `config.toml`, `mcp.json`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`).

## [0.1.0] - 2026-12-11

### Added
- Smart Care: one-click scan for system junk, caches, logs and trash.
- Applications: uninstaller that finds and removes an app's leftover files.
- Performance: login/startup items, running processes and memory relief.
- Protection: privacy traces and browser extension review.
- My Clutter: large and old files.
- Space Lens: interactive disk-usage map.
- Cloud Cleanup: local copies of cloud-storage files.
- Assistant: a summary of what each section found, with shortcuts to act on it.
- Menu bar panel with live CPU, memory, disk and network status.
- Demo mode (`--demo`) with made-up data for screenshots and presentations.
- Liquid-glass SwiftUI interface with a custom app icon.

[Unreleased]: https://github.com/ClearMyCraft/clearmymac/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/ClearMyCraft/clearmymac/releases/tag/v0.1.0
