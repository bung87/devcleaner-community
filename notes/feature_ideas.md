# Mac Dev Cleaner - Feature Ideas

## Config-Based Features (Cache Support)

### Already Supported (37 entries)
- **Languages**: Rust, Go, Zig, Swift, Nim, Python, Ruby, Haskell, Elixir
- **Build Tools**: Gradle, Maven, CMake, Cargo, Bundler
- **Package Managers**: npm, yarn, pnpm, pip, Composer
- **Frameworks**: Flutter, Node.js
- **IDEs**: VS Code, 8 JetBrains IDEs (IntelliJ, PyCharm, WebStorm, GoLand, PhpStorm, Rider, CLion, RubyMine)
- **System**: Xcode, iOS DeviceSupport, macOS caches, Docker, Homebrew
- **Version Managers**: nvm, pyenv, choosenim
- **Other**: Unity, Deno

### Potential Additions
| Tool | Cache Location | Typical Size | Priority |
|------|----------------|--------------|----------|
| **Android SDK** | `~/Library/Android/sdk/.downloadIntermediates` | 10-30GB | High |
| **Conan** | `~/.conan/data` | Varies | Medium |
| **vcpkg** | `vcpkg_installed/` in projects | Varies | Medium |
| **Bazel** | `~/.cache/bazel` | Several GB | Medium |
| **Buck** | `buck-out/` in projects | Varies | Low |
| **Meson** | `builddir/` in projects | Varies | Low |

---

## Code Features (Beyond Config)

### 1. Safety & UX Features

| Feature | Description | Impact | Effort |
|---------|-------------|--------|--------|
| **Trash instead of delete** | Move items to Trash instead of permanent deletion | High safety | Medium |
| **Dry-run mode** | Preview what would be deleted without actually deleting | High UX | Medium |
| **Exclusion patterns** | User-defined ignore rules (e.g., keep certain projects) | Medium | Medium |
| **Undo functionality** | Restore recently cleaned items from Trash | Medium | High |
| **Confirmation dialog** | Show "Are you sure?" with size info before cleaning | Medium | Low |

### 2. Scanning Enhancements

| Feature | Description | Impact | Effort |
|---------|-------------|--------|--------|
| **Size threshold filtering** | Skip directories below X MB (e.g., < 10MB) | High UX | Low |
| **Scan history** | Track space reclaimed over time with charts | Medium | Medium |
| **Parallel scanning** | Multi-threaded directory traversal | Medium | Medium |
| **Scan result caching** | Remember scan results, refresh on demand | Medium | Medium |
| **Exclude by path** | Right-click "Ignore this directory" | Medium | Low |

### 3. UI Improvements

| Feature | Description | Impact | Effort |
|---------|-------------|--------|--------|
| **Search/filter** | Find specific projects/tools in the list | High | Low |
| **Sort options** | Sort by size, name, last modified | Medium | Low |
| **Bulk selection** | Select/deselect multiple items with checkboxes | Medium | Medium |
| **Details view** | Expand to see individual files in cache | Medium | Medium |
| **Progress per item** | Show scan/clean progress for each entry | Low | Medium |
| **Keyboard shortcuts** | Cmd+A (select all), Cmd+Delete, etc. | Medium | Low |

### 4. Automation

| Feature | Description | Impact | Effort |
|---------|-------------|--------|--------|
| **Scheduled cleaning** | Auto-clean every X days/weeks | Medium | High |
| **Smart notifications** | Alert when cache grows > X GB | Medium | Medium |
| **Menu bar widget** | Quick clean from macOS menu bar | Medium | Medium |
| **CLI mode** | Run from terminal (`mac-dev-cleaner --clean xcode`) | Medium | Medium |
| **Auto-clean on quit** | Clean selected items when app closes | Low | Low |

### 5. Intelligence

| Feature | Description | Impact | Effort |
|---------|-------------|--------|--------|
| **Age-based cleaning** | Only clean caches older than X days | High | Medium |
| **Project last accessed** | Show when project was last opened | Medium | High |
| **Size predictions** | Estimate space savings before scanning | Low | Medium |
| **Smart recommendations** | Suggest caches to clean based on age/size | Medium | High |

---

## Top Priority Recommendations

### Immediate (High Impact, Low Effort)
1. **Size threshold filtering** - Skip tiny caches to reduce UI noise
2. **Search/filter** - Help users find specific tools quickly
3. **Confirmation dialog** - Basic safety before destructive operations

### Short-term (High Impact, Medium Effort)
1. **Trash instead of delete** - Critical safety feature
2. **Dry-run mode** - Users want to preview before cleaning
3. **Age-based cleaning** - Clean only old caches (30+ days)

### Long-term (Nice to Have)
1. **Scheduled cleaning** - Set and forget
2. **Menu bar widget** - Quick access
3. **Scan history** - Track savings over time

---

## Implementation Notes

### Trash Instead of Delete
- Use macOS `trash` command or `NSFileManager` APIs
- Store original paths in metadata for potential undo
- Handle errors gracefully (permissions, disk full)

### Dry-Run Mode
- Add `dryRun` flag to clean operations
- Log what would be deleted without actually deleting
- Show preview list in UI

### Size Threshold
- Add config option `minSizeMB = 10`
- Filter scan results before displaying
- Still show "0 items found" for visibility

### Age-Based Cleaning
- Check `st_mtime` of directories
- Config option `maxAgeDays = 30`
- Only clean if both size AND age thresholds met
