# SnapFlow

零依赖 macOS 原生 Swift/AppKit 窗口分屏与 AltTab 风格缩略图窗口切换工具。

## 功能

- **14 项窗口分屏快捷键**（支持自定义录制、冲突检测与恢复默认）：
  - 居中 `⌥⌘C` / 最大化 `⌥⌘F`
  - 半屏：左 `⌥⌘←` / 右 `⌥⌘→` / 上 `⌥⌘↑` / 下 `⌥⌘↓`
  - 三分屏：下一个三分屏 `⌃⌥→` / 上一个三分屏 `⌃⌥←` / 前三分之二 `⌃⌘←` / 后三分之二 `⌃⌘→`
  - 四分角：左上 `⌥⌘U` / 右上 `⌥⌘I` / 左下 `⌥⌘J` / 右下 `⌥⌘K`
- **AltTab 风格窗口预览切换（`⌥ + Tab` / `⌥ + ⇧ + Tab`）**：
  - 高对比度自适应深/浅色浮窗，基于 ScreenCaptureKit 异步捕获实时窗口缩略图。
  - 支持松开 `⌥` 立即聚焦目标窗口、方向键选择、`Esc` 取消、`⌘,` 打开设置。
- **标配能力**：
  - 隐藏 Dock 图标，支持隐藏顶部菜单栏图标（再次打开 `.app` 或浮窗内 `⌘,` 保底唤出设置）。
  - 用户级 LaunchAgent 开机自启（`KeepAlive: { SuccessfulExit: false }`）。
  - 基于 GitHub Releases `latest.json` 的 SHA256 + codesign + Bundle ID 校验自动更新。

## 构建与自测

```bash
./scripts/build.sh --self-test --zip
```

产物位于 `dist/SnapFlow.app` 与 `dist/SnapFlow.zip`。
