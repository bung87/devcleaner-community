完美方案总结：

1. 使用 beginFrame （framebuffer 尺寸 + pixelRatio）- 利用高 DPI
2. 所有布局计算使用 framebuffer 尺寸 （实际像素）
3. 所有尺寸常量乘以 pixelRatio - 保持视觉一致性
4. 鼠标坐标乘以 pixelRatio - 正确映射到高分辨率坐标系

这样在 Retina 屏幕上：

- 文字和线条会利用高 DPI 显示清晰
- 所有元素尺寸保持一致
- 鼠标交互正常工作