namespace PhonePaste {

    [CCode (cname = "ioctl", cheader_filename = "sys/ioctl.h")]
    private extern int c_ioctl (int fd, ulong request, ...);

    private const string UINPUT_DEV = "/dev/uinput";
    private const string UINPUT_UDEV_RULE = "KERNEL==\"uinput\", MODE=\"0660\", GROUP=\"input\", TAG+=\"uaccess\"";
    private const string UINPUT_UDEV_PATH = "/etc/udev/rules.d/70-phone-paste-uinput.rules";
    private const string UINPUT_MODULE_CONF = "/etc/modules-load.d/uinput.conf";
    private const string UINPUT_MODULE_SYSFS = "/sys/module/uinput";

    private const int EV_SYN = 0x00;
    private const int EV_KEY = 0x01;
    private const int EV_REL = 0x02;
    private const int SYN_REPORT = 0x00;
    private const int REL_X = 0x00;
    private const int REL_Y = 0x01;
    private const int KEY_LEFTCTRL = 29;
    private const int KEY_ENTER = 28;
    private const uint16 BTN_LEFT = 0x110;
    private const uint16 BTN_RIGHT = 0x111;
    private const uint16 BTN_MIDDLE = 0x112;

    private ulong ioc (int direction, int nr, int size) {
        return ((ulong) direction << 30) | ((ulong) size << 16) | ((ulong) 'U' << 8) | (ulong) nr;
    }

    private ulong ui_dev_setup_req () { return ioc (1, 3, 92); }
    private ulong ui_set_evbit () { return ioc (1, 100, 4); }
    private ulong ui_set_keybit () { return ioc (1, 101, 4); }
    private ulong ui_set_relbit () { return ioc (1, 102, 4); }
    private ulong ui_dev_create () { return ioc (0, 1, 0); }
    private ulong ui_dev_destroy () { return ioc (0, 2, 0); }

    private string uinput_udev_cmd () {
        return "printf '%s\\n' '" + UINPUT_UDEV_RULE + "' | sudo tee " + UINPUT_UDEV_PATH +
               " && sudo udevadm control --reload && sudo udevadm trigger --name-match=uinput --action=add";
    }

    private string[] uinput_manual_cmds () {
        return new string[] {
            "printf 'uinput\\n' | sudo tee " + UINPUT_MODULE_CONF,
            "sudo modprobe uinput",
            uinput_udev_cmd ()
        };
    }

    public bool uinput_module_loaded () {
        return FileUtils.test (UINPUT_MODULE_SYSFS, FileTest.IS_DIR);
    }

    public bool uinput_writable () {
        int fd = Posix.open (UINPUT_DEV, Posix.O_WRONLY | Posix.O_NONBLOCK);
        if (fd < 0) {
            return false;
        }
        Posix.close (fd);
        return true;
    }

    private bool run_sudo (string[] sudo_args, uint8[]? feed = null) {
        string[] args = new string[sudo_args.length + 2];
        args[0] = "sudo";
        bool tty = Posix.isatty (0);
        int idx = 1;
        if (!tty) {
            args[idx++] = "-n";
        }
        for (int i = 0; i < sudo_args.length; i++) {
            args[idx++] = sudo_args[i];
        }
        args[idx] = null;
        RunResult? r = run_tool_args_no_sudo_wrap (args, feed, 120000, tty ? false : true);
        if (r == null || r.exit_code != 0) {
            return false;
        }
        return true;
    }

    private RunResult? run_tool_args_no_sudo_wrap (string[] full_argv, uint8[]? feed, int timeout_ms, bool tty) {
        // 直接执行完整 argv（run_tool 会自动查找 argv[0]）
        string[] rest = new string[full_argv.length - 1];
        for (int i = 1; i < full_argv.length; i++) {
            rest[i - 1] = full_argv[i];
        }
        return run_tool (full_argv[0], rest, feed, timeout_ms, null, false);
    }

    private bool sudo_write (string path, string content) {
        string body = content.strip () + "\n";
        return run_sudo (new string[] { "tee", path }, str_bytes (body));
    }

