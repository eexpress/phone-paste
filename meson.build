project('phone-paste', ['c', 'vala'],
  version : '1.0.0',
  meson_version : '>= 0.56',
)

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
)

executable('phone-paste', sources,
  dependencies : [gtk4_dep, gio_dep, qr_dep],
  vala_args : ['--pkg', 'posix', '--vapidir', meson.current_source_dir() / 'vapi'],
  install : true,
)

install_data('data/io.github.eexpress.PhonePaste.desktop',
  install_dir : get_option('datadir') / 'applications',
)
install_data('data/icons/hicolor/scalable/apps/io.github.eexpress.PhonePaste.svg',
  install_dir : get_option('datadir') / 'icons/hicolor/scalable/apps',
)
