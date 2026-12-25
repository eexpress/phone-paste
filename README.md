# phone-paste（Vala / GTK4 版）

从 `~/bin/phone_paste.py` 移植的 Vala 实现。GTK4 桌面窗口用 libqrcodegen 库绘制矢量二维码，二维码下方显示可鼠标选中复制的 URL 和「复制」按钮；正常运行终端无输出。

## 功能

- 局域网 HTTP 服务 + 一次性随机 token 校验（`--port` 默认 8765，`--host` 默认 `0.0.0.0`）。
- 文本粘贴到电脑（写 PRIMARY 选区，不污染 CLIPBOARD）、可选“发送后回车 / 发送后清空”、多文件上传到本机下载目录、获取电脑剪贴板（文本回填输入框；文件/目录单个下载或 ZIP 打包下载）。
- 输入注入：优先内置 `/dev/uinput` 虚拟键盘/鼠标，不可用时退回 `ydotool`；权限缺失时按 `--no-fix` 控制是否自动修复。
- 下载目录遵循 XDG / `~/.config/user-dirs.dirs`（含 `~/下载` 回退），重名自动追加 `-1` 后缀，上传成功发送桌面通知。

## 依赖

- 构建：`valac`、`meson`、`ninja`、GTK4 / GIO 开发包、`libqrcodegen-devel`（提供 `qrcodegen/qrcodegen.h` 与 `qrcodegen.pc`）
- 运行：`libqrcodegen`（库）、`zip`（多文件打包）、`wl-copy` / `wl-paste`（Wayland 下读写 PRIMARY 与剪贴板）、`notify-send`
