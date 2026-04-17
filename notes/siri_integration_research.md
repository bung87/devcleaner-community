# Siri 集成调研

调研时间: 2026-03-11

## 目标
让 Siri 能够调用 DevCleaner 应用执行扫描和清理操作。

## 方案对比

### 方案 1: Shortcuts (推荐)

**实现方式:**
- 在 Shortcuts 应用中创建快捷指令
- 使用 "Run Shell Script" 动作调用应用
- 对 Siri 说出快捷指令名称即可执行

**优点:**
- 实现最简单，5分钟搞定
- 不需要修改代码
- 用户可自定义语音命令

**缺点:**
- 不是原生 Siri 体验
- 需要用户手动创建 Shortcuts

**示例命令:**
```bash
/Users/bung/nim-works/devcleaner/src/devcleaner.out --scan
```

---

### 方案 2: 自定义 URL Scheme

**实现方式:**
1. 在 Info.plist 中注册 URL Scheme (如 `devcleaner://`)
2. 应用实现 `application(_:open:)` 处理 URL
3. Shortcuts 通过 "Open URL" 动作调用

**优点:**
- 比 Shell Script 更优雅
- 可以传递参数 (如 `devcleaner://scan?app=node`)
- 其他应用也可以调用

**缺点:**
- 需要修改代码和 Info.plist
- 仍然依赖 Shortcuts 作为中间层

**需要修改的文件:**
- `build/macos/Release/DevCleaner.app/Contents/Info.plist`
- 主应用入口处理 URL 打开事件

---

### 方案 3: SiriKit Intent (最原生)

**实现方式:**
1. 创建 Intent Extension Target
2. 定义自定义 Intent (ScanCacheIntent, CleanCacheIntent)
3. 实现 IntentHandler 处理 Siri 请求
4. 通过 App Groups 或 XPC 与主应用通信

**优点:**
- 原生 Siri 体验
- 支持自然语言理解
- 可以显示自定义响应界面

**缺点:**
- 实现复杂，需要创建 Extension
- 需要处理进程间通信
- 需要 Swift/Objective-C 代码

**核心组件:**
```swift
// IntentDefinition 定义
Intent: ScanCacheIntent
- Title: "扫描缓存"
- Description: "扫描开发缓存文件"
- Response: success/failure

Intent: CleanCacheIntent
- Title: "清理缓存"
- Parameters: appName (可选)
- Response: confirm/success/failure
```

**通信方案:**
- **App Groups**: 通过共享 UserDefaults 传递简单指令
- **XPC Service**: 更可靠的进程间通信

---

## 推荐方案

**第一阶段: Shortcuts + URL Scheme**
- 快速实现，满足基本需求
- 用户可以立即使用

**第二阶段: SiriKit Intent (可选)**
- 如果用户量大，追求原生体验
- 投入更多开发资源

---

## 下一步行动

1. [ ] 在 Info.plist 中添加 URL Scheme 支持
2. [ ] 实现应用内 URL 处理逻辑
3. [ ] 创建 Shortcuts 快捷指令模板
4. [ ] 更新用户文档说明 Siri 使用方法

---

## 参考文档

- [SiriKit Documentation](https://developer.apple.com/documentation/sirikit)
- [App Extensions](https://developer.apple.com/app-extensions/)
- [Custom URL Schemes](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)
