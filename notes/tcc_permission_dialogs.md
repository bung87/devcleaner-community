# TCC Permission Dialogs During Scan

## Issue Description

When the app performs a scan (even with Full Disk Access granted), macOS shows multiple permission dialogs saying:
- "Mac Dev Cleaner wants to access data from other apps"
- "Mac Dev Cleaner wants to access your Documents"
- Similar dialogs for various protected directories

## Root Cause

macOS uses **TCC (Transparency, Consent, and Control)** to protect sensitive user data. When the scanner walks through the home directory (`~`), it encounters TCC-protected directories. Even with Full Disk Access (FDA), accessing these directories triggers TCC dialogs:

1. **Apple app data directories:**
   - `~/Library/Mail`
   - `~/Library/Messages`
   - `~/Library/Safari`
   - `~/Library/Cookies`
   - `~/Library/Accounts`
   - `~/Library/Address Book`
   - `~/Library/Calendar`
   - `~/Library/Notes`
   - `~/Library/Reminders`
   - `~/Library/HomeKit`
   - `~/Library/Sharing`
   - `~/Library/Suggestions`

2. **Third-party app data directories:**
   - `~/Library/Application Support/*` (any third-party app data)
   - `~/Library/Containers/*` (sandboxed app data - already in SkipDirs)
   - `~/Library/Group Containers/*` (shared app data - already in SkipDirs)
   - Apps can declare their data as "sensitive" in their entitlements
   - Some apps store data in TCC-protected locations

3. **User data directories:**
   - `~/Documents`
   - `~/Desktop`
   - `~/Downloads`
   - `~/Pictures`
   - `~/Movies`
   - `~/Music`

## Why FDA Doesn't Prevent This

Full Disk Access and TCC are separate permission systems:
- **FDA** allows access to system-protected locations (like `~/Library/Safari` for bookmarks)
- **TCC** protects user privacy for app data, documents, photos, etc.

Having FDA does NOT automatically grant TCC permissions. The app must either:
1. Skip TCC-protected directories during scan
2. Request specific TCC entitlements (not applicable for cache cleaning)

## Current Behavior

The scanner uses `walkDir`/`walkDirRec` starting from `~` (home directory) for recursive searches. This traverses ALL subdirectories, including TCC-protected ones, triggering the dialogs.

## Potential Solutions

### Option 1: Expand SkipDirs (Recommended)

Add TCC-protected directories to `SkipDirs` in `constants.nim`:

```nim
# TCC-protected directories that trigger permission dialogs
"~/Library/Mail",
"~/Library/Messages",
"~/Library/Safari",
"~/Library/Cookies",
"~/Library/Accounts",
"~/Library/Address Book",
"~/Library/Calendar",
"~/Library/Notes",
"~/Library/Reminders",
"~/Library/HomeKit",
"~/Library/Sharing",
"~/Library/Suggestions",
"~/Library/Metadata/CoreSpotlight",
```

Note: `~/Documents`, `~/Desktop`, `~/Movies`, `~/Music`, `~/Pictures`, `~/Public` are already in config `skip_dirs`.

### Option 2: Use getattrlistbulk with Filtering

The `getattrlistbulk` implementation in `getattrlistbulk.nim` could be modified to skip TCC-protected paths before they trigger dialogs.

### Option 3: Pre-scan Directory List

Instead of walking from `~`, pre-identify likely project locations (e.g., `~/Projects`, `~/Code`, `~/Developer`) and only scan those.

## Related Code

- `src/mac_dev_cleaner/constants.nim` - SkipDirs constant
- `src/mac_dev_cleaner/scanner.nim` - Directory walking logic
- `config/builtin.scfg` - Project search configurations with `skip_dirs`

## Why Multiple Dialogs Appear

The app creates **multiple threads** for scanning - one thread per project type (Rust, Node, Python, etc.). Each thread independently walks through the home directory:

```
ui.nim:162      - Creates a Task for each config
ui.nim:1018     - scanAll() calls app.task.scan() for each app
scanner.nim:322 - createThread(task.configThread, scanWorker, arg)
```

When you click "Scan":
1. `scanAll()` iterates through all apps (~15+ project types)
2. Each `task.scan()` spawns a new thread via `createThread()`
3. Each thread calls `scanWorker()` which walks `~` using `walkDir`
4. **Each thread triggers TCC dialogs independently** when hitting protected directories

This means if you have 15 project types enabled, you could get up to 15 dialogs for the same protected directory (one per thread).

## Notes

- The config already skips `~/Applications`, `~/Desktop`, `~/Movies`, `~/Music`, `~/Pictures`, `~/Public` per-project
- However, the global `SkipDirs` in constants.nim doesn't include all TCC-protected directories
- The scanner adds `SkipDirs` to each config's skip list at runtime
- **Multiple threads exacerbates the problem** - each thread triggers dialogs independently
