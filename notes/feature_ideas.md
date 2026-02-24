# Mac Dev Cleaner - Feature Ideas

## Config-Based Features (Cache Support)

### Already Supported (41+ entries)
- **Languages**: Rust, Go, Zig, Swift, Nim, Python, Ruby, Haskell, Elixir
- **Build Tools**: Gradle, Maven, CMake, Cargo, Bundler, Bazel
- **Package Managers**: npm, yarn, pnpm, pip, Composer
- **Frameworks**: Flutter, Node.js
- **IDEs**: VS Code, 8 JetBrains IDEs (IntelliJ, PyCharm, WebStorm, GoLand, PhpStorm, Rider, CLion, RubyMine)
- **System**: Xcode, iOS DeviceSupport, macOS caches, Docker, Homebrew
- **Version Managers**: nvm, pyenv, choosenim
- **Other**: Unity, Deno, Android SDK

### Potential Additions
| Tool | Cache Location | Typical Size | Priority |
|------|----------------|--------------|----------|
| **Chrome DevTools** | `~/Library/Application Support/Google/Chrome/Default/Service Worker/CacheStorage` | Varies | Medium |
| **Edge DevTools** | `~/Library/Application Support/Microsoft Edge/Default/Service Worker/CacheStorage` | Varies | Medium |
| **Conan** | `~/.conan/data` | Varies | Medium |
| **vcpkg** | `vcpkg_installed/` in projects | Varies | Medium |
| **Buck** | `buck-out/` in projects | Varies | Low |
| **Meson** | `builddir/` in projects | Varies | Low |

---

## Code Features (Beyond Config)

### 1. Safety & UX Features

| Feature | Status | Description | Impact | Effort |
|---------|--------|-------------|--------|--------|
| **Trash instead of delete** | ✅ Implemented | Move items to Trash using NSFileManager native binding | High safety | Medium |
| **Exclusion patterns** | ⬜ Not started | User-defined ignore rules (e.g., keep certain projects) | Medium | Medium |
| **Undo functionality** | ⬜ Not started | Restore recently cleaned items from Trash | Medium | High |
| **Confirmation dialog** | ✅ Implemented | Show "Are you sure?" with size info before cleaning | Medium | Low |

### 2. Scanning Enhancements

| Feature | Status | Description | Impact | Effort |
|---------|--------|-------------|--------|--------|
| **Size threshold filtering** | ⬜ Not started | Skip directories below X MB (e.g., < 10MB) | High UX | Low |
| **Scan history** | ⬜ Not started | Track space reclaimed over time with charts | Medium | Medium |
| **Parallel scanning** | ✅ Implemented | Multi-threaded directory traversal | Medium | Medium |
| **Scan result caching** | ⬜ Not started | Remember scan results, refresh on demand | Medium | Medium |
| **Exclude by path** | ⬜ Not started | Right-click "Ignore this directory" | Medium | Low |
| **Scan duration** | ✅ Implemented | Show how long scanning took | Low | Low |
| **Last accessed time** | ✅ Implemented | Show when project was last opened | Medium | High |

### 3. UI Improvements

| Feature | Status | Description | Impact | Effort |
|---------|--------|-------------|--------|--------|
| **Search/filter** | ⬜ Not started | Find specific projects/tools in the list | High | Low |
| **Sort options** | ⬜ Not started | Sort by size, name, last modified | Medium | Low |
| **Bulk selection** | ⬜ Not started | Select/deselect multiple items with checkboxes | Medium | Medium |
| **Details view** | ✅ Implemented | Expand to see individual files in cache | Medium | Medium |
| **Progress per item** | ⬜ Not started | Show scan/clean progress for each entry | Low | Medium |
| **Keyboard shortcuts** | ⬜ Not started | Cmd+A (select all), Cmd+Delete, etc. | Medium | Low |
| **List header** | ✅ Implemented | Show "App", "Status", "Duration" column headers | Low | Low |
| **Trash icon visibility** | ✅ Implemented | Hide trash icon when nothing to clean | Medium | Low |
| **Trash sound effect** | ✅ Implemented | Play macOS "Trash" sound when cleaning | Low | Low |