    private bool file_has (string path, string content) {
        string s;
        try {
            if (!FileUtils.get_contents (path, out s)) {
                return false;
            }
        } catch (Error e) {
            return false;
        }
        return s.strip () == content.strip ();
    }

    public bool ensure_uinput (bool auto_fix = true, bool quiet = false) {
        if (uinput_writable ()) {
            return true;
        }
        if (!auto_fix) {
            return false;
        }

        if (!quiet) { stdout.printf (tr ("[uinput] /dev/uinput 不可写，开始自动修复……\n")); }
        if (!uinput_module_loaded ()) {
            if (!run_sudo (new string[] { "modprobe", "uinput" })) {
            }
        }
        if (!file_has (UINPUT_MODULE_CONF, "uinput")) {
            sudo_write (UINPUT_MODULE_CONF, "uinput");
        }
        bool rule_installed = false;
        if (!file_has (UINPUT_UDEV_PATH, UINPUT_UDEV_RULE)) {
            if (sudo_write (UINPUT_UDEV_PATH, UINPUT_UDEV_RULE)) {
                rule_installed = true;
            }
        }
        if (rule_installed) {
            run_sudo (new string[] { "udevadm", "control", "--reload" });
        }
        run_sudo (new string[] { "udevadm", "trigger", "--name-match=uinput", "--action=add" });

        for (int i = 0; i < 30; i++) {
            if (uinput_writable ()) {
                return true;
            }
            Thread.usleep (100000);
        }

        string user = Environment.get_user_name ();
        if (which ("setfacl") && run_sudo (new string[] { "setfacl", "-m", "u:" + user + ":rw", UINPUT_DEV })) {
            if (uinput_writable ()) {
                return true;
            }
        }


        return false;
    }

    private uint8[] make_uinput_setup (string name) {
        uint8[] setup = new uint8[92];
        setup[0] = 0x03; // BUS_USB
        put_u16 (setup, 2, 0x1234);
        put_u16 (setup, 4, 0x5678);
        put_u16 (setup, 6, 0x0001);
        uint8[] nb = str_bytes (name);
        int n = nb.length < 79 ? nb.length : 79;
        for (int i = 0; i < n; i++) {
            setup[8 + i] = nb[i];
        }
        return setup;
    }

    private void put_u16 (uint8[] b, int off, uint16 v) {
        b[off] = (uint8) (v & 0xff);
        b[off + 1] = (uint8) ((v >> 8) & 0xff);
    }

    private void put_u32 (uint8[] b, int off, uint32 v) {
        b[off] = (uint8) (v & 0xff);
        b[off + 1] = (uint8) ((v >> 8) & 0xff);
        b[off + 2] = (uint8) ((v >> 16) & 0xff);
        b[off + 3] = (uint8) ((v >> 24) & 0xff);
    }

    private void write_input_event (int fd, uint16 etype, uint16 code, int32 value) {
        uint8[] ev = new uint8[24];
        put_u16 (ev, 16, etype);
        put_u16 (ev, 18, code);
        put_u32 (ev, 20, (uint32) value);
        size_t off = 0;
        while (off < ev.length) {
            ssize_t w = Posix.write (fd, (void*) (&ev[0] + off), ev.length - off);
            if (w <= 0) {
                break;
            }
            off += (size_t) w;
        }
    }

    public abstract class UinputDevice : GLib.Object {
        protected int fd = -1;
        private Mutex dev_lock;
        private string dev_name;

        protected UinputDevice (string name) {
            dev_name = name;
        }

        public bool available () {
            return uinput_writable ();
        }

        protected abstract bool setup_device (int raw_fd);

