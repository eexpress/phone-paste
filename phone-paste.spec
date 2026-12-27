%global debug_package %{nil}
Name:           phone-paste
Version:        1.1.1
Release:        1%{?dist}
Summary:        局域网手机文本粘贴与文件互传工具（GTK4 二维码窗口）

License:        MIT
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  gcc
BuildRequires:  vala
BuildRequires:  meson
BuildRequires:  ninja-build
BuildRequires:  gettext
BuildRequires:  gtk4-devel
BuildRequires:  libqrcodegen-devel

Requires:       zip
Requires:       wl-clipboard
Requires:       libnotify
Requires:       iproute

%description
从 phone_paste.py 移植的 Vala/GTK4 实现。桌面窗口显示局域网服务地址的矢量二维码
（libqrcodegen 生成矩阵）与 URL，手机浏览器扫码后可在网页向电脑粘贴文本
（写 PRIMARY 选区并注入鼠标中键，不污染 CLIPBOARD）、上传文件到下载目录、
读取并下载电脑剪贴板中的文本或文件。

%prep
%autosetup -n %{name}-%{version}

%build
%meson
%meson_build

%install
%meson_install
%find_lang %{name}

%files -f %{name}.lang
%{_bindir}/phone-paste
%{_datadir}/applications/io.github.eexpress.PhonePaste.desktop
%{_datadir}/icons/hicolor/scalable/apps/io.github.eexpress.PhonePaste.svg

%changelog
* Sun Dec 27 2026 eexpress - 1.1.1-1
- 新增 GitHub Actions Release 工作流（fedora:45 构 RPM、ubuntu:26.10 构 DEB）、
  版本一致性校验与 CHANGELOG 驱动的 Release 说明
- 仓库不再跟踪本地预编译包，README 徽章改指最新 Release 附件
* Fri Dec 25 2026 eexpress - 1.1.0-1
- 接入 gettext 多语言：简体中文、英语、法语、德语、日语、韩语（含桌面窗口、命令行、手机网页与接口提示）
- 手机网页按 Accept-Language 自动选择语言并支持页面内手动切换，打包 .mo 文件
* Fri Dec 25 2026 eexpress - 1.0.0-1
- 初始 RPM 打包：Vala/GTK4 移植版，libqrcodegen 内置二维码绘制
