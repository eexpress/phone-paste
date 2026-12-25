namespace PhonePaste {

    public uint8[] str_bytes (string s) {
        size_t len = s.length;
        uint8[] b = new uint8[len];
        if (len > 0) {
            Memory.copy (&b[0], (void*) s, len);
        }
        return b;
    }

    public string bytes_to_str (uint8[] data) {
        size_t len = data.length;
        uint8[] buf = new uint8[len + 1];
        if (len > 0) {
            Memory.copy (&buf[0], &data[0], len);
        }
        buf[len] = 0;
        return ((string) (&buf[0])).dup ();
    }

    public class RunResult : GLib.Object {
        public int exit_code = -1;
        public bool timed_out = false;
        public uint8[] out_data = new uint8[0];
    }

    public bool which (string bin_name) {
        return Environment.find_program_in_path (bin_name) != null;
    }

    public bool has_wayland () {
        string? v = Environment.get_variable ("WAYLAND_DISPLAY");
        return v != null && v.length > 0;
    }

    public bool has_x11 () {
        string? v = Environment.get_variable ("DISPLAY");
        return v != null && v.length > 0;
    }

    private string[] build_argv (string bin_name, string[] args) {
        string[] argv = new string[args.length + 2];
        argv[0] = bin_name;
        for (int i = 0; i < args.length; i++) {
            argv[i + 1] = args[i];
        }
        argv[args.length + 1] = null;
        return argv;
    }

    public RunResult? run_tool (string bin_name, string[] args,
                               uint8[]? input_data = null,
                               int timeout_ms = 1500,
                               string? cwd = null,
                               bool capture = true) {
        if (!which (bin_name)) {
            return null;
        }
        string[] argv = build_argv (bin_name, args);
        SpawnFlags flags = SpawnFlags.DO_NOT_REAP_CHILD | SpawnFlags.SEARCH_PATH |
                           SpawnFlags.STDERR_TO_DEV_NULL;
        if (!capture) {
            flags |= SpawnFlags.STDOUT_TO_DEV_NULL;
        }

        Pid child_pid;
        int stdin_fd = -1;
        int stdout_fd = -1;
        int stderr_fd = -1;
        try {
            Process.spawn_async_with_pipes (cwd, argv, null, flags, null,
                                            out child_pid, out stdin_fd, out stdout_fd, out stderr_fd);
        } catch (SpawnError e) {
            return null;
        }

        if (stderr_fd > 0) {
            Posix.close (stderr_fd);
        }

        if (stdin_fd > 0) {
            if (input_data != null && input_data.length > 0) {
                size_t off = 0;
                while (off < input_data.length) {
                    ssize_t w = Posix.write (stdin_fd, (void*) &input_data[off], input_data.length - off);
                    if (w <= 0) {
                        break;
                    }
                    off += (size_t) w;
                }
            }
            Posix.close (stdin_fd);
        }

        if (capture && stdout_fd > 0) {
            Posix.fcntl (stdout_fd, Posix.F_SETFL, Posix.O_NONBLOCK);
        }

        var ba = new ByteArray ();
        int status = 0;
        bool exited = false;
        bool timed_out = false;
        int64 deadline = GLib.get_monotonic_time () + (int64) timeout_ms * 1000;
        uint8[] tmp = new uint8[65536];

        while (true) {
            if (capture && stdout_fd > 0) {
                ssize_t n;
                while ((n = Posix.read (stdout_fd, tmp, tmp.length)) > 0) {
                    if (n > 0) {
                        uint8[] slice = new uint8[n];
                        Memory.copy (slice, tmp, (size_t) n);
                        ba.append (slice);
                    }
                }
            }
            pid_t wp = Posix.waitpid (child_pid, out status, Posix.WNOHANG);
            if (wp == child_pid) {
                exited = true;
                break;
            }
            int64 now = GLib.get_monotonic_time ();
            if (now >= deadline) {
                timed_out = true;
                Posix.kill (child_pid, Posix.Signal.KILL);
                Posix.waitpid (child_pid, out status, 0);
                break;
            }
            Thread.usleep (10000);
        }

        if (capture && stdout_fd > 0) {
            ssize_t n;
            while ((n = Posix.read (stdout_fd, tmp, tmp.length)) > 0) {
                uint8[] slice = new uint8[n];
                Memory.copy (slice, tmp, (size_t) n);
                ba.append (slice);
            }
            Posix.close (stdout_fd);
        } else if (stdout_fd > 0) {
            Posix.close (stdout_fd);
        }

        var res = new RunResult ();
        res.timed_out = timed_out;
        if (!exited && !timed_out) {
            res.exit_code = -1;
        } else {
            int sig = status & 0x7f;
            res.exit_code = (sig == 0) ? ((status >> 8) & 0xff) : (128 + sig);
        }
        uint8[] out_arr = new uint8[ba.len];
        if (ba.len > 0) {
            Memory.copy (&out_arr[0], ba.data, ba.len);
        }
        res.out_data = out_arr;
        return res;
    }

    public uint8[]? run_capture (string bin_name, string[] args, int timeout_ms = 800) {
        RunResult? r = run_tool (bin_name, args, null, timeout_ms, null, true);
        if (r != null && !r.timed_out && r.exit_code == 0) {
            return r.out_data;
        }
        return null;
    }

    public void notify_desktop (string title, string message) {
        run_tool ("notify-send", new string[] { "-a", "phone-paste", title, message },
                  null, 2000, null, false);
    }

    public string human_size (uint64 size) {
        string[] units = { "B", "KiB", "MiB", "GiB" };
        double value = (double) size;
        for (int i = 0; i < units.length; i++) {
            if (value < 1024.0 || i == units.length - 1) {
                if (i == 0) {
                    return @"$(size) B";
                }
                return "%.1f %s".printf (value, units[i]);
            }
            value /= 1024.0;
        }
        return @"$(size) B";
    }

    public string? lan_address () {
        uint8[]? out_b = run_capture ("ip", new string[] { "-4", "-o", "addr" }, 3000);
        if (out_b != null) {
            string text = bytes_to_str (out_b);
            foreach (string line in text.split ("\n")) {
                string[] raw_parts = line.split (" ");
                string[] parts = {};
                foreach (string p in raw_parts) {
                    if (p != "") {
                        parts += p;
                    }
                }
                if (parts.length >= 4 && parts[3].contains ("/")) {
                    string ip = parts[3].split ("/")[0];
                    if (!ip.has_prefix ("127.") && !ip.has_prefix ("169.254.")) {
                        return ip;
                    }
                }
            }
        }
        return null;
    }

    public string download_dir () {
        string home = Environment.get_home_dir ();
        string? env_dir = Environment.get_variable ("XDG_DOWNLOAD_DIR");
        string candidate;
        if (env_dir != null && env_dir != "") {
            candidate = env_dir.replace ("$HOME", home);
        } else {
            string? value = null;
            string config_path = Path.build_filename (home, ".config", "user-dirs.dirs");
            string contents;
            try {
                if (FileUtils.get_contents (config_path, out contents)) {
                    foreach (string line in contents.split ("\n")) {
                        if (line.has_prefix ("XDG_DOWNLOAD_DIR=")) {
                            value = line.substring ("XDG_DOWNLOAD_DIR=".length).strip ().replace ("\"", "");
                            break;
                        }
                    }
                }
            } catch (FileError e) {
                value = null;
            }
            if (value != null && value != "") {
                candidate = value.replace ("$HOME", home);
            } else {
                string zh = Path.build_filename (home, "下载");
                if (FileUtils.test (zh, FileTest.IS_DIR)) {
                    candidate = zh;
                } else {
                    candidate = Path.build_filename (home, "Downloads");
                }
            }
        }
        DirUtils.create_with_parents (candidate, 0755);
        string? real = Posix.realpath (candidate);
        return real ?? candidate;
    }

    public string? safe_upload_filename (string? raw_name) {
        string name = Uri.unescape_string (raw_name ?? "", null) ?? "";
        int slash = name.last_index_of_char ('/');
        if (slash >= 0) {
            name = name.substring (slash + 1);
        }
        name = name.strip ();
        if (name == "" || name == "." || name == "..") {
            return null;
        }
        return name;
    }

    public string unique_upload_path (string directory, string name) {
        string stem = name;
        string suffix = "";
        int dot = name.last_index_of_char ('.');
        if (dot > 0) {
            stem = name.substring (0, dot);
            suffix = name.substring (dot);
        }
        string candidate = Path.build_filename (directory, name);
        int index = 1;
        while (FileUtils.test (candidate, FileTest.EXISTS)) {
            candidate = Path.build_filename (directory, @"$(stem)-$(index)$(suffix)");
            index++;
        }
        return candidate;
    }

    public string? resolve_share_line (string? line_in) {
        string line = (line_in ?? "").strip ();
        if (line == "" || line.has_prefix ("#")) {
            return null;
        }
        if (line.has_prefix ("http://") || line.has_prefix ("https://") || line.has_prefix ("mailto:")) {
            return null;
        }
        if (line.has_prefix ("file://")) {
            string rest = line.substring (7);
            int slash = rest.index_of_char ('/');
            line = slash >= 0 ? rest.substring (slash) : "/";
        }
        line = Uri.unescape_string (line, null) ?? line;
        if (line.has_prefix ("~/")) {
            line = Path.build_filename (Environment.get_home_dir (), line.substring (2));
        }
        if (!FileUtils.test (line, FileTest.EXISTS)) {
            return null;
        }
        string? canon = Posix.realpath (line);
        if (canon != null && FileUtils.test (canon, FileTest.EXISTS)) {
            return canon;
        }
        return line;
    }

    public void remove_dir_recursive (string path) {
        File dir = File.new_for_path (path);
        try {
            FileEnumerator? en = dir.enumerate_children ("standard::name",
                FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null);
            if (en != null) {
                FileInfo? info;
                while ((info = en.next_file (null)) != null) {
                    string child_path = Path.build_filename (path, info.get_name ());
                    File child = File.new_for_path (child_path);
                    if (info.get_file_type () == FileType.DIRECTORY) {
                        remove_dir_recursive (child_path);
                    } else {
                        try {
                            child.delete (null);
                        } catch (Error e) {
                        }
                    }
                }
                en.close (null);
            }
        } catch (Error e) {
        }
        Posix.rmdir (path);
    }

    public string? build_share_zip (string[] paths, out uint8[] data, string? lang = null) {
        data = new uint8[0];
        string tmp_dir = Path.build_filename (Environment.get_tmp_dir (),
            "phone-share-" + random_hex (6));
        if (DirUtils.create_with_parents (tmp_dir, 0700) != 0) {
            return tr_lang (lang, "无法创建临时目录");
        }
        string[] entry_names = new string[paths.length + 1];
        string[] zip_args = new string[paths.length + 4];
        zip_args[0] = "-r";
        zip_args[1] = "-q";
        zip_args[2] = "files.zip";
        for (int i = 0; i < paths.length; i++) {
            string entry_base = Path.get_basename (paths[i]);
            string entry = @"$(i + 1)-$(entry_base)";
            entry_names[i] = entry;
            zip_args[i + 3] = entry;
            string link_path = Path.build_filename (tmp_dir, entry);
            Posix.symlink (paths[i], link_path);
        }
        zip_args[paths.length + 3] = null;

        RunResult? rr = run_tool ("zip", zip_args, null, 120000, tmp_dir, false);
        if (rr == null || rr.exit_code != 0 || rr.timed_out) {
            remove_dir_recursive (tmp_dir);
            return tr_lang (lang, "打包失败（请确认已安装 zip 命令）");
        }
        string zip_path = Path.build_filename (tmp_dir, "files.zip");
        string contents;
        size_t length = 0;
        bool ok = false;
        try {
            ok = FileUtils.get_contents (zip_path, out contents, out length);
            if (ok) {
                data = new uint8[length];
                if (length > 0) {
                    Memory.copy (&data[0], (void*) contents, length);
                }
            }
        } catch (Error e) {
            ok = false;
        }
        remove_dir_recursive (tmp_dir);
        return ok ? null : tr_lang (lang, "读取打包文件失败");
    }

    public string random_hex (int nbytes) {
        uint8[] buf = new uint8[nbytes];
        int fd = Posix.open ("/dev/urandom", Posix.O_RDONLY);
        if (fd >= 0) {
            size_t got = 0;
            while (got < (size_t) nbytes) {
                ssize_t r = Posix.read (fd, (void*) &buf[got], nbytes - got);
                if (r <= 0) {
                    break;
                }
                got += (size_t) r;
            }
            Posix.close (fd);
        } else {
            for (int i = 0; i < nbytes; i++) {
                buf[i] = (uint8) Random.int_range (0, 256);
            }
        }
        var sb = new StringBuilder ();
        for (int i = 0; i < nbytes; i++) {
            sb.append_printf ("%02x", (uint) buf[i]);
        }
        return sb.str;
    }

    public string parse_qs_value (HashTable<string, string> qs, string key) {
        string? v = qs.lookup (key);
        return v ?? "";
    }

    public HashTable<string, string> parse_query (string query) {
        var tbl = new HashTable<string, string> (str_hash, str_equal);
        foreach (string pair in query.split ("&")) {
            if (pair == "") {
                continue;
            }
            int eq = pair.index_of_char ('=');
            string k = eq >= 0 ? pair.substring (0, eq) : pair;
            string v = eq >= 0 ? pair.substring (eq + 1) : "";
            k = Uri.unescape_string (k.replace ("+", " "), null) ?? k;
            v = Uri.unescape_string (v.replace ("+", " "), null) ?? v;
            tbl.insert (k, v);
        }
        return tbl;
    }
}