        public bool ensure_open () {
            if (fd >= 0) {
                return true;
            }
            if (!available ()) {
                return false;
            }
            int raw_fd = Posix.open (UINPUT_DEV, Posix.O_WRONLY | Posix.O_NONBLOCK);
            if (raw_fd < 0) {
                return false;
            }
            bool ok = false;
            uint8[] setup = make_uinput_setup (dev_name);
            if (c_ioctl (raw_fd, ui_dev_setup_req (), (void*) &setup[0]) >= 0 && setup_device (raw_fd)) {
                if (c_ioctl (raw_fd, ui_dev_create ()) >= 0) {
                    ok = true;
                }
            }
            if (!ok) {
                Posix.close (raw_fd);
                return false;
            }
            fd = raw_fd;
            Thread.usleep (150000);
            return true;
        }

        public void close () {
            lock (dev_lock) {
                if (fd < 0) {
                    return;
                }
                c_ioctl (fd, ui_dev_destroy ());
                Posix.close (fd);
                fd = -1;
            }
        }

        protected void key_event (uint16 code, int value) {
            write_input_event (fd, (uint16) EV_KEY, code, value);
            write_input_event (fd, (uint16) EV_SYN, (uint16) SYN_REPORT, 0);
        }

        public bool tap (uint16 code, uint usec_gap = 30000) {
            lock (dev_lock) {
                if (!ensure_open ()) {
                    return false;
                }
                key_event (code, 1);
                Thread.usleep (usec_gap);
                key_event (code, 0);
                return true;
            }
        }
    }

    public class UinputKeyboard : UinputDevice {
        public UinputKeyboard () {
            base ("phone-paste-keyboard");
        }

