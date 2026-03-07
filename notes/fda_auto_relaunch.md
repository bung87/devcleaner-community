# Full Disk Access 自动重启机制

## 概述

当用户在 macOS 系统设置中授予 DevCleaner "Full Disk Access" 权限后，应用会自动检测并重启，以便新权限立即生效。

## 实现原理

### 1. 启动时记录初始状态

在 `newUI()` 中，应用启动时立即检查并记录当前的 FDA 权限状态：

```nim
result.fdaInitiallyGranted = hasFullDiskAccess()
```

### 2. 定时检查机制

主循环中每秒调用一次 `checkAndRelaunchIfFDAGranted()`：

```nim
proc checkAndRelaunchIfFDAGranted(ui: UI) =
  let currentTime = cpuTime()
  if currentTime - ui.lastFDACheckTime >= ui.fdaCheckInterval:  # 1秒间隔
    ui.lastFDACheckTime = currentTime
    ui.fdaCheckCount.inc
    # 跳过第1次检查（启动延迟），从第2秒开始检测
    if ui.fdaCheckCount > 1 and not ui.fdaInitiallyGranted:
      if hasFullDiskAccess():
        # 权限被授予，重启应用
```

### 3. 重启逻辑

当检测到权限从"拒绝"变为"授予"时：

1. 记录日志：`"Full Disk Access granted, relaunching app"`
2. 获取应用路径：`getAppPath()` - 遍历目录结构找到 .app 包中的可执行文件
3. 启动新实例：`startProcess(appPath)`
4. 关闭当前窗口：`ui.window.setShouldClose(true)`

### 4. 防止频繁重启

- `fdaInitiallyGranted`：记录启动时的权限状态，避免已有权限时重复重启
- `fdaCheckCount > 1`：跳过第1次检查，给系统足够时间初始化

## 相关代码位置

- **UI 类型定义**: `src/devcleaner/ui.nim` (第72-74行)
- **初始化**: `src/devcleaner/ui.nim` `newUI()` (第378-382行)
- **检查逻辑**: `src/devcleaner/ui.nim` `checkAndRelaunchIfFDAGranted()` (第1092-1110行)
- **获取应用路径**: `src/devcleaner/macos_utils.nim` `getAppPath()` (第168-193行)

## 用户体验

- 用户授予权限后约 1-2 秒，应用自动重启
- 重启后新权限立即生效，无需手动重新打开应用
- 如果应用启动时已有权限，不会触发重启
