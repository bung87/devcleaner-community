# NSOpenPanel/NSAlert 与 GLFW 事件循环冲突修复

**日期**: 2026-03-05  
**状态**: ✅ 已修复  
**相关文件**: `src/mac_dev_cleaner/dialog_utils.nim`, `src/mac_dev_cleaner.nim`

---

## 问题描述

### 核心问题
**NSOpenPanel/NSAlert 与 GLFW 的事件循环冲突导致崩溃**

在 macOS 上，GLFW 使用 Cocoa 的事件循环来处理窗口事件。当在 GLFW 窗口运行时调用 NSOpenPanel 或 NSAlert 的 `runModal()` 方法时，会与 GLFW 的事件循环产生冲突，导致应用崩溃。

### 崩溃场景
1. 删除 preferences.json 文件（模拟首次启动）
2. 启动应用
3. 应用尝试显示 NSOpenPanel 选择文件夹
4. 崩溃（`EXC_CRASH (SIGABRT)`）

### 根本原因
- GLFW 在 macOS 上会创建一个 `NSApplication` 并运行自己的事件循环
- NSOpenPanel 的 `runModal()` 需要控制事件循环来显示模态对话框
- 两者同时运行时会产生冲突

---

## 已尝试的解决方案

1. **移除 NSAlert，只使用 NSOpenPanel** - 仍然崩溃
2. **在 GLFW 窗口创建之前显示对话框** - 代码已修改，但 `showFullDiskAccessDialog` 仍可能触发

---

## 最终解决方案

### 方案：使用 AppleScript/osascript

使用 `osascript` 命令调用 AppleScript 来显示对话框，**完全绕过 NSOpenPanel/NSAlert 的 runModal**。

**优点**:
- 在单独的进程中运行，不干扰 GLFW 事件循环
- 无需修改 GLFW 初始化顺序
- 代码简单，易于维护

### 实现文件

#### 1. 新建 `src/mac_dev_cleaner/dialog_utils.nim`

```nim
## Dialog utilities that avoid event loop conflicts with GLFW
## Uses AppleScript/osascript instead of NSOpenPanel/NSAlert runModal

import std/[os, osproc, strutils, strformat, sequtils]
import chronicles

proc execOSA*(script: string): tuple[exitCode: int, output: string] =
  ## Execute AppleScript using osascript command
  ## This runs outside of our app's event loop, avoiding conflicts
  let cmd = "osascript -e " & quoteShell(script)
  let (output, exitCode) = execCmdEx(cmd)
  result = (exitCode, output.strip())

proc showFolderSelectionDialog*(): string =
  ## Show folder selection dialog using AppleScript
  ## Returns selected folder path or empty string if cancelled
  
  when not defined(macosx):
    return ""
  
  let script = """
    set homePath to (path to home folder) as string
    try
      set selectedFolder to choose folder with prompt "Select a folder to scan for development cache files:" default location (path to home folder)
      return POSIX path of selectedFolder
    on error
      return ""
    end try
  """
  
  let (exitCode, output) = execOSA(script)
  
  if exitCode == 0 and output.len > 0:
    info "User selected folder via AppleScript", path = output
    return output
  else:
    info "User cancelled folder selection or error occurred"
    return ""

proc showFullDiskAccessDialog*() =
  ## Show Full Disk Access dialog using AppleScript
  
  when not defined(macosx):
    return
  
  let script = """
    set dialogResult to display dialog "Mac Dev Cleaner needs Full Disk Access to scan your home directory for development cache files. Please grant access in System Settings > Privacy & Security > Full Disk Access." buttons {"Cancel", "Open System Settings"} default button "Open System Settings" with icon caution
    if button returned of dialogResult is "Open System Settings" then
      return "open"
    else
      return "cancel"
    end if
  """
  
  let (exitCode, output) = execOSA(script)
  
  if exitCode == 0 and output == "open":
    discard execOSA("open location \"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles\"")
```

#### 2. 修改 `src/mac_dev_cleaner/bookmark_utils.nim`

- 移除 `showFolderSelectionDialog` 的 NSOpenPanel 实现
- 改为从 `dialog_utils` 导入

#### 3. 修改 `src/mac_dev_cleaner/macos_utils.nim`

- 移除 `showFullDiskAccessDialog` 的 NSAlert 实现
- 改为从 `dialog_utils` 导入

#### 4. 修改 `src/mac_dev_cleaner.nim`

```nim
import mac_dev_cleaner/[constants, ui, utils, user_prefs, macos_utils, dialog_utils]
```

---

## 其他考虑过的方案

| 方案 | 优缺点 | 结论 |
|------|--------|------|
| **GLFW 原生文件对话框扩展** | 需要第三方库，增加依赖 | ❌ 未采用 |
| **异步/非模态 NSOpenPanel** | 需要大量修改 UI 架构 | ❌ 未采用 |
| **应用启动前处理文件夹选择** | 治标不治本，`showFullDiskAccessDialog` 仍有问题 | ⚠️ 部分采用 |
| **命令行/AppleScript** | 绕过事件循环，简单有效 | ✅ 采用 |
| **UI 内实现文件夹选择界面** | 开发成本高，用户体验差 | ❌ 未采用 |

---

## 测试验证

### 测试场景
1. ✅ 首次启动，删除 preferences.json
2. ✅ 显示文件夹选择对话框（AppleScript）
3. ✅ 选择文件夹后正常创建 GLFW 窗口
4. ✅ 再次启动，正常加载配置

### 日志位置
```
~/Library/Logs/MacDevCleaner/mac_dev_cleaner.log
```

---

## 后续注意事项

1. **AppleScript 依赖**: 需要用户系统支持 osascript（默认都有）
2. **本地化**: AppleScript 对话框目前为英文，如需多语言需要额外处理
3. **权限**: osascript 运行不需要额外权限
