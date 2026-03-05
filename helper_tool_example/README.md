# Mac Dev Cleaner - App Store 上架方案

## 架构选择

### 方案 1: 简单版（推荐先尝试）

**仅扫描用户选择的文件夹，不直接删除**

```
用户选择文件夹 → Sandboxed App 扫描 → 显示结果 → 用户手动删除
```

**优点**：
- 完全在 Sandbox 内，无需 Helper Tool
- 开发周期短（1-2 周）
- 符合 App Store 审核标准

**缺点**：
- 用户体验稍差（需要手动删除）
- 只能访问用户明确选择的文件夹

**实现要点**：
1. 使用 `NSOpenPanel` 让用户选择要扫描的文件夹
2. 创建安全作用域书签 (Security-Scoped Bookmarks) 保存访问权限
3. 扫描这些文件夹及其子目录
4. 提供 "在 Finder 中显示" 按钮

---

### 方案 2: 完整版（Helper Tool）

**Sandboxed UI + 非 Sandbox Helper**

```
Sandboxed App (UI) ← XPC → Helper Tool (文件操作)
```

**优点**：
- 完整的清理功能
- 最佳用户体验
- 类似 CleanMyMac X、DaisyDisk

**缺点**：
- 开发复杂度高（2-4 周）
- 审核可能被拒（需要充分解释为什么需要此架构）
- Helper Tool 更新机制复杂

---

## Helper Tool 技术实现

### 1. 项目结构

```
Mac Dev Cleaner/
├── Mac Dev Cleaner.app/          # Main app (Sandboxed)
│   ├── Contents/
│   │   ├── MacOS/
│   │   │   └── mac_dev_cleaner   # Main executable
│   │   └── Library/
│   │       └── LaunchServices/
│   │           └── com.bung.macdevcleaner.helper  # Helper Tool
│   └── ...
└── ...
```

### 2. 安装 Helper Tool

Helper Tool 需要在首次启动时安装到系统：

```objc
// 使用 SMJobBless API 安装 Helper
// 需要 Helper 单独签名并有特定的 Info.plist
```

### 3. XPC 通信

```nim
# 主应用 (Sandboxed)
let connection = NSXPCConnection(machServiceName: "com.bung.macdevcleaner.helper")
connection.remoteObjectInterface = NSXPCInterface(interfaceWithProtocol: HelperProtocol)
connection.resume()

# 调用 Helper
let proxy = connection.remoteObjectProxy as HelperProtocol
proxy.scanDirectory("~/.cache") { results in
    // 处理结果
}
```

### 4. 签名配置

**主应用 Entitlements** (`app.entitlements`):
```xml
<key>com.apple.security.app-sandbox</key>
<true/>
<key>com.apple.security.files.user-selected.read-write</key>
<true/>
<key>com.apple.security.temporary-exception.mach-lookup.global-name</key>
<array>
    <string>com.bung.macdevcleaner.helper</string>
</array>
```

**Helper Tool Entitlements** (`helper.entitlements`):
```xml
<!-- Helper Tool 不需要 Sandbox -->
<!-- 但需要 Hardened Runtime -->
<key>com.apple.security.cs.allow-jit</key>
<true/>
```

---

## 推荐路径

### 阶段 1: 快速上架（方案 1 简化版）

1. **限制功能范围**：
   - 只允许用户选择文件夹
   - 显示扫描结果
   - 提供 "Reveal in Finder" 按钮

2. **提交审核**：
   - 说明应用需要访问用户文件进行扫描
   - 强调用户完全控制（选择文件夹 + 手动删除）

3. **预期时间**：1-2 周开发 + 1 周审核

### 阶段 2: 迭代增强（如果审核通过）

1. 添加更多扫描配置
2. 优化 UI/UX
3. 收集用户反馈

### 阶段 3: 完整功能（Helper Tool）

1. 开发 Helper Tool
2. 实现 XPC 通信
3. 重新提交审核

---

## App Store 审核注意事项

### 常见问题

1. **"为什么需要访问这些文件夹？"**
   - 明确说明：用户选择要清理的开发缓存目录
   - 提供清晰的 UI 提示

2. **"是否会误删重要文件？"**
   - 只针对已知开发缓存目录（node_modules, .cargo, 等）
   - 提供预览功能
   - 使用 Trash（可恢复）而非永久删除

3. **"为什么不使用 Sandbox？"**
   - 如果必须用 Helper Tool，解释功能必要性
   - 强调 Helper 只执行必要的文件操作

### 提高通过率技巧

1. **首次启动引导**：
   - 清晰解释应用功能
   - 让用户主动选择要扫描的目录
   - 不要默认扫描整个 home 目录

2. **权限申请时机**：
   - 按需申请，不要一次性申请所有权限
   - 解释为什么需要每个权限

3. **提供演示视频**：
   - 审核时上传演示视频
   - 展示完整的工作流程

---

## 参考应用

- **DaisyDisk** - 磁盘分析工具，Sandbox + 用户选择
- **CleanMyMac X** - 系统清理，非 App Store 分发
- **Disk Diag** - 简单清理工具，App Store 版本

---

## 决策时间

**您希望采用哪个方案？**

- **方案 1（推荐）**：快速上架，1-2 周完成
- **方案 2（完整）**：2-4 周开发，审核风险较高

我可以帮您实现选定的方案。
