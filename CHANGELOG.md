# Changelog

本项目的重要变更记录在此文件中。格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 `主版本.次版本.修订版本`。

GitHub Release 说明由 `.github/scripts/prepare_release.py` 从对应版本小节自动提取，并在末尾追加安装包下载与安装说明。

## [Unreleased]

## [1.1.1] - 2026-12-27

### 构建与发布
- 新增 GitHub Actions Release 工作流：推送 `v*.*.*` 注解标签（或手动运行工作流指定标签）自动在 `fedora:45` 与 `ubuntu:26.10` 容器中并行构建 RPM 和 DEB，并创建或更新 GitHub Release。
- Release 版本与各打包元数据（Meson、`phone-paste.spec`、`debian/changelog`、`CHANGELOG.md`）自动做一致性检查，标签必须是注解标签。
- GitHub Release 自动附带云端构建的 Fedora RPM、Ubuntu DEB 和 `SHA256SUMS`；仓库不再跟踪本地预编译安装包（`*.rpm`、`*.deb` 已进 `.gitignore`），本地只保留最新一份 RPM 便于直接安装。
- README 的 RPM / DEB 徽章改为指向 `releases/latest/download/` 下的固定文件名，不再指向仓库根目录的本地包。

## [1.1.0] - 2026-12-25

### 新增
- 接入 gettext 多语言：简体中文、英语、法语、德语、日语、韩语，覆盖桌面窗口、命令行、桌面通知、手机网页与接口提示。
- 手机网页按 `Accept-Language`（含 q 权重）自动选择语言，并支持页面第一行点击国旗手动切换；`?lang=` 可强制指定语言。
- 新增 Ubuntu 26.10（amd64）DEB 打包（`debian/`），运行依赖自动带入 `libqrcodegen1`、`libgtk-4-1`、`zip`、`wl-clipboard`、`libnotify-bin`、`iproute2`。

### 改进与修复
- 网页语言选择从下拉框改为第一行可点击国旗条，与 Vector Mark 的 README 风格保持一致。

## [1.0.0] - 2026-12-25

### 新增
- 首个 Vala + GTK4 版本，从 `phone_paste.py` 移植：局域网 HTTP 服务 + 一次性随机 token 校验、libqrcodegen 绘制矢量二维码、二维码下方可选中复制的 URL 与「复制」按钮，正常运行终端无输出。
- 手机浏览器向电脑粘贴文本（写 PRIMARY 选区并注入鼠标中键，不污染 CLIPBOARD）、多文件上传到下载目录、读取并下载电脑剪贴板文本或文件（单个下载或 ZIP 打包）。
- 输入注入优先内置 `/dev/uinput` 虚拟键盘/鼠标，不可用时退回 `ydotool`；下载目录遵循 XDG 配置，重名自动追加 `-1` 后缀，上传成功发送桌面通知。
- Fedora RPM 打包（`phone-paste.spec`，`libqrcodegen` 内置二维码绘制）。
