# phone-paste（Vala / GTK4 版）

<p align="center">🇨🇳 🇬🇧 🇫🇷 🇩🇪 🇯🇵 🇰🇷 <a href="https://github.com/eexpress/phone-paste/releases/latest"><img src="https://img.shields.io/badge/RPM-Fedora%2045-blue" alt="RPM Fedora 45"></a> <a href="./phone-paste_1.1.0-1_amd64.deb"><img src="https://img.shields.io/badge/DEB-Ubuntu%2026.10-E95420?logo=ubuntu&logoColor=white" alt="DEB Ubuntu 26.10"></a></p>

从 `~/bin/phone_paste.py` 移植的 Vala 实现。GTK4 桌面窗口用 libqrcodegen 库绘制矢量二维码，二维码下方显示可鼠标选中复制的 URL 和「复制」按钮；正常运行终端无输出。

![手机网页界面：第一行六国国旗切换语言](phone-paste.jpg)

## 功能

- 局域网 HTTP 服务 + 一次性随机 token 校验（`--port` 默认 8765，`--host` 默认 `0.0.0.0`）。
- 文本粘贴到电脑（写 PRIMARY 选区，不污染 CLIPBOARD）、可选“发送后回车 / 发送后清空”、多文件上传到本机下载目录、获取电脑剪贴板（文本回填输入框；文件/目录单个下载或 ZIP 打包下载）。
- 输入注入：优先内置 `/dev/uinput` 虚拟键盘/鼠标，不可用时退回 `ydotool`；权限缺失时按 `--no-fix` 控制是否自动修复。
- 下载目录遵循 XDG / `~/.config/user-dirs.dirs`（含 `~/下载` 回退），重名自动追加 `-1` 后缀，上传成功发送桌面通知。
- 界面与网页支持 6 种语言：简体中文 / English / Français / Deutsch / 日本語 / 한국어（gettext）。

## 依赖

- 构建：`valac`、`meson`、`ninja`、`gettext`、GTK4 / GIO 开发包、`libqrcodegen-devel`（提供 `qrcodegen/qrcodegen.h` 与 `qrcodegen.pc`）
- 运行：`libqrcodegen`（库）、`zip`（多文件打包）、`wl-copy` / `wl-paste`（Wayland 下读写 PRIMARY 与剪贴板）、`notify-send`

## 下载

最新 RPM 在 [Releases](https://github.com/eexpress/phone-paste/releases/latest) 页，仓库根目录也放了一份同名的预编译包。一条命令装好：

```bash
sudo dnf install https://github.com/eexpress/phone-paste/releases/latest/download/phone-paste-1.1.0-1.fc45.x86_64.rpm
```

Ubuntu 26.10（Stonking Stingray）amd64 的 DEB 包也已放在仓库根目录（`phone-paste_1.1.0-1_amd64.deb`）。上传到 Releases 的附件与本地包同名时，可以直接安装：

```bash
# 仓库根目录的预编译包
sudo apt install ./phone-paste_1.1.0-1_amd64.deb

# 或安装 GitHub Release 附件
sudo apt install https://github.com/eexpress/phone-paste/releases/latest/download/phone-paste_1.1.0-1_amd64.deb
```

DEB 依赖会自动带入运行所需的 `libqrcodegen1`、`libgtk-4-1`、`zip`、`wl-clipboard`、`libnotify-bin`、`iproute2`（推荐安装 `ydotool`、`acl`）。该包链接 Ubuntu 26.10 的 glibc / GTK4，面向 26.10；Ubuntu 26.04 LTS 等其它版本建议在本机从源码打包：

```bash
sudo apt install debhelper-compat build-essential meson valac pkgconf gettext \
    libgtk-4-dev libqrcodegen-dev
dpkg-buildpackage -us -uc -b
sudo apt install ../phone-paste_1.1.0-1_amd64.deb
```

其它发行版请按上面的依赖从源码编译。

## 多语言

桌面窗口、命令行提示、桌面通知和手机网页文案全部走 gettext：源码里的中文就是 msgid，译文放在 `po/`。
目前带 6 种语言（与 Vector Mark 相同）：

| 语言 | 文件 | 说明 |
| --- | --- | --- |
| 简体中文 | `po/zh_CN.po` | 与 msgid 一致，作为基准 |
| English | `po/en.po` | |
| Français | `po/fr.po` | |
| Deutsch | `po/de.po` | |
| 日本語 | `po/ja.po` | |
| 한국어 | `po/ko.po` | |

桌面程序与命令行跟随系统 locale，临时切换可以直接看效果（用标准 locale 名）：

```bash
LANG=de_DE.UTF-8 ./build/phone-paste
LANG=ja_JP.UTF-8 ./build/phone-paste --help
```

手机网页语言选择顺序为：URL 里的 `?lang=`（点击网页第一行的国旗即可切换）→ 浏览器请求的 `Accept-Language`（按 q 权重挑选首个受支持语言）→ 电脑系统 locale。
指定语言的请求通过 `uselocale` 在线程内读取翻译，HTTP 多线程并发时不会互相串语言。

程序按下面的顺序找翻译目录（环境变量或目录内含有当前语言的 `phone-paste.mo` 才命中）：

1. 环境变量 `PHONE_PASTE_LOCALEDIR`
2. 安装前缀里的 `share/locale`（RPM 装完就是 `/usr/share/locale`）
3. **可执行文件旁边的 `po/`**——所以直接在 `build/` 里跑就有译文，不必先安装
4. `<bindir>/../share/locale`

编译与 `.po` 维护：

```bash
meson setup build
ninja -C build
ninja -C build phone-paste-gmo         # 只生成 .mo
ninja -C build phone-paste-pot         # 更新 po/phone-paste.pot
ninja -C build phone-paste-update-po   # 合并 pot 到各语言 .po
sudo ninja -C build install            # 安装二进制与 .mo 到 <prefix>/share/locale
```

加一门新语言：用 `msginit -i po/phone-paste.pot -o po/xx.po -l xx` 生成译文文件、填好翻译，
把 `xx` 追加到 `po/LINGUAS`，并在 `src/i18n.vala` 的 `normalize_lang` 与 `locale_for_lang` 里补上语言映射，
再执行 `meson setup --reconfigure build` 即可。
