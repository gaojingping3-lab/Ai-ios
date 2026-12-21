# GhostAgent (iOS Rootless AI Screen Agent MVP)

精简版越狱 iOS 15/16+ Rootless AI 自动操控插件，默认对接 DeepSeek 视觉模型 (`deepseek-flash`)。

## 功能
- **悬浮球 HUD**：可拖动，点开输入自然语言指令，运行中自动变成红色「停止」急停按钮。
- **截屏压缩**：自动缩放到最长边 800px、JPEG 65% 转 base64 发送，不写入相册。
- **系统级触控**：通过动态加载 `IOKit` `IOHIDEvent` 下发全局点击与滑动，支持剪贴板粘贴输入与返回主屏幕。
- **设置页**：支持自定义 `Base URL`、`API Key`、`Model`、最大步数和步骤间隔。

## 编译
直接推送到 GitHub 仓库并运行 `.github/workflows/build.yml` 即可在 macOS Actions 中打包出 Rootless `.deb`。
