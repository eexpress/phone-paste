# AGENT.md — phone-paste 的构建、CI 与发布约定

> 给接手这个仓库的 AI / 协作者看的操作手册：改代码、发版本、维护 CI 之前先读这一页。
> 最后更新：2026-12-27（1.1.1 发布完成时）。姊妹项目 `vector-mark` 有一份同构的 AGENT.md，两者共享同一套 CI 流程。

## 1. 项目速览

| 项 | 值 |
| --- | --- |
| 语言 / 框架 | Vala + GTK4 + GIO，二维码用系统 `libqrcodegen`（`vapi/qrcodegen.vapi` 只是本地声明） |
| 构建系统 | Meson（`meson setup builddir && ninja -C builddir`） |
| 产物 | `/usr/bin/phone-paste`、desktop 文件、SVG 图标、6 种语言 `.mo` |
| 构建依赖 | `valac` `meson` `ninja` `gettext` `gtk4-devel`(或 `libgtk-4-dev`) `libqrcodegen-devel`(或 `libqrcodegen-dev`) |
| 运行依赖 | `zip` `wl-clipboard` `libnotify`/`libnotify-bin` `iproute`/`iproute2`（推荐 `ydotool`、`acl`） |
| 打包 | `phone-paste.spec`（Fedora 45）+ `debian/`（Ubuntu 26.10） |
| 仓库 | `git@github.com:eexpress/phone-paste.git`，默认分支 `main`，SSH 直推，不用 gh 登录 |

**没有单元测试套件**。程序自带 `--selftest`，但它要写 `/dev/uinput` 并创建虚拟输入设备，**只能在真实桌面跑，禁止放进 CI**。CI 的冒烟测试只跑 `phone-paste --help`。

## 2. 版本号：只有这 4 处，必须同步

| 文件 | 字段 | 备注 |
| --- | --- | --- |
| `meson.build` | `version : 'X.Y.Z'` | 第一条 `project()` 里 |
| `phone-paste.spec` | `Version:` + `Release: 1` + 新 `%changelog` 条目 | 新 tag 首次发布的 `Release` 必须是 `1` |
| `debian/changelog` | 首行 `phone-paste (X.Y.Z-1) stonking; urgency=medium` | 新条目加在最上面，旧条目保留 |
| `CHANGELOG.md` | `## [X.Y.Z] - YYYY-MM-DD` 小节 | 这段正文会原样进入 GitHub Release |

`.github/scripts/prepare_release.py` 会逐项校验这 4 处与 tag 一致，并检查 tag 是**注解标签**（`git tag -a`）。任一不一致，`verify` 作业直接失败，后面的构建不会跑。

## 3. 发布一个版本的标准动作

```bash
# 1) 改代码 → 本地构建验证（见第 4 节）
# 2) 同步第 2 节的 4 处版本号 + 写 CHANGELOG（讲清"用户能感知的变化"）
# 3) 提交并推送
git add -A && git commit -m "release: 1.1.1 ……"
git push origin main

# 4) 打注解标签（轻量标签会被 CI 拒绝）
git tag -a v1.1.1 -m "phone-paste 1.1.1" -m "一句话说明 + 详见 CHANGELOG.md"
git push origin v1.1.1
```

推送标签即触发 `.github/workflows/release.yml`：`verify → build-rpm / build-deb（并行）→ release`。全程约 4 分钟，Release 自动生成，不需要人工上传。

**重跑/补发**：GitHub 网页 Actions → Release → Run workflow，输入已存在的注解标签即可（幂等，会更新说明并覆盖同名构件）。

## 4. 本地构建（发版前必须先跑通）

本地只打 RPM（宿主机就是 Fedora 45）。DEB 只在 CI 的 `ubuntu:26.10` 容器里构建，属于发版前的测试产物，**不在本地生成**。

```bash
tar --exclude='./.git' --exclude='./builddir' -czf ~/Doubao/rpmbuild/SOURCES/phone-paste-1.1.1.tar.gz \
    --transform "s,^\.,phone-paste-1.1.1," .
cp phone-paste.spec ~/Doubao/rpmbuild/SPECS/ && rpmbuild -ba ~/Doubao/rpmbuild/SPECS/phone-paste.spec
rm -f ~/Doubao/rpmbuild/SOURCES/phone-paste-1.1.1.tar.gz   # tarball 只是中间产物，打完即删
```

产物只留最新一份：`phone-paste-X.Y.Z-1.fc45.x86_64.rpm` 放仓库根目录，**不提交**（`.gitignore` 已忽略 `*.rpm`/`*.deb`）。仓库里出现历史版本安装包属于违规操作，删掉。

## 5. CI 工作流结构

文件：`.github/workflows/release.yml`；校验脚本：`.github/scripts/prepare_release.py`。

| 作业 | 镜像 | 做什么 | 参考耗时（1.1.1 实际） |
| --- | --- | --- | --- |
| `verify` | ubuntu-latest | 拉标签、校验注解标签与 4 处版本、从 CHANGELOG 抽 Release 说明并传 artifact | 6s |
| `build-rpm` | `fedora:45` 容器 | `git archive` 出源码 → `rpmbuild -ba` → 校验包内文件 → `dnf install ./rpm` 后跑 `--help` | 3m23s |
| `build-deb` | `ubuntu:26.10` 容器 | `desktop-file-validate` → `dpkg-buildpackage -us -uc -b` → 校验包内文件 → 跑 `--help` | 1m16s |
| `release` | ubuntu-latest | 汇总两个包 + `SHA256SUMS`，`gh release create/edit` | 7s |

