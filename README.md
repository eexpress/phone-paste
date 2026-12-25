# phone-paste（Vala / GTK4 版）

从 `~/bin/phone_paste.py` 移植的 Vala 实现。GTK4 桌面窗口用 libqrcodegen 库绘制矢量二维码，二维码下方显示可鼠标选中复制的 URL 和「复制」按钮；正常运行终端无输出。

## 功能

- 局域网 HTTP 服务 + 一次性随机 token 校验（`--port` 默认 8765，`--host` 默认 `0.0.0.0`）。
- 手机网页与原脚本完全相同：文本粘贴到电脑（写 PRIMARY 选区，不污染 CLIPBOARD）、可选“发送后回车 / 发送后清空”、多文件上传到本机下载目录、获取电脑剪贴板（文本回填输入框；文件/目录单个下载或 ZIP 打包下载）。
- 输入注入：优先内置 `/dev/uinput` 虚拟键盘/鼠标，不可用时退回 `ydotool`；权限缺失时按 `--no-fix` 控制是否自动修复。
- 下载目录遵循 XDG / `~/.config/user-dirs.dirs`（含 `~/下载` 回退），重名自动追加 `-1` 后缀，上传成功发送桌面通知。
- 窗口固定宽 272（`resizable=false`），二维码区 `QrArea` 固定 248×248 正方形（上、左、右各留 12px 等距白边，内部按行合并色块画满），下方为无边框纯文本 URL（`Gtk.Label` `selectable=true`、`width_chars=18`）与图标复制按钮 `edit-copy-symbolic`；关闭窗口即停止服务并销毁虚拟输入设备。

## 依赖

- 构建：`valac`、`meson`、`ninja`、GTK4 / GIO 开发包、`libqrcodegen-devel`（提供 `qrcodegen/qrcodegen.h` 与 `qrcodegen.pc`）
- 运行：`libqrcodegen`（库）、`zip`（多文件打包）、`wl-copy` / `wl-paste`（Wayland 下读写 PRIMARY 与剪贴板）、`notify-send`

## 编译与运行

```bash
meson setup build
meson compile -C build

./build/phone-paste                  # 启动二维码窗口与 HTTP 服务
./build/phone-paste --port 8765      # 指定端口
./build/phone-paste --selftest       # 自检 uinput 设备与按键注入
./build/phone-paste --no-fix         # 不自动 sudo 修复 uinput 权限
./build/phone-paste --print-udev     # 打印 uinput udev 规则与修复命令
```

安装到系统（可选）：

```bash
sudo dnf install libqrcodegen-devel
sudo meson install -C build
```

## 源码结构

| 文件 | 用途 |
| --- | --- |
| `src/main.vala` | 程序入口与 GTK4 窗口：解析 `--port` / `--host` / `--selftest` / `--no-fix` / `--print-udev` 参数，启动 HTTP 服务与 uinput 注入器，生成二维码矩阵并显示窗口（二维码 + 纯文本 URL + 图标复制按钮）。 |
| `src/qr.vala` | 调用 `libqrcodegen`（经 `vapi/qrcodegen.vapi`）把 URL 编码成二维码矩阵 `QrMatrix`；`QrArea` 继承 `Gtk.DrawingArea` 用 Cairo 按行合并色块矢量绘制。 |
| `src/server.vala` | `HttpServer`：基于 `Gio.ThreadedSocketService` 的多线程 HTTP/1.1 服务（自解析请求头与 query，不依赖 libsoup），实现 `/` 网页、`/paste`、`/clipboard`、`/upload`、`/dl/<id>`、`/dl.zip` 路由和 token 校验。 |
| `src/page.vala` | 手机端网页的完整 HTML/CSS/JS 常量 `PAGE` 与 `render_page()`（把 `__TOKEN__` 替换为本次随机 token），原样保留自 Python 版。 |
| `src/input.vala` | 输入与剪贴板后端：直接通过 `/dev/uinput` ioctl 创建虚拟键盘/鼠标（`UinputKeyboard` / `UinputMouse`）实现中键与回车注入，权限修复 `ensure_uinput`；`write_primary`（`wl-copy --primary` 等，不碰 CLIPBOARD）与读取剪贴板文本/文件列表（`read_clipboard` / `clipboard_share_files`）；`Injector` 封装设备生命周期与 `ydotool` 兜底。 |
| `src/util.vala` | 通用工具函数：外部命令执行与超时回收、局域网 IP 获取（`ip`）、XDG 下载目录解析、上传文件名清洗与重名避让、剪贴板文件 URI 解析、ZIP 打包（`zip -r` 跟随软链接）、随机 token、桌面通知、URL query 解析。 |
| `src/json.vala` | 零第三方依赖的轻量 JSON 解析器（递归下降，支持转义与 `\uXXXX` 代理对）和 JSON 字符串转义 `json_quote`，供 `/paste` 请求体解析和网页 token 注入使用。 |
| `vapi/qrcodegen.vapi` | `libqrcodegen` 的 Vala 绑定声明（包本身只带 C 头文件和 pkg-config，不带 `.vapi`）。 |

## RPM 打包

在项目根目录直接执行（需先安装 `rpm-build`、`vala`、`meson`、`gtk4-devel`、`libqrcodegen-devel`）：

```bash
TOP="$PWD/build/rpmbuild"
mkdir -p "$TOP/SOURCES" "$TOP/SPECS"
tar --exclude=./build --exclude='./*.rpm' \
    --transform='s,^\.,phone-paste-2.0.0,' \
    -czf "$TOP/SOURCES/phone-paste-2.0.0.tar.gz" .
cp phone-paste.spec "$TOP/SPECS/"
rpmbuild -ba "$TOP/SPECS/phone-paste.spec" --define "_topdir $TOP"
```

生成的主 RPM 在 `build/rpmbuild/RPMS/x86_64/`（已用 `%global debug_package %{nil}` 关闭 debug 子包）。安装后命令为 `phone-paste`，桌面菜单项为「手机粘贴」，依赖由 RPM 自动拉取（`libqrcodegen`、`zip`、`wl-clipboard`、`libnotify`、`iproute`）。
