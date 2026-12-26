## 2026-12-26 | 任务：截图工具第一步选区与工具栏

- **Links:** None
- **Context:** Cursor / Grok 4.7 / macOS 26.6.2 / Xcode 27.2

### 目标

在保留现有划词翻译和图上翻译的前提下，为 Easydict 增加独立截图工具的第一步：选区、尺寸和可用操作。

### 关键决策与变更

- 新工具与现有 `Screenshot.startCapture` 分开，避免改动截图翻译、静默 OCR 和图上翻译的选区即截取流程。
- 复用多屏覆盖层、`CGDisplayCreateImage`、Esc 键盘过滤和 `CGWindowListCopyWindowInfo`。新快捷键默认留空。
- 工具栏只放已接通的图上翻译、保存、取消、完成。图上翻译把选区图交给现有 `CaptureResultWindow`，不重写翻译。
- 未完成的标注、长截图和贴图按钮不显示。

### 验证

- Debug `build-for-testing` 通过，`Project warnings: 0`；`agent-preflight.py` 全部 PASS/SKIP。
- 菜单出现 Screenshot Tool；设置页新增空快捷键，原有截图相关快捷键未改。
- 无屏幕录制权限时，截图工具与原有截图翻译、图上翻译都停在权限请求/提示。
- 本机只有一块 1280×800、scale 1 的显示器，且无法在无密码的情况下授予屏幕录制，因此选区、工具栏、保存、复制和图上翻译实机路径未测。

### 后续

- 等试用后再做标注编辑；长截图和贴图仍留到第三步。
