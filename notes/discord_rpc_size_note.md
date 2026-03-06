# Discord Rich Presence 大小显示说明

## 现象
扫描和清理时显示的大小可能不一致：
- 扫描：`🗑️ Found 4 items` / `Size: 404.21 MB`
- 清理：`🧹 Cleaned node` / `Freed 87.64 MB`

## 原因
这是预期行为，原因如下：

1. **扫描大小** (`msg.total`): 扫描时计算的所有找到的文件/目录的总大小
2. **清理大小** (`state.total`): 实际成功移动到废纸篓的文件大小

### 差异来源
- 某些目录可能在扫描后、清理前已被删除
- `moveToTrash()` 可能因权限或其他原因失败
- 扫描和清理之间存在时间差，文件状态可能变化

## 代码位置
- 扫描状态更新：`src/devcleaner/ui.nim:305`
- 清理状态更新：`src/devcleaner/ui.nim:236`
- 清理大小计算：`src/devcleaner/task.nim:120-126`

## 结论
大小不一致是正常且预期的，反映了实际清理成功的文件大小。
