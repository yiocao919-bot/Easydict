## 2026-12-26 | 任务：截图工具接入长截图

- **Links:** None
- **Context:** Cursor / Grok 4.7 / macOS 26.6.2 / Xcode 27.2

### 目标

在现有截图工具的选区和工具栏上接入长截图，完成后仍用原来的翻译、保存、取消和完成。

### 关键决策与变更

- 纵向拼接改编自 MIT 许可的 ScrollSnap，保留 Vision 位移估计和像素重叠校验。实时帧用 `CGWindowListCreateImage` 截取覆盖层下方内容，避免提高 macOS 13 部署目标，也不引入辅助功能权限。
- 用户手动滚动。滚动期间覆盖层忽略鼠标，选区露出实时页面，旁边用同一套工具栏只保留取消和完成，尺寸标签显示拼接后的高度。
- 完成后进入审阅：选区内显示拼接结果，工具栏恢复翻译、保存、取消和完成。图上翻译继续交给现有 `CaptureResultWindow`。
- 拼接高度上限 30000 像素。

### 验证

- Debug `build-for-testing` 通过，`Project warnings: 0`；`agent-preflight.py` 全部 PASS/SKIP。
- `ScreenshotScrollStitcherTests` 两个用例通过：向下滚动 24 像素后高度变为 104，静止帧保持原高度。
- 菜单里能看到 Screenshot Tool。启动后系统弹出屏幕录制授权，打开开关需要本机密码，因此选区、滚动拼接、审阅、保存和复制的实机路径未测。

### 后续

- 授予 `Easydict-debug` 屏幕录制后，再实测滚动拼接和审阅工具栏。
