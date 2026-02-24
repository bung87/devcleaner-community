Code Review: mac_dev_cleaner

### Project Overview
A macOS GUI application for cleaning development cache files. Uses **GLFW + NanoVG** for cross-platform rendering with **native macOS integrations** (NSToolbar, NSFileManager, NSSound).

### Architecture Summary
| Module | Purpose | Lines |
|--------|---------|-------|
| `mac_dev_cleaner.nim` | Entry point | 28 |
| `types.nim` | Core type definitions | 137 |
| `constants.nim` | Compile-time constants | 47 |
| `config_parser.nim` | SCfg format parser | 215 |
| `ui.nim` | Main UI rendering & logic | 755 |
| `task.nim` | Async task management | 158 |
| `scanner.nim` | File system scanning | 287 |
| `theme.nim` | Dark/light theming | 126 |
| `disk_info.nim` | Disk space info | 26 |
| `filesize.nim` | Human-readable sizes | 36 |
| `utils.nim` | Utility functions | 77 |
| `glfw_nanovg.nim` | GLFW/NanoVG wrapper | 492 |
| `native_toolbar.nim` | macOS NSToolbar | 269 |
| `fonts.nim` | Font loading | 115 |
| `sound.nim` | macOS sound effects | 21 |
| `nsfilemanager.nim` | Trash functionality | 25 |
| `getattrlistbulk.nim` | High-performance directory scanning | 195 |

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
# ui.nim:224-226
var gUIInstance: UI = nil  # Global reference for toolbar callbacks

# glfw_nanovg.nim:87
var gWindowTable*: Table[glfwWrapper.Window, GNVGWindow]  # Global window registry

# native_toolbar.nim:17-26
var gScanCallback: pointer = nil
var gCleanCallback: pointer = nil
# ... more globals
```

**Risk**: Makes testing difficult and can lead to subtle bugs.

#### 3. **Inconsistent Error Handling**
```nim
# scanner.nim:126-130 - Silent failure
except CatchableError:
    discard  # Silently ignores directory walk errors

# task.nim:124-125 - Debug only
except CatchableError:
    debug "Failed to remove directory"
```

**Recommendation**: Use `chronicles` consistently and propagate errors where appropriate.

#### 4. **Potential Resource Leaks**
```nim
# task.nim:27-28 - Raw pointer casting
task.channel = cast[ptr Channel[Message]](alloc0(sizeof(Channel[Message])))

# fonts.nim:88-90 - Loaded fonts never freed
var LoadedFonts*: array[InterFont, int]

# glfw_nanovg.nim:136-148 - Cursor cache never cleared
var cursorCache: Table[glfwWrapper.CursorShape, glfwWrapper.Cursor]
```

#### 5. **UI/UX Issues**
- **Hardcoded version** (`ui.nim:257`): `appVersion: "1.0.0"` - should be derived from `constants.nim`
- **Dead code**: `aboutDialog` is defined but commented out in draw loop
- **Unused scroll offset**: `scrollOffset` field exists but not used for actual scrolling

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
- **Wrong app name in utils.nim:69**: `"initium"` should be `"mac_dev_cleaner"`
- **Backup files present**: `custom_ui.nim.bak`, `fonts.nim.bak`, `ui.nim.bak` should be removed

---

### 🔧 Recommendations

#### High Priority
1. **Fix error handling** in `scanner.nim` - don't silently swallow exceptions
2. **Remove or implement** the commented-out about dialog functionality
3. **Fix app name** in `utils.nim` line 69 (`initium` → `mac_dev_cleaner`)
4. **Delete `.bak` files** from repository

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
| Code Organization | ⭐⭐⭐⭐☆ | Good module separation, UI module too large |
| Type Safety | ⭐⭐⭐⭐⭐ | Excellent use of Nim's type system |
| Error Handling | ⭐⭐⭐☆☆ | Inconsistent, some silent failures |
| Performance | ⭐⭐⭐⭐⭐ | `getattrlistbulk`, threading well done |
| Documentation | ⭐⭐⭐☆☆ | Some inline comments, missing module docs |
| Testability | ⭐⭐⭐☆☆ | Global state makes testing difficult |

**Overall**: Solid codebase with good architectural decisions. The main issues are the bloated UI module and some resource management concerns. The macOS native integration is well-implemented.