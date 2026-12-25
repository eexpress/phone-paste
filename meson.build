project('phone-paste', ['c', 'vala'],
  version : '1.1.0',
  meson_version : '>= 0.56',
)

i18n = import('i18n')
fs = import('fs')

gtk4_dep = dependency('gtk4')
gio_dep = dependency('gio-2.0')
qr_dep = dependency('qrcodegen')

sources = files(
  'src/json.vala',
  'src/util.vala',
  'src/input.vala',
  'src/qr.vala',
  'src/page.vala',
  'src/server.vala',
  'src/main.vala',
  'src/i18n.vala',
)

# gettext：翻译域固定为项目名；localedir 跟随安装前缀（RPM 构建时就是 /usr/share/locale）。
translation_domain = meson.project_name()
localedir = get_option('localedir')
if not fs.is_absolute(localedir)
  localedir = get_option('prefix') / localedir
endif

config = configuration_data()
config.set_quoted('GETTEXT_PACKAGE', translation_domain)
config.set_quoted('LOCALEDIR', localedir)
config_vala = configure_file(
  input : 'config.vala.in',
  output : 'config.vala',
  configuration : config,
)

executable('phone-paste', sources, config_vala,
  dependencies : [gtk4_dep, gio_dep, qr_dep],
  vala_args : ['--pkg', 'posix', '--vapidir', meson.current_source_dir() / 'vapi'],
  # glib 的 gi18n-lib.h 要求 C 层先定义 GETTEXT_PACKAGE（Vala 的 dgettext 会包含它）
  c_args : ['-DGETTEXT_PACKAGE="' + translation_domain + '"'],
  install : true,
)

subdir('po')

install_data('data/io.github.eexpress.PhonePaste.desktop',
  install_dir : get_option('datadir') / 'applications',
)
install_data('data/icons/hicolor/scalable/apps/io.github.eexpress.PhonePaste.svg',
  install_dir : get_option('datadir') / 'icons/hicolor/scalable/apps',
)
