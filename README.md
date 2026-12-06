# SnapFlow

轻量、零第三方依赖的原生 macOS 窗口分屏与 AltTab 风格缩略图窗口切换工具（纯 Swift / AppKit）。

## 功能特点

- **14 项窗口分屏快捷键**（支持自定义录制、冲突检测与一键恢复默认）：
  - 基础：`居中 ⌥⌘C`、`最大化 ⌥⌘F`
  - 半屏：`左半屏 ⌥⌘←`、`右半屏 ⌥⌘→`、`上半屏 ⌥⌘↑`、`下半屏 ⌥⌘↓`
  - 三分屏：`上一个三分屏 ⌃⌥←`、`下一个三分屏 ⌃⌥→`、`前三分之二 ⌃⌘←`、`后三分之二 ⌃⌘→`
  - 四分角：`左上 ⌥⌘U`、`右上 ⌥⌘I`、`左下 ⌥⌘J`、`右下 ⌥⌘K`
- **AltTab 风格窗口预览切换**：
  - 支持自定义触发按键（默认 `⌥ + Tab`，可切换为 `⌘ + Tab` 或 `⌃ + Tab`）。
  - 基于 `ScreenCaptureKit` 异步捕获实时窗口缩略图，支持 `70%`–`200%` 浮窗缩放与自动列数适配。
  - 支持卡片右上角 `×` 或按 `W` 直接关闭窗口、方向键/`Tab` 选择、松键立即切换聚焦。
- **标配体验**：
  - 隐藏 Dock 图标，支持隐藏顶部菜单栏图标（再次打开 `SnapFlow.app` 或浮窗中按 `⌘,` 可重新唤出设置）。
  - 用户级 LaunchAgent 开机自启。
  - 基于 GitHub Releases `latest.json` 的自动更新（校验 SHA256、`codesign` 与 Bundle ID 后原子替换重启）。

## 让 AI 一键安装并启动（新电脑）

直接把下面这句话发给新电脑上的 AI 即可自动完成下载、校验、安装与启动：

> 帮我安装并启动 macOS 应用 SnapFlow：从 https://github.com/vancats/van-snapflow/releases/latest/download/latest.json 获取最新版本的 `zipUrl` 和 `sha256`，下载并校验 SHA256 后解压出 `SnapFlow.app` 安装到 `/Applications/SnapFlow.app`，执行 `xattr -cr /Applications/SnapFlow.app` 清除隔离属性并刷新 LaunchServices 后打开运行；启动后提示我在「系统设置 → 隐私与安全性」中开启「辅助功能」和「屏幕录制」权限。

## 权限说明

- **首次安装**需在「系统设置 → 隐私与安全性」中勾选 **辅助功能**（窗口分屏、精准切窗与关闭窗口）和 **屏幕录制**（显示实时窗口缩略图）。
- 正式发布包使用固定代码签名证书签名，**后续自动更新无需重新授权**。

## 本地构建与发版

```bash
# 运行自测并打包 .app 与 .zip（若本机存在 "VanCats Local Sign" 证书会自动使用，否则回退 ad-hoc）
./scripts/build.sh --self-test --zip

# 发布新版本到 GitHub Releases
./scripts/release.sh 0.1.2 "更新说明"
```

配置文件位置：`~/Library/Application Support/SnapFlow/settings.json`
