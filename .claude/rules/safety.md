---
paths:
  - "Sources/**"
  - "Tests/**"
  - "docs/ADDING_RULES.md"
---

# Safety rules

The family-wide standard is [SAFETY.md](https://github.com/ClearMyCraft/.github/blob/main/SAFETY.md). This is how it applies on macOS.

## Preselecting

An item may be selected before the person has looked at it only when an app or tool rebuilds it without them noticing.

- Never preselect Apple's own caches (`com.apple.*`), Xcode archives, Trash items, device backups, mail or chat attachments, AI chats, model weights or worktrees.
- Similar photos: only what `SimilarPhotoCluster.preselectedIDs` returns, which is shots of the same moment.
- A folder name proves nothing. `~/.gemini/tmp` holds saved chats and `~/.claude/plugins/cache` holds installed plugins. Check the vendor's documentation and link it in the pull request.
- Doubt counts as a reason not to select. `GitWorkingTree.mayHaveUncommittedChanges` says yes when Git is missing, fails or is slow; do the same in new checks.

## Removing

- Remove files only through `CleaningProcessor`, so `ProtectedPaths` is checked and Cleanup History is written. Startup items and Trash emptying follow the same path rules.
- `CleaningProcessor` also checks `Exclusions`, and an exclusion protects the folders around it. Pass result rows to `IgnoreStore.isExcluded`, never scan roots: a root that holds an exclusion must still be scanned.
- Nothing is removed without a confirmation that says where the items go.
- Trash first. Permanent deletion happens only when the person turned "Move to Trash" off, or for items already in the Trash.
- Extend `ProtectedPaths` when a new kind of precious file comes up. Never add a way around it.
- `--cli` previews unless `--clean` is passed, and an unknown option is an error.

## Matching an app's files

- Match a bundle ID as whole dot-separated parts: `com.microsoft.VSCode` is not `com.microsoft.VSCodeInsiders`.
- Files of an installed sibling (Chrome and Chrome Canary) belong to the sibling.
- Files that hold a person's work go in the `.userData` group, which is never selected.

## Network

The app works offline. Two features use the network, and only when the person starts them: the app update check and the speed test, which runs Apple's `networkQuality`. Do not add a third without the maintainer's agreement, and never send anything about the person or their files.

## Honest numbers

Moving files to the Trash does not free space until the Trash is emptied. Say "removed", not "freed", and use `CleanOutcome.bytesInTrash`.

Every rule above that code can check has a test in `Tests/`. Add one when you add a rule. Tests work in a temporary folder, never in a real home folder.