        protected override bool setup_device (int raw_fd) {
            if (c_ioctl (raw_fd, ui_set_evbit (), (ulong) EV_KEY) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_keybit (), (ulong) KEY_LEFTCTRL) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_keybit (), (ulong) KEY_ENTER) < 0) return false;
            return true;
        }
    }

    public class UinputMouse : UinputDevice {
        public UinputMouse () {
            base ("phone-paste-mouse");
        }

        protected override bool setup_device (int raw_fd) {
            if (c_ioctl (raw_fd, ui_set_evbit (), (ulong) EV_KEY) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_evbit (), (ulong) EV_REL) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_keybit (), (ulong) BTN_LEFT) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_keybit (), (ulong) BTN_RIGHT) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_keybit (), (ulong) BTN_MIDDLE) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_relbit (), (ulong) REL_X) < 0) return false;
            if (c_ioctl (raw_fd, ui_set_relbit (), (ulong) REL_Y) < 0) return false;
            return true;
        }
    }

    private class ToolCmd {
        public string bin;
        public string[] args;
        public ToolCmd (string bin_name, string[] tool_args) {
            bin = bin_name;
            args = tool_args;
        }
    }

    private ToolCmd tc (string bin, string[] rest) {
        return new ToolCmd (bin, rest);
    }

    private GenericArray<ToolCmd> external_list (bool middle) {
        var list = new GenericArray<ToolCmd> ();
        if (middle) {
            list.add (tc ("ydotool", { "click", "0x112" }));
        } else {
            list.add (tc ("ydotool", { "key", "28:1", "28:0" }));
        }
        return list;
    }

    private GenericArray<ToolCmd> clipboard_read_candidates () {
        var list = new GenericArray<ToolCmd> ();
        list.add (tc ("wl-paste", { "--no-newline" }));
        if (!(has_wayland () && !has_x11 ())) {
            list.add (tc ("xclip", { "-selection", "clipboard", "-o" }));
            list.add (tc ("xsel", { "--clipboard", "--output" }));
        }
        return list;
    }

    private GenericArray<ToolCmd> primary_write_candidates () {
        var list = new GenericArray<ToolCmd> ();
        list.add (tc ("wl-copy", { "--primary" }));
        if (!(has_wayland () && !has_x11 ())) {
            list.add (tc ("xclip", { "-selection", "primary" }));
            list.add (tc ("xsel", { "--primary", "--input" }));
        }
        return list;
    }

    private GenericArray<ToolCmd> uri_list_candidates () {
        var list = new GenericArray<ToolCmd> ();
        list.add (tc ("wl-paste", { "-t", "text/uri-list" }));
        if (!(has_wayland () && !has_x11 ())) {
            list.add (tc ("xclip", { "-selection", "clipboard", "-t", "text/uri-list", "-o" }));
            list.add (tc ("xsel", { "--clipboard", "--output", "--format", "text/uri-list" }));
        }
        return list;
    }

    public string[] primary_tool_names () {
        string[] names = {};
        foreach (ToolCmd cand in primary_write_candidates ()) {
            if (which (cand.bin)) {
                names += cand.bin;
            }
        }
        return names;
    }

    public string[] clipboard_tool_names () {
        string[] names = {};
        foreach (ToolCmd cand in clipboard_read_candidates ()) {
            if (which (cand.bin)) {
                names += cand.bin;
            }
        }
        return names;
    }

    public string? read_clipboard () {
        foreach (ToolCmd cand in clipboard_read_candidates ()) {
            uint8[]? out_b = run_capture (cand.bin, cand.args, 500);
            if (out_b != null) {
                return bytes_to_str (out_b);
            }
        }
        return null;
    }

    public bool write_primary (string text) {
        uint8[] data = str_bytes (text);
        foreach (ToolCmd cand in primary_write_candidates ()) {
            RunResult? r = run_tool (cand.bin, cand.args, data, 2000, null, false);
            if (r != null && !r.timed_out && r.exit_code == 0) {
                return true;
            }
        }
        return false;
    }

    public string[] clipboard_share_files () {
        var seen = new HashTable<string, bool> (str_hash, str_equal);
        string[] paths = {};
        foreach (ToolCmd cand in uri_list_candidates ()) {
            uint8[]? out_b = run_capture (cand.bin, cand.args, 500);
            if (out_b != null) {
                foreach (string line in bytes_to_str (out_b).split ("\n")) {
                    string? resolved = resolve_share_line (line);
                    if (resolved != null && !seen.contains (resolved)) {
                        seen.insert (resolved, true);
                        paths += resolved;
                    }
                }
                if (paths.length > 0) {
                    break;
                }
            }
        }
        return paths;
    }

    public string[] clipboard_snapshot (out string text, out string kind) {
        string[] files = clipboard_share_files ();
        if (files.length > 0) {
            text = "";
            kind = "files";
            return files;
        }
        string? t = read_clipboard () ?? "";
        if (t.strip () != "") {
            text = t;
            kind = "text";
            return new string[0];
        }
        text = "";
        kind = "empty";
        return new string[0];
    }

    public class Injector : GLib.Object {
        public UinputKeyboard kb = new UinputKeyboard ();
        public UinputMouse mouse = new UinputMouse ();

        public string backend () {
            if (mouse.available ()) {
                return tr ("uinput（内置虚拟鼠标，无需安装）");
            }
            if (which ("ydotool")) {
                return tr ("外部工具 ydotool");
            }
            return tr ("无（只能手动中键粘贴）");
        }

        public bool enter () {
            if (kb.available () && kb.tap ((uint16) KEY_ENTER)) {
                return true;
            }
            foreach (ToolCmd ext in external_list (false)) {
                RunResult? r = run_tool (ext.bin, ext.args, null, 600, null, false);
                if (r != null && !r.timed_out && r.exit_code == 0) return true;
            }
            return false;
        }

        public bool middle_click () {
            if (mouse.available () && mouse.tap (BTN_MIDDLE)) {
                return true;
            }
            foreach (ToolCmd ext in external_list (true)) {
                RunResult? r = run_tool (ext.bin, ext.args, null, 800, null, false);
                if (r != null && !r.timed_out && r.exit_code == 0) {
                    return true;
                }
            }
            return false;
        }

        public bool selftest_devices () {
            bool ok_key = kb.tap ((uint16) KEY_LEFTCTRL);
            // 只创建鼠标设备，不实际点击
            bool mouse_created = mouse.ensure_open ();
            return ok_key && mouse_created;
        }

        public void close () {
            kb.close ();
            mouse.close ();
        }
    }
}
