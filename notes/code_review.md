Code Review: mac_dev_cleaner

### Project Overview
A macOS GUI application for cleaning development cache files. Uses **GLFW + NanoVG** for cross-platform rendering with **native macOS integrations** (NSToolbar, NSFileManager, NSSound).

### Architecture Summary
| Module | Purpose | Lines |
|--------|---------|-------|
| `mac_dev_cleaner.nim` | Entry point | 52 |
| `types.nim` | Core type definitions | 138 |
| `constants.nim` | Compile-time constants | 55 |
| `config_parser.nim` | SCfg format parser | 215 |
| `ui.nim` | Main UI rendering & logic | 1602 |
| `task.nim` | Async task management | 161 |
| `scanner.nim` | File system scanning | 322 |
| `theme.nim` | Dark/light theming | 131 |
| `disk_info.nim` | Disk space info | 26 |
| `filesize.nim` | Human-readable sizes | 36 |
| `utils.nim` | Utility functions | 74 |
| `glfw_nanovg.nim` | GLFW/NanoVG wrapper | 492 |
| `native_toolbar.nim` | macOS NSToolbar | 265 |
| `fonts.nim` | Font loading | 115 |
| `macos_utils.nim` | macOS utilities (sound, trash) | 91 |
| `getattrlistbulk.nim` | High-performance directory scanning | 141 |
| `getattrlistbulk_bindings.nim` | Low-level getattrlistbulk bindings | 65 |
| `apple_intelligence.nim` | AI/ML integration | 126 |
| `readme_summarizer.nim` | README summarization | 289 |

---

### ✅ Strengths

1. **Good modularity** - Clear separation between UI, scanning, configuration, and platform-specific code
2. **Native macOS integration** - Proper use of Objective-C bindings for NSToolbar, trash, and sound
3. **Performance-conscious** - Uses `getattrlistbulk` for fast directory scanning (reduces syscalls from ~20,000 to ~12)
4. **Thread safety** - Scanning/cleaning happens in background threads with channel-based communication
5. **Type safety** - Good use of Nim's type system (enums, distinct types, case objects)
6. **Theme support** - Dark/light mode detection with YAML-based color configuration

---

### ⚠️ Issues & Concerns

#### 1. **UI Module Bloat** (`ui.nim` - 755 lines)
The UI module handles too many responsibilities:
- Rendering ( NanoVG draw calls)
- Input handling (mouse, keyboard)
- Animation logic
- Business logic (scan/clean coordination)

**Recommendation**: Split into `ui/rendering.nim`, `ui/input.nim`, `ui/animations.nim`.

#### 2. **Global Mutable State**
```nim
# ui.nim:293-295
var gUIInstance: UI = nil  # Global reference for toolbar callbacks

# glfw_nanovg.nim:87
var gWindowTable*: Table[glfwWrapper.Window, GNVGWindow]  # Global window registry

# native_toolbar.nim:17-26
var gScanCallback: pointer = nil
var gCleanCallback: pointer = nil
var gDelegateClass: ObjcClass = nil
var gDelegateInstance: NSObject = nil
var gScanButton: NSButton = nil
# ... more globals
```

**Status**: Unchanged - globals still present  
**Risk**: Makes testing difficult and can lead to subtle bugs. Consider using dependency injection or a proper state container.

#### 3. **Inconsistent Error Handling**
```nim
# scanner.nim:145-148 - Logs errors properly
except CatchableError:
    error "Failed to walk directory", path = currentPath

# scanner.nim:188-189 - Logs errors properly  
except CatchableError:
    error "Failed to walk dynamic directory", base = base

# task.nim:124-125 - Fixed: now uses error level
except CatchableError as e:
    error "Failed to remove directory", path = msg.dir, error = e.msg
```

**Status**: ✅ `scanner.nim` - exceptions now logged at error level without exposing technical details  
**Status**: ✅ `task.nim` - now uses error level for failed clean operations with path context  
**Recommendation**: Use `chronicles` consistently at appropriate log levels and propagate errors where appropriate.

