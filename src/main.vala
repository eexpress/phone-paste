namespace PhonePaste {

    private class PhonePasteApp : Gtk.Application {
        private HttpServer server;
        private Injector injector;
        private QrMatrix qr_matrix;
        private string url;

        public PhonePasteApp (HttpServer server, Injector injector, QrMatrix matrix, string url) {
            Object (application_id : "io.github.eexpress.PhonePaste",
                    flags : ApplicationFlags.DEFAULT_FLAGS);
            this.server = server;
            this.injector = injector;
            this.qr_matrix = matrix;
            this.url = url;
        }

        protected override void activate () {
            var win = new Gtk.ApplicationWindow (this);
            win.title = tr ("手机粘贴");
            win.default_width = 272;
            win.default_height = 356;
            win.resizable = false;

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);

            var qr_area = new QrArea (qr_matrix);
            qr_area.set_size_request (248, 248);
            qr_area.margin_start = 12;
            qr_area.margin_end = 12;
            qr_area.margin_top = 12;
            box.append (qr_area);

            var url_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            url_row.margin_start = 12;
            url_row.margin_end = 12;
            url_row.margin_bottom = 12;
            url_row.hexpand = true;

            var label = new Gtk.Label (url);
            label.selectable = true;
            label.wrap = true;
            label.wrap_mode = Pango.WrapMode.CHAR;
            label.width_chars = 18;
            label.max_width_chars = 18;
            label.xalign = 0.0f;
            label.hexpand = true;
            url_row.append (label);

            var copy_btn = new Gtk.Button.from_icon_name ("edit-copy-symbolic");
            copy_btn.set_tooltip_text (tr ("复制"));
            copy_btn.valign = Gtk.Align.CENTER;
            copy_btn.clicked.connect (() => {
                Gdk.Display? disp = Gdk.Display.get_default ();
                if (disp != null) {
                    disp.get_clipboard ().set_text (url);
                }
                copy_btn.icon_name = "object-select-symbolic";
                GLib.Timeout.add (1500, () => {
                    copy_btn.icon_name = "edit-copy-symbolic";
                    return false;
                });
            });
            url_row.append (copy_btn);

            box.append (url_row);

            win.child = box;
            win.present ();
        }

        protected override void shutdown () {
            server.stop ();
            injector.close ();
            base.shutdown ();
        }
    }

    private void print_usage () {
        stdout.printf (tr ("用法: phone-paste [--port 端口] [--host 地址] [--selftest] [--no-fix] [--print-udev]\n"));
        stdout.printf (tr ("手机浏览器 ↔ 本机 PRIMARY 粘贴 / 双向文件传输工具（GTK4 窗口仅显示二维码）\n"));
    }

    public int main (string[] args) {
        GLib.Intl.setlocale (GLib.LocaleCategory.ALL, "");
        GLib.Intl.bindtextdomain (PhonePasteConfig.GETTEXT_PACKAGE, find_localedir ());
        GLib.Intl.bind_textdomain_codeset (PhonePasteConfig.GETTEXT_PACKAGE, "UTF-8");
        GLib.Intl.textdomain (PhonePasteConfig.GETTEXT_PACKAGE);

        uint16 port = 8765;
        string host = "0.0.0.0";
        bool selftest = false;
        bool no_fix = false;

        for (int i = 1; i < args.length; i++) {
            string a = args[i];
            if (a == "--help" || a == "-h") {
                print_usage ();
                return 0;
            } else if (a == "--print-udev") {
                stdout.printf (tr ("# udev 规则（写入 /etc/udev/rules.d/70-phone-paste-uinput.rules）\n"));
                stdout.printf ("KERNEL==\"uinput\", MODE=\"0660\", GROUP=\"input\", TAG+=\"uaccess\"\n\n");
                stdout.printf (tr ("# 手动修复：一条条执行，可重复执行\n"));
                stdout.printf ("printf 'uinput\\n' | sudo tee /etc/modules-load.d/uinput.conf\n");
                stdout.printf ("sudo modprobe uinput\n");
                stdout.printf ("printf '%%s\\n' 'KERNEL==\"uinput\", MODE=\"0660\", GROUP=\"input\", TAG+=\"uaccess\"' | sudo tee /etc/udev/rules.d/70-phone-paste-uinput.rules && sudo udevadm control --reload && sudo udevadm trigger --name-match=uinput --action=add\n");
                return 0;
            } else if (a == "--selftest") {
                selftest = true;
            } else if (a == "--no-fix") {
                no_fix = true;
            } else if (a == "--port" && i + 1 < args.length) {
                int64 p = int64.parse (args[++i]);
                if (p < 1 || p > 65535) {
                    stderr.printf (tr ("无效端口\n"));
                    return 2;
                }
                port = (uint16) p;
            } else if (a.has_prefix ("--port=")) {
                int64 p = int64.parse (a.substring (7));
                if (p < 1 || p > 65535) {
                    stderr.printf (tr ("无效端口\n"));
                    return 2;
                }
                port = (uint16) p;
            } else if (a == "--host" && i + 1 < args.length) {
                host = args[++i];
            } else {
                stderr.printf (tr ("未知参数：%s\n"), a);
                print_usage ();
                return 2;
            }
        }

        ensure_uinput (!no_fix, true);

        var injector = new Injector ();

        if (selftest) {
            stdout.printf (tr ("uinput 模块：%s\n"), uinput_module_loaded () ? tr ("已加载") : tr ("未加载"));
            stdout.printf (tr ("/dev/uinput 可写：%s\n"), uinput_writable () ? tr ("是") : tr ("否"));
            stdout.printf (tr ("注入后端：%s\n"), injector.backend ());
            bool ok = injector.selftest_devices ();
            stdout.printf (tr ("创建虚拟设备并注入 Ctrl 单点：%s\n"), ok ? tr ("成功") : tr ("失败"));
            injector.close ();
            return ok ? 0 : 1;
        }

        string token = random_hex (12);
        var server = new HttpServer (token, port, host, injector);
        try {
            server.start ();
        } catch (Error e) {
            injector.close ();
            return 1;
        }

        string? ip = lan_address () ?? "127.0.0.1";
        string url = @"http://$(ip):$(port)/?token=$(token)";

        var qr_matrix = new QrMatrix ();
        qr_matrix.encode (url);

        var app = new PhonePasteApp (server, injector, qr_matrix, url);
        int status = app.run ();
        server.stop ();
        injector.close ();
        return status;
    }
}
