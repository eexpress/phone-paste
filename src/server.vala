namespace PhonePaste {

    private const int MAX_TEXT_CHARS = 200000;

    public class HttpServer : GLib.Object {
        public string access_token;
        public Injector injector;
        private ThreadedSocketService service;
        private uint16 port;
        private string host;
        private Mutex paste_lock;
        private bool started = false;

        public HttpServer (string token, uint16 port, string host, Injector injector) {
            this.access_token = token;
            this.injector = injector;
            this.port = port;
            this.host = host;
        }

        public void start () throws Error {
            service = new ThreadedSocketService (64);
            if (host == "0.0.0.0") {
                service.add_inet_port (port, null);
            } else {
                InetAddress? ia = new InetAddress.from_string (host);
                if (ia == null) {
                    throw new IOError.FAILED (tr ("无效监听地址: ") + host);
                }
                var addr = new InetSocketAddress (ia, port);
                SocketAddress effective;
                service.add_address (addr, SocketType.STREAM, SocketProtocol.TCP, null, out effective);
            }
            service.run.connect ((conn, source_object) => {
                handle_connection (conn);
                return true;
            });
            service.start ();
            started = true;
        }

        public void stop () {
            if (!started) {
                return;
            }
            service.stop ();
            service.close ();
            started = false;
        }

        private static string reason_phrase (int code) {
            switch (code) {
                case 200: return "OK";
                case 400: return "Bad Request";
                case 403: return "Forbidden";
                case 404: return "Not Found";
                case 500: return "Internal Server Error";
                default: return "OK";
            }
        }

        private static string json_err (string msg) {
            return "{\"ok\":false,\"error\":" + json_quote (msg) + "}";
        }

        private void handle_connection (SocketConnection conn) {
            InputStream input = conn.input_stream;
            OutputStream output = conn.output_stream;
            try {
                uint8[] hdr = new uint8[65536];
                size_t hlen = 0;
                uint8[] one = new uint8[1];
                bool header_done = false;
                while (hlen < hdr.length) {
                    ssize_t n = input.read (one);
                    if (n <= 0) {
                        break;
                    }
                    hdr[hlen++] = one[0];
                    if (hlen >= 4 && hdr[hlen - 4] == '\r' && hdr[hlen - 3] == '\n' &&
                        hdr[hlen - 2] == '\r' && hdr[hlen - 1] == '\n') {
                        header_done = true;
                        break;
                    }
                }
                if (!header_done || hlen == 0) {
                    try { conn.close (); } catch (Error e) {}
                    return;
                }

                uint8[] exact_hdr = new uint8[hlen];
                Memory.copy (&exact_hdr[0], &hdr[0], hlen);
                string header_text = bytes_to_str (exact_hdr);
                string[] lines = header_text.split ("\r\n");
                string[] req_parts = lines[0].split (" ");
                if (req_parts.length < 2) {
                    send_json (output, 400, json_err (tr ("请求格式错误")));
                    try { conn.close (); } catch (Error e) {}
                    return;
                }
                string method = req_parts[0];
                string target = req_parts[1];

                var headers = new HashTable<string, string> (str_hash, str_equal);
                for (int i = 1; i < lines.length; i++) {
                    string line = lines[i];
                    if (line == "") break;
                    int colon = line.index_of_char (':');
                    if (colon > 0) {
                        string k = line.substring (0, colon).strip ().down ();
                        string v = line.substring (colon + 1).strip ();
                        headers.insert (k, v);
                    }
                }

                int64 content_length = 0;
                string? cl_val = headers.lookup ("content-length");
                if (cl_val != null && cl_val != "") {
                    content_length = int64.parse (cl_val);
                    if (content_length < 0) content_length = 0;
                }

                string[] url_parts = target.split ("?", 2);
                string raw_path = url_parts[0];
                string query = url_parts.length > 1 ? url_parts[1] : "";
                var qs = parse_query (query);
                string? lang = negotiate_lang (headers.lookup ("accept-language"), qs.lookup ("lang"));

                if (qs.lookup ("token") != access_token) {
                    send_json (output, 403, json_err (tr_lang (lang, "token 无效")));
                    drain_and_close (input, content_length);
                    try { conn.close (); } catch (Error e) {}
                    return;
                }

                string[] segments = {};
                foreach (string seg in raw_path.split ("/")) {
                    if (seg != "") segments += seg;
                }

                if (method == "GET") {
                    if (segments.length == 0 || (segments.length == 1 && segments[0] == "index.html")) {
                        send_text (output, 200, render_page (access_token, lang), "text/html; charset=utf-8");
                    } else if (segments.length == 1 && segments[0] == "clipboard") {
                        handle_clipboard_snapshot (output, lang);
                    } else if (segments.length == 2 && segments[0] == "dl") {
                        handle_share_file (output, segments[1], lang);
                    } else if (segments.length == 1 && segments[0] == "dl.zip") {
                        handle_share_zip (output, qs, lang);
                    } else {
                        send_json (output, 404, json_err ("not found"));
                    }
                } else if (method == "POST") {
                    if (raw_path == "/upload") {
                        handle_upload (input, output, headers, content_length, lang);
                    } else if (raw_path == "/paste") {
                        handle_paste (input, output, content_length, lang);
                    } else {
                        send_json (output, 404, json_err ("not found"));
                    }
                } else {
                    send_json (output, 404, json_err ("not found"));
                }
            } catch (Error e) {
            }
            try { conn.close (); } catch (Error e) {}
        }

        private void drain_and_close (InputStream input, int64 remaining) {
            try {
                while (remaining > 0) {
                    int want = remaining < 8192 ? (int) remaining : 8192;
                    uint8[] tmp = new uint8[want];
                    ssize_t n = input.read (tmp);
                    if (n <= 0) break;
                    remaining -= n;
                }
            } catch (Error e) {}
        }

        private uint8[]? read_exact (InputStream input, int64 length) {
            if (length < 0 || length > 64L * 1024 * 1024) {
                return null;
            }
            uint8[] data = new uint8[(size_t) length];
            size_t off = 0;
            try {
                while (off < (size_t) length) {
                    uint8[] chunk = new uint8[(size_t) (length - off > 65536 ? 65536 : length - off)];
                    ssize_t n = input.read (chunk);
                    if (n <= 0) break;
                    Memory.copy (&data[off], &chunk[0], (size_t) n);
                    off += (size_t) n;
                }
            } catch (Error e) {
                return null;
            }
            if (off != (size_t) length) return null;
            return data;
        }

        private void write_all_bytes (OutputStream output, uint8[] data) throws Error {
            size_t w_all;
            output.write_all (data, out w_all);
            output.flush ();
        }

        private void send_response (OutputStream output, int code, uint8[] body,
                                    string ctype, HashTable<string, string>? extra = null) throws Error {
            var sb = new StringBuilder ();
            sb.append_printf ("HTTP/1.1 %d %s\r\n", code, reason_phrase (code));
            sb.append_printf ("Content-Type: %s\r\n", ctype);
            sb.append_printf ("Content-Length: %zu\r\n", body.length);
            sb.append ("Cache-Control: no-store\r\n");
            sb.append ("Connection: close\r\n");
            if (extra != null) {
                string? cd = extra.lookup ("Content-Disposition");
                if (cd != null) {
                    sb.append_printf ("Content-Disposition: %s\r\n", cd);
                }
            }
            sb.append ("\r\n");
            write_all_bytes (output, str_bytes (sb.str));
            if (body.length > 0) {
                write_all_bytes (output, body);
            }
        }

        private void send_text (OutputStream output, int code, string text, string ctype) throws Error {
            send_response (output, code, str_bytes (text), ctype);
        }

        private void send_json (OutputStream output, int code, string json) throws Error {
            send_text (output, code, json, "application/json; charset=utf-8");
        }

        private void handle_paste (InputStream input, OutputStream output, int64 length, string? lang) throws Error {
            if (length > 4L * 1024 * 1024) {
                send_json (output, 400, json_err (tr_lang (lang, "请求体过大")));
                return;
            }
            uint8[]? raw = read_exact (input, length);
            if (raw == null) {
                send_json (output, 400, json_err (tr_lang (lang, "读取请求体失败")));
                return;
            }
            JVal? root = json_parse (bytes_to_str (raw));
            if (root == null || root.type != JType.OBJ) {
                send_json (output, 400, json_err (tr_lang (lang, "JSON 解析失败")));
                return;
            }
            string text = "";
            bool enter_after = false;
            JVal? tv = root.obj.lookup ("text");
            if (tv != null && tv.type == JType.STR) {
                text = tv.sval;
            }
            JVal? ev = root.obj.lookup ("enter");
            if (ev != null) {
                if (ev.type == JType.BOOL) enter_after = ev.bval;
                else if (ev.type == JType.NUM) enter_after = ev.nval != 0;
                else if (ev.type == JType.STR) enter_after = ev.sval != "" && ev.sval != "false";
            }

            if (text == "") {
                send_json (output, 400, json_err (tr_lang (lang, "文本为空")));
                return;
            }
            if (text.char_count () > MAX_TEXT_CHARS) {
                send_json (output, 400, json_err (tr_lang (lang, "文本过长（上限 %d 字符）").printf (MAX_TEXT_CHARS)));
                return;
            }

            lock (paste_lock) {
                if (!write_primary (text)) {
                    send_json (output, 500, json_err (tr_lang (lang, "写 PRIMARY 选区失败")));
                    return;
                }
                Thread.usleep (150000);
                if (!injector.middle_click ()) {
                    send_json (output, 200,
                        "{\"ok\":true,\"warning\":" +
                        json_quote (tr_lang (lang, "文本已写入 PRIMARY 选区，但无法自动点中键，请在目标框内手动按中键粘贴")) + "}");
                    return;
                }
                if (enter_after) {
                    Thread.usleep (60000);
                    injector.enter ();
                }
            }
            send_json (output, 200, "{\"ok\":true}");
        }

        private void handle_clipboard_snapshot (OutputStream output, string? lang) throws Error {
            string text;
            string kind;
            string[] files = clipboard_snapshot (out text, out kind);
            var sb = new StringBuilder ("{\"ok\":true,\"kind\":");
            sb.append (json_quote (kind));
            sb.append (",\"files\":[");
            for (int i = 0; i < files.length; i++) {
                string path = files[i];
                string size_json = "null";
                string size_text = tr_lang (lang, "未知");
                bool is_dir = false;
                try {
                    FileInfo info = File.new_for_path (path).query_info (
                        "standard::size,standard::type", FileQueryInfoFlags.NONE);
                    uint64 sz = info.get_size ();
                    size_json = @"$(sz)";
                    size_text = human_size (sz);
                    is_dir = info.get_file_type () == FileType.DIRECTORY;
                } catch (Error e) {}
                if (i > 0) sb.append_c (',');
                sb.append_printf ("{\"id\":%d,\"name\":%s,\"size\":%s,\"size_text\":%s,\"dir\":%s}",
                    i, json_quote (Path.get_basename (path)), size_json, json_quote (size_text),
                    is_dir ? "true" : "false");
            }
            sb.append_printf ("],\"count\":%d,\"text\":%s}", files.length, json_quote (text));
            send_json (output, 200, sb.str);
        }

        private string[]? selected_share_paths (HashTable<string, string> qs, string? lang,
                                                out string err_json, out int err_code) {
            string[] files = clipboard_snapshot_files_only ();
            string ids_token = parse_qs_value (qs, "ids");
            err_json = "";
            err_code = 200;
            if (ids_token == "") {
                return files;
            }
            string[] selected = {};
            foreach (string tok in ids_token.split (",")) {
                if (!is_digits (tok)) {
                    err_code = 400;
                    err_json = json_err (tr_lang (lang, "无效的文件编号"));
                    return null;
                }
                int64 idx = int64.parse (tok);
                if (idx < 0 || idx >= files.length) {
                    err_code = 404;
                    err_json = json_err (tr_lang (lang, "文件编号不存在"));
                    return null;
                }
                selected += files[idx];
            }
            return selected;
        }

        private string[] clipboard_snapshot_files_only () {
            string t, k;
            return clipboard_snapshot (out t, out k);
        }

        private bool is_digits (string s) {
            if (s.length == 0) return false;
            for (long i = 0; i < (long) s.length; i++) {
                if (s[i] < '0' || s[i] > '9') return false;
            }
            return true;
        }

        private void handle_share_file (OutputStream output, string index_text, string? lang) throws Error {
            string[] files = clipboard_snapshot_files_only ();
            if (!is_digits (index_text)) {
                send_json (output, 400, json_err (tr_lang (lang, "无效的文件编号")));
                return;
            }
            int64 index = int64.parse (index_text);
            if (index < 0 || index >= files.length) {
                send_json (output, 404, json_err (tr_lang (lang, "文件编号不存在")));
                return;
            }
            string path = files[(int) index];
            if (!FileUtils.test (path, FileTest.EXISTS)) {
                send_json (output, 404, json_err (tr_lang (lang, "文件已不存在")));
                return;
            }
            if (FileUtils.test (path, FileTest.IS_DIR)) {
                send_json (output, 400, json_err (tr_lang (lang, "目录请使用 ZIP 打包下载")));
                return;
            }

            string fname = Path.get_basename (path);
            string ctype = "application/octet-stream";
            bool uncertain;
            string mime_type = ContentType.guess (fname, null, out uncertain);
            if (mime_type != null) {
                string? mt = ContentType.get_mime_type (mime_type);
                if (mt != null) ctype = mt;
            }

            File f = File.new_for_path (path);
            FileInfo info = f.query_info ("standard::size", FileQueryInfoFlags.NONE, null);
            uint64 size = info.get_size ();

            var hdr = new StringBuilder ();
            hdr.append ("HTTP/1.1 200 OK\r\n");
            hdr.append_printf ("Content-Type: %s\r\n", ctype);
            hdr.append_printf ("Content-Length: %s\r\n", size.to_string ());
            hdr.append ("Cache-Control: no-store\r\n");
            hdr.append ("Connection: close\r\n");
            hdr.append_printf ("Content-Disposition: attachment; filename*=UTF-8''%s\r\n",
                Uri.escape_string (fname, null, false));
            hdr.append ("\r\n");
            write_all_bytes (output, str_bytes (hdr.str));

            FileInputStream fis = f.read (null);
            size_t w_all;
            uint8[] rbuf = new uint8[65536];
            while (true) {
                ssize_t n = fis.read (rbuf);
                if (n <= 0) break;
                if (n == (ssize_t) rbuf.length) {
                    output.write_all (rbuf, out w_all);
                } else {
                    uint8[] part = new uint8[n];
                    Memory.copy (&part[0], &rbuf[0], (size_t) n);
                    output.write_all (part, out w_all);
                }
            }
            output.flush ();
            fis.close ();
        }

        private void handle_share_zip (OutputStream output, HashTable<string, string> qs, string? lang) throws Error {
            string err_json;
            int err_code;
            string[]? selected = selected_share_paths (qs, lang, out err_json, out err_code);
            if (selected == null) {
                send_json (output, err_code, err_json);
                return;
            }
            if (selected.length == 0) {
                send_json (output, 404, json_err (tr_lang (lang, "没有可下载的文件")));
                return;
            }
            uint8[] zip_data;
            string? err = build_share_zip (selected, out zip_data, lang);
            if (err != null) {
                send_json (output, 500, json_err (err));
                return;
            }
            var extra = new HashTable<string, string> (str_hash, str_equal);
            extra.insert ("Content-Disposition", "attachment; filename*=UTF-8''files.zip");
            send_response (output, 200, zip_data, "application/zip", extra);
        }

        private void handle_upload (InputStream input, OutputStream output,
                                    HashTable<string, string> headers, int64 length,
                                    string? lang) throws Error {
            string? name = safe_upload_filename (headers.lookup ("x-filename") ?? "");
            if (name == null) {
                send_json (output, 400, json_err (tr_lang (lang, "缺少有效文件名")));
                return;
            }
            if (length <= 0) {
                send_json (output, 400, json_err (tr_lang (lang, "文件为空")));
                return;
            }

            string directory = download_dir ();
            string target = unique_upload_path (directory, name);
            string saved_name = Path.get_basename (target);
            bool ok = false;
            int err_status = 400;
            string? err_msg = null;
            try {
                FileOutputStream fos = File.new_for_path (target).create (FileCreateFlags.NONE);
                size_t w_all;
                int64 remaining = length;
                while (remaining > 0) {
                    size_t want = remaining < 65536 ? (size_t) remaining : 65536;
                    uint8[] chunk = new uint8[want];
                    ssize_t n = input.read (chunk);
                    if (n <= 0) break;
                    if ((size_t) n == want) {
                        fos.write_all (chunk, out w_all);
                    } else {
                        uint8[] part = new uint8[n];
                        Memory.copy (&part[0], &chunk[0], (size_t) n);
                        fos.write_all (part, out w_all);
                    }
                    remaining -= n;
                }
                fos.close ();
                ok = (remaining == 0);
                if (!ok) {
                    Posix.unlink (target);
                    err_msg = tr_lang (lang, "上传数据不完整");
                }
            } catch (Error e) {
                Posix.unlink (target);
                err_status = 500;
                err_msg = tr_lang (lang, "保存失败：%s").printf (e.message);
            }

            if (!ok) {
                send_json (output, err_status,
                           json_err (err_msg ?? tr_lang (lang, "上传失败")));
                return;
            }

            notify_desktop (tr_lang (lang, "手机文件已上传"),
                tr_lang (lang, "%s（%s）\n保存到 %s").printf (saved_name, human_size ((uint64) length), directory));
            send_json (output, 200,
                "{\"ok\":true,\"filename\":" + json_quote (saved_name) +
                ",\"directory\":" + json_quote (directory) + "}");
        }
    }
}