#### 4. **Potential Resource Leaks**
```nim
# task.nim:27-28 - Raw pointer casting (channel properly closed in closeChannel)
task.channel = cast[ptr Channel[Message]](alloc0(sizeof(Channel[Message])))

# fonts.nim:105-107 - Loaded fonts never freed
var LoadedFonts*: array[InterFont, int]  ## Loaded font IDs for each variant

# glfw_nanovg.nim:136-148 - Cursor cache never cleared
var cursorCache: Table[glfwWrapper.CursorShape, glfwWrapper.Cursor]
```

**Status**: 
- ✅ `task.nim` - Channels properly managed with `closeChannel` proc
- ⚠️ `fonts.nim` - Font resources never explicitly freed (NanoVG doesn't provide font deletion API)
- ⚠️ `glfw_nanovg.nim` - Cursor cache persists for app lifetime (GLFW cursors not destroyed, acceptable for single-window app)

#### 5. **UI/UX Issues**
- ✅ **Fixed**: `appVersion` now uses `Version` from `constants.nim` (line 330)
- ✅ **Fixed**: `aboutDialog` is now fully implemented with animation states
- ✅ **Fixed**: `scrollOffset` field removed - no longer in UI type
- **New dialogs added**:
  - `InfoDialog` - Shows project descriptions from README summarization
  - `ConfirmDialog` - Trash confirmation with item details
  - `AboutDialog` - App information with animation

#### 6. **Thread Safety Concerns**
```nim
# task.nim:43-47 - Potential infinite loop if messages flood in
while true:
    let recvResult = task.channel[].tryRecv()
    if not recvResult.dataAvailable:
        break
    msg = recvResult.msg  # msg overwritten each iteration, only last processed
```

#### 7. **Minor Code Quality Issues**
- **Magic numbers**: `10.0 * s`, `20.0 * s`, `34.0 * s` throughout UI code
- **Inconsistent naming**: `app` vs `config.name` in types
- ✅ ~~**Wrong app name in utils.nim**~~ - Already correct, no `initium` found in codebase
- **Backup files present**: `custom_ui.nim.bak`, `fonts.nim.bak`, `ui.nim.bak` should be removed

---

### 🔧 Recommendations

#### High Priority
1. ✅ ~~**Fix error handling** in `scanner.nim` - don't silently swallow exceptions~~
2. ✅ ~~**Remove or implement** the commented-out about dialog functionality~~ - Now fully implemented with animation
3. ✅ ~~**Fix app name** in `utils.nim`~~ - Already correct (`mac_dev_cleaner`), no `initium` found
4. **Delete `.bak` files** from repository - Still present: `custom_ui.nim.bak`, `fonts.nim.bak`, `ui.nim.bak`

#### Medium Priority
1. **Refactor `ui.nim`** - split into smaller modules
2. **Add proper resource cleanup** - especially for cursors and fonts
3. **Use version from constants** instead of hardcoded string
4. **Add scroll functionality** or remove unused `scrollOffset` field

#### Low Priority
1. **Add unit tests** for scanner logic and config parsing
2. **Document the SCfg format** with examples
3. **Consider using a proper ECS or MVC pattern** for UI architecture

---

### 📊 Overall Assessment

| Aspect | Rating | Notes |
|--------|--------|-------|
| Code Organization | ⭐⭐⭐⭐☆ | Good module separation, UI module significantly larger (1602 lines) |
| Type Safety | ⭐⭐⭐⭐⭐ | Excellent use of Nim's type system, case objects well utilized |
| Error Handling | ⭐⭐⭐⭐☆ | `scanner.nim` properly logs errors, `task.nim` still uses debug level |
| Performance | ⭐⭐⭐⭐⭐ | `getattrlistbulk`, threading, and new AI features well done |
| Documentation | ⭐⭐⭐☆☆ | Some inline comments, missing module docs |
| Testability | ⭐⭐⭐☆☆ | Global state makes testing difficult |
| New Features | ⭐⭐⭐⭐⭐ | AI README summarization, confirmation dialogs, improved UX |

**Overall**: Solid codebase with good architectural decisions. UI module has grown significantly with new features (InfoDialog, ConfirmDialog, AboutDialog, AI summarization). Main issues remain the bloated UI module and some resource management concerns. The macOS native integration and new AI features are well-implemented.