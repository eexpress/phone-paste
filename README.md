# phone-paste（Vala / GTK4 版）

<p align="center">🇨🇳 🇬🇧 🇫🇷 🇩🇪 🇯🇵 🇰🇷 <a href="https://github.com/eexpress/phone-paste/releases/latest/download/phone-paste-1.1.1-1.fc45.x86_64.rpm"><img src="https://img.shields.io/badge/RPM-Fedora%2045-blue" alt="RPM Fedora 45"></a> <a href="https://github.com/eexpress/phone-paste/releases/latest/download/phone-paste_1.1.1-1_amd64.deb"><img src="https://img.shields.io/badge/DEB-Ubuntu%2026.10-E95420?logo=ubuntu&logoColor=white" alt="DEB Ubuntu 26.10"></a></p>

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

最新版本在 [Releases](https://github.com/eexpress/phone-paste/releases/latest) 页面。RPM 与 DEB 都由 GitHub Actions 在官方 `fedora:45`、`ubuntu:26.10` 容器里构建、校验后自动上传，仓库不再存放预编译包；推送 `v*.*.*` 注解标签即自动发布。

Fedora 45（x86_64）一条命令装好：

```bash
sudo dnf install https://github.com/eexpress/phone-paste/releases/latest/download/phone-paste-1.1.1-1.fc45.x86_64.rpm
```

Ubuntu 26.10（Stonking Stingray，amd64）：

```bash
wget https://github.com/eexpress/phone-paste/releases/latest/download/phone-paste_1.1.1-1_amd64.deb
sudo apt install ./phone-paste_1.1.1-1_amd64.deb
```

DEB 依赖会自动带入运行所需的 `libqrcodegen1`、`libgtk-4-1`、`zip`、`wl-clipboard`、`libnotify-bin`、`iproute2`（推荐安装 `ydotool`、`acl`）。该包链接 Ubuntu 26.10 的 glibc / GTK4，面向 26.10；Ubuntu 26.04 LTS 等其它版本建议在本机从源码打包：

```bash
sudo apt install debhelper-compat build-essential meson valac pkgconf gettext \
    libgtk-4-dev libqrcodegen-dev
dpkg-buildpackage -us -uc -b
sudo apt install ../phone-paste_1.1.1-1_amd64.deb
```

其它发行版请按上面的依赖从源码编译。

## CI 自动发布机制

工作流文件：`.github/workflows/release.yml`；版本与 Release 说明校验脚本：`.github/scripts/prepare_release.py`。

发布一个新版本的标准流程：

1. 修改代码并完成本地构建验证，同步更新以下文件中的版本号与描述：
   - `meson.build` 的 `version`（例如 `1.1.1`）
   - `phone-paste.spec` 的 `Version`（新 tag 首次发布保持 `Release: 1`）与 `%changelog`
   - `debian/changelog` 首行（例如 `1.1.1-1`）
   - `CHANGELOG.md` 对应小节：`## [1.1.1] - YYYY-MM-DD`（这段正文会直接进入 GitHub Release 说明）
2. 提交并推送 `main`，创建带说明的**注解标签**（workflow 会拒绝 lightweight tag）：

   ```bash
   git tag -a v1.1.1 \
     -m "phone-paste 1.1.1" \
     -m "安装包改由 GitHub Actions 构建发布，README 徽章指向最新 Release。详见 CHANGELOG.md。"
   git push origin main
   git push origin v1.1.1
   ```

3. 推送标签后无需人工干预：
   - `verify` 拉取标签并检查 tag 为 `vX.Y.Z` 注解标签、各元数据版本一致，从 `CHANGELOG.md` 提取对应版本小节。
   - `build-rpm` 在 `fedora:45` 容器内用 `rpmbuild -ba` 构建 RPM，校验包内文件并跑一次 `phone-paste --help` 冒烟测试。
   - `build-deb` 在 `ubuntu:26.10` 容器内用 `desktop-file-validate` + `dpkg-buildpackage` 构建 DEB，同样校验包内容与 `--help`。
   - 两个构建都成功后，`release` 汇总 RPM、DEB 与 `SHA256SUMS`，自动创建 GitHub Release，标题为 `phone-paste X.Y.Z`，正文为 CHANGELOG 小节加安装命令。
   - 如果 Release 已存在（例如手动重新运行工作流），会更新说明并用同名构件覆盖上传，不生成重复 Release。
4. 也可在 GitHub 网页 **Actions → Release → Run workflow** 输入一个已经存在的注解标签手动触发/重试发布。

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
LANG=de_DE.UTF-8 ./builddir/phone-paste
LANG=ja_JP.UTF-8 ./builddir/phone-paste --help
```

手机网页语言选择顺序为：URL 里的 `?lang=`（点击网页第一行的国旗即可切换）→ 浏览器请求的 `Accept-Language`（按 q 权重挑选首个受支持语言）→ 电脑系统 locale。
指定语言的请求通过 `uselocale` 在线程内读取翻译，HTTP 多线程并发时不会互相串语言。

程序按下面的顺序找翻译目录（环境变量或目录内含有当前语言的 `phone-paste.mo` 才命中）：

1. 环境变量 `PHONE_PASTE_LOCALEDIR`
2. 安装前缀里的 `share/locale`（RPM 装完就是 `/usr/share/locale`）
3. **可执行文件旁边的 `po/`**——所以直接在 `builddir/` 里跑就有译文，不必先安装
4. `<bindir>/../share/locale`

编译与 `.po` 维护：

```bash
meson setup builddir
ninja -C builddir
ninja -C builddir phone-paste-gmo         # 只生成 .mo
ninja -C builddir phone-paste-pot         # 更新 po/phone-paste.pot
ninja -C builddir phone-paste-update-po   # 合并 pot 到各语言 .po
sudo ninja -C builddir install            # 安装二进制与 .mo 到 <prefix>/share/locale
```

加一门新语言：用 `msginit -i po/phone-paste.pot -o po/xx.po -l xx` 生成译文文件、填好翻译，
把 `xx` 追加到 `po/LINGUAS`，并在 `src/i18n.vala` 的 `normalize_lang` 与 `locale_for_lang` 里补上语言映射，
再执行 `meson setup --reconfigure builddir` 即可。