源码一律用 `git -C /src archive HEAD` 取干净树（不带 `.git`、不带本地 builddir 目录），保证"发出去的就是打的标签"。

## 6. 复盘：1.1.1 首轮 CI 的失败

| 运行 | 结果 | 根因 | 处置 |
| --- | --- | --- | --- |
| #1 | RPM exit 1、DEB exit 2 | 容器输出没有落盘，日志要登录才能看；同时 `cmd \| grep -q`、`cmd \| head -n 1` 在 `pipefail` 下会被 SIGPIPE 判失败 | 日志重定向到文件、检查改成落盘后 grep / `find -print -quit` |
| #2 | DEB 绿、RPM exit 1 | `find BUILD -name phone-paste` 为空：`rpmbuild -ba` 收尾的 `rmbuild` 已把 `BUILD/` 删掉（RPM 本身构建成功） | 冒烟改为 `dnf install ./x.rpm` 后跑 `/usr/bin/phone-paste --help` |
| #3 | 全绿，Release 自动发布 | — | 3m54s 完成，附件 RPM + DEB + SHA256SUMS |

关键教训只有一句：**判断成败要用打包产物，不要用构建目录里的中间文件；失败时必须让日志自己冒出来。**

## 7. 踩过的坑（别再重复）

**① `rpmbuild -ba` 结束会删掉 `BUILD/`，不要事后再去里面找二进制。**
1.1.1 首轮 CI 就是死在这里：`rpmbuild` 收尾的 `rmbuild` 阶段执行 `rm -rf BUILD/<pkg>-<ver>-build`，之后 `find BUILD -name phone-paste` 必然为空，`test -n ""` 返回 1，整个作业报 exit 1，而 RPM 其实早已构建成功。
正确做法：拿 `RPMS/x86_64/*.rpm` 本身做校验——`rpm -qlp` 查文件清单，`dnf install ./pkg.rpm` 再跑 `phone-paste --help`（顺带验证 Requires 能解析）。

**② `set -o pipefail` 下不要写 `cmd | grep -q` / `cmd | head -n 1`。**
`grep -q`、`head -n 1` 命中后立刻退出，上游命令吃 SIGPIPE 得到 141，`pipefail` 会把整条管道判失败，看起来像"构建失败"却毫无线索。
正确做法：`find ... -print -quit`；或先 `cmd > /tmp/files.txt`，再 `grep -q ... /tmp/files.txt`。

**③ GitHub 的作业日志要登录才能看。**
排查 CI 时看不到日志会瞎猜。工作流已内置：容器输出重定向到 `build-rpm.log` / `build-deb.log`，失败时把尾部写进 `$GITHUB_STEP_SUMMARY`，并把最后 8 行各发一条 `::error title=...::` annotation——annnotation 与摘要不需要登录也能看到。
改工作流时**保留这段**，不要为了"干净"删掉。

**④ 标签必须是注解标签**，`git tag -a`；`git tag v1.1.1` 会被 `prepare_release.py --check-tag-object` 拒绝。重新发同一版本时要先删远端标签再推（`git push --delete origin v1.1.1`），否则推不上去。

**⑤ Release 必须幂等**：`release` 作业先 `gh release view` 判断存在与否，存在就 `edit` + `upload --clobber`。不要写成"已存在就报错"。

**⑥ 仓库不跟踪预编译包**。README 的 RPM/DEB 徽章指向
`https://github.com/eexpress/phone-paste/releases/latest/download/<固定文件名>`，
版本号变了要同步徽章里的文件名——但**链接不要换成具体 tag**，`latest` 才能永远指向最新。

**⑦ 遗留的 Node 20 弃用警告**：`actions/checkout@v4`、`actions/upload-artifact@v4` 目前被强制跑在 Node 24 上，只是 warning。升级到 `@v5` 前先在分支上跑一轮，别在发版时顺手改。

## 8. 最佳 CI 流程（提炼版，可直接套用到新项目）

1. **先校验后构建**：便宜的 `verify` 放最前面，tag 类型 + 版本一致性 + CHANGELOG 小节，几秒内失败，省掉白跑几分钟的构建。
2. **在官方发行版容器里构建**：`fedora:45` 出 RPM、`ubuntu:26.10` 出 DEB，与目标用户环境一致，不依赖 runner 的操作系统。
3. **从 `git archive` 的干净树构建**，不用工作区，避免本地残留文件混进包里。
4. **构建完先验包再验程序**：`rpm -qlp` / `dpkg-deb --contents` 确认关键文件在，然后 `dnf install ./x.rpm` 或 `apt install ./x.deb` 后跑一次 `--help` 冒烟。
5. **失败必须自证**：容器输出落盘，失败时尾部进 step summary + annotation。
6. **Release 交给 CI**：两个包 + `SHA256SUMS` 自动上传，说明来自 CHANGELOG 对应小节，已存在则覆盖更新。
7. **仓库只放源码**：安装包、构建目录都进 `.gitignore`；本地最多留一份最新 RPM 方便直接装。
8. **每次发版都走同一条路**：没有"这次手动传一下"的例外，例外就是下次 CI 挂掉的原因。
