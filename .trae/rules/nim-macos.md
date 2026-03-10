---
alwaysApply: false
description: nanovg Retina 屏幕完美方案总结：

1. 使用 beginFrame （framebuffer 尺寸 + pixelRatio）- 利用高 DPI
2. 所有布局计算使用 framebuffer 尺寸 （实际像素）
3. 所有尺寸常量乘以 pixelRatio - 保持视觉一致性
4. 鼠标坐标乘以 pixelRatio - 正确映射到高分辨率坐标系

这样在 Retina 屏幕上：

- 文字和线条会利用高 DPI 显示清晰
- 所有元素尺寸保持一致
- 鼠标交互正常工作
---

---
alwaysApply: false
description: macos app 技术栈

使用nimble 包:

"glfw" 是一个跨平台的 OpenGL 窗口库，用于创建窗口和处理输入事件。
"nanovg" 是一个用于绘制矢量图形的库，支持 Retina 屏幕。
"darwin" 是一个绑定到 MacOS 和 iOS 原生框架的库，用于实现 macos specific 功能。

---

---
alwaysApply: false
description: darwin 基础知识
darwin is a collection of bindings to MacOS and iOS native frameworks
可以用 darwin 的 `$$` 宏来转换字符串为 selector
可以用 darwin 的 `@` 宏来转换字符串为 NSString
如果遇到darwin 尚未实现的功能，需要新建nim文件来完成绑定，使用 `{.objc: "selector:".}` pragma 来定义方法。
绑定示例：
```nim
import darwin/objc/runtime
import darwin/app_kit/nsopenpanel
import darwin/foundation/nsurl
import darwin/foundation/nsstring

type
  NSOpenPanel* = ptr object of NSSavePanel

proc openPanel*(self: typedesc[NSOpenPanel]): NSOpenPanel {.objc.}
proc setMessage*(self: NSOpenPanel, message: NSString) {.objc: "setMessage:".}
proc runModal*(self: NSOpenPanel): int {.objc: "runModal", discardable.}
```
新的绑定需要参考`darwin`的风格，如新的类型大多数是`ptr object`类型，接口需要对比本地的apple development toolkit里的头文件来实现。
---


---
alwaysApply: false
description: nimble 包的安装路径在 $HOME/.nimble/pkgs2/
---

---
alwaysApply: false
description: 日志使用chronicles 库
chronicles 的第一个参数是静态字符串，用于标识日志主题
不要在非debug日志中输出技术细节, 特别是错误详细信息
---


---
alwaysApply: false
description: 错误处理
不要有bare exception, nim 基础的错误类型是 `CatchableException`
---

---
alwaysApply: false
description: 技术上的参考项目在 `/Users/bung/nim-works/crown_excel`
---

---
alwaysApply: false
description: 测试文件放在`./tests` 目录下， 测试数据文件放在`tests/testdata`
测试文件的文件名应该以`t`开头，非测试文件的文件名不要以`t`开头.
当测试文件需要用到测试数据文件路径时，使用`currentSourcePath` 来相对测试文件路径获取.
验证单个测试文件时使用`nim c -r` 加文件路径即可，不要使用`nimble test`.
---

---
alwaysApply: false
description: 代码注释不要有单元注释，不要有连续行的注释
---

---
alwaysApply: false
description: 代码注释不要有单元注释，不要有连续行的注释
---

---
alwaysApply: true
description: Rule: Do not define large data structures as value objects.

- Use `ref object` for most user-defined types.
- Use plain `object` only for small, immutable value types.

For tables:
- Prefer `TableRef[A, B] = ref Table[A, B]` when the table is stored or passed between components.

---

---
alwaysApply: false
description: 文字的渲染
`measureText` 函数用于测量文本的宽度
`drawText` 函数用于绘制文本
`drawTextCentered` 函数用于绘制居中的文本
---

---
alwaysApply: true
description: 日志位置 `~/Library/Logs/DevCleaner/devcleaner.log`
---