### 4. Automation

| Feature | Status | Description | Impact | Effort |
|---------|--------|-------------|--------|--------|
| **Scheduled cleaning** | ⬜ Not started | Auto-clean every X days/weeks | Medium | High |
| **Smart notifications** | ⬜ Not started | Alert when cache grows > X GB | Medium | Medium |
| **Menu bar widget** | ⬜ Not started | Quick clean from macOS menu bar | Medium | Medium |
| **CLI mode** | ⬜ Not started | Run from terminal (`mac-dev-cleaner --clean xcode`) | Medium | Medium |
| **Auto-clean on quit** | ⬜ Not started | Clean selected items when app closes | Low | Low |

### 5. Intelligence

| Feature | Status | Description | Impact | Effort |
|---------|--------|-------------|--------|--------|
| **Age-based cleaning** | ⬜ Not started | Only clean caches older than X days | High | Medium |
| **Project last accessed** | ✅ Implemented | Show when project was last opened | Medium | High |
| **Size predictions** | ⬜ Not started | Estimate space savings before scanning | Low | Medium |
| **Smart recommendations** | ⬜ Not started | Suggest caches to clean based on age/size | Medium | High |

---

## Top Priority Recommendations

### Immediate (High Impact, Low Effort)
1. **Size threshold filtering** - Skip tiny caches to reduce UI noise
2. **Search/filter** - Help users find specific tools quickly
3. **Confirmation dialog** - Basic safety before destructive operations

### Short-term (High Impact, Medium Effort)
1. **Age-based cleaning** - Clean only old caches (30+ days)
2. **Sort options** - Sort by size, name, last modified

### Long-term (Nice to Have)
1. **Scheduled cleaning** - Set and forget
2. **Menu bar widget** - Quick access
3. **Scan history** - Track savings over time

---

## Implementation Notes

### Trash Instead of Delete (✅ Implemented)
- Uses native NSFileManager Darwin binding (`trashItemAtURL`)
- File: `src/mac_dev_cleaner/nsfilemanager.nim`
- No AppleScript or external commands needed
- Scan already serves as preview of what will be cleaned

### Confirmation Dialog (✅ Implemented)
- Uses NSAlert native dialog for macOS toolbar clean button
- Shows total size that will be moved to Trash
- File: `src/mac_dev_cleaner/native_toolbar.nim`
- Buttons: "Clean" and "Cancel"

### Size Threshold
- Add config option `minSizeMB = 10`
- Filter scan results before displaying
- Still show "0 items found" for visibility

### Age-Based Cleaning
- Config option `maxAgeDays = 30`
- Only clean if both size AND age thresholds met
- Use existing `lastAccessed` field from scan results

### Darwin Bindings Created
- **nsfilemanager.nim** - NSFileManager, NSURL bindings for trash functionality
- **sound.nim** - NSSound bindings for system sound effects
- **native_toolbar.nim** - NSToolbar, NSButton, NSImage bindings for macOS toolbar

---

## Recently Completed (2024-02)

1. ✅ Added `pnpm`, `Deno`, `Unity` to builtin config
2. ✅ Added `Android SDK`, `Bazel` to builtin config
3. ✅ Implemented "last accessed" time display for projects
4. ✅ Implemented scan duration display
5. ✅ Implemented Trash functionality with NSFileManager binding
6. ✅ Added list header with "App", "Status", "Duration" columns
7. ✅ Added `subtitle` color to theme for header text
8. ✅ Hide trash icon when there's nothing to clean
9. ✅ Added trash sound effect using NSSound binding
10. ✅ Created Darwin bindings for NSFileManager, NSSound
11. ✅ Added confirmation dialog for toolbar clean button
