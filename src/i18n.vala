namespace PhonePaste {

    [CCode (cname = "newlocale", cheader_filename = "locale.h")]
    private extern void* c_newlocale (int category_mask, string locale, void* base);

    [CCode (cname = "uselocale", cheader_filename = "locale.h")]
    private extern void* c_uselocale (void* locale);

    [CCode (cname = "freelocale", cheader_filename = "locale.h")]
    private extern void c_freelocale (void* locale);

    // glibc 的 LC_MESSAGES = 5，掩码为 1 << LC_MESSAGES（本项目仅面向 Linux）
    private const int LC_MESSAGES_MASK = 1 << 5;

    public const string[] SUPPORTED_LANGS = { "zh_CN", "en", "fr", "de", "ja", "ko" };

    // 界面文案统一走 gettext：源码里的中文是 msgid，译文在 po/ 目录。
    // 函数名不用 _()：Vala 会把它原样输出成 C 函数 _，与 glib 的 _() 宏冲突。
    public string tr (string msgid) {
        return GLib.dgettext (PhonePasteConfig.GETTEXT_PACKAGE, msgid);
    }

    // 把 zh-CN / en-US / de_DE.UTF-8 等标签归一为本项目的语言代号；不支持时返回 null。
    public string? normalize_lang (string? tag) {
        if (tag == null) return null;
        string s = tag.strip ().down ().replace ("_", "-");
        int cut = s.index_of_char ('.');
        if (cut > 0) s = s.substring (0, cut);
        cut = s.index_of_char ('@');
        if (cut > 0) s = s.substring (0, cut);
        if (s.has_prefix ("zh")) return "zh_CN";
        if (s.has_prefix ("en")) return "en";
        if (s.has_prefix ("fr")) return "fr";
        if (s.has_prefix ("de")) return "de";
        if (s.has_prefix ("ja")) return "ja";
        if (s.has_prefix ("ko")) return "ko";
        return null;
    }

    // 按浏览器 Accept-Language（逗号分隔、带 q 权重）挑选首个受支持语言；都没有则返回 null 跟随系统。
    public string? negotiate_lang (string? accept_language, string? query_lang) {
        string? forced = normalize_lang (query_lang);
        if (forced != null) return forced;
        if (accept_language == null) return null;

        double best_q = 0.0;
        string? best = null;
        foreach (string item in accept_language.split (",")) {
            string[] parts = item.strip ().split (";");
            string? code = normalize_lang (parts[0]);
            if (code == null) continue;
            double q = 1.0;
            for (int i = 1; i < parts.length; i++) {
                string p = parts[i].strip ().down ();
                if (p.has_prefix ("q=")) {
                    q = double.parse (p.substring (2));
                }
            }
            if (q > best_q) {
                best_q = q;
                best = code;
            }
        }
        return best_q > 0 ? best : null;
    }

    private string locale_for_lang (string code) {
        switch (code) {
            case "zh_CN": return "zh_CN.UTF-8";
            case "en": return "en_US.UTF-8";
            case "fr": return "fr_FR.UTF-8";
            case "de": return "de_DE.UTF-8";
            case "ja": return "ja_JP.UTF-8";
            case "ko": return "ko_KR.UTF-8";
            default: return "C.UTF-8";
        }
    }

    // lang 为 null 时跟随系统 locale；指定 lang 时用 uselocale 在线程内临时切换 LC_MESSAGES，
    // 避免 HTTP 多线程服务因修改进程级 setlocale 互相污染。
    // xgettext 用 --keyword=tr_lang:2 提取第二个参数（msgid）。
    public string tr_lang (string? lang, string msgid) {
        if (lang == null) return tr (msgid);
        void* loc = c_newlocale (LC_MESSAGES_MASK, locale_for_lang (lang), null);
        if (loc == null) return tr (msgid);
        void* old = c_uselocale (loc);
        string res = GLib.dgettext (PhonePasteConfig.GETTEXT_PACKAGE, msgid).dup ();
        c_uselocale (old);
        c_freelocale (loc);
        return res;
    }

    public string html_escape (string s) {
        return s.replace ("&", "&amp;")
                .replace ("<", "&lt;")
                .replace (">", "&gt;")
                .replace ("\"", "&quot;")
                .replace ("\n", "&#10;");
    }

    // 翻译目录查找顺序：PHONE_PASTE_LOCALEDIR 环境变量 → 安装前缀的 share/locale
    // → 可执行文件旁边的 po/（meson builddir 目录就是这种布局）→ <bindir>/../share/locale。
    public string find_localedir () {
        var dirs = new GenericArray<string> ();
        var env = Environment.get_variable ("PHONE_PASTE_LOCALEDIR");
        if (env != null && env != "") dirs.add (env);
        dirs.add (PhonePasteConfig.LOCALEDIR);

        string exe = "";
        try {
            exe = FileUtils.read_link ("/proc/self/exe");
        } catch (Error e) {
            exe = "";
        }
        if (exe != "" && exe.has_prefix ("/")) {
            var bindir = GLib.Path.get_dirname (exe);
            dirs.add (GLib.Path.build_filename (bindir, "po"));
            dirs.add (GLib.Path.build_filename (GLib.Path.get_dirname (bindir), "share", "locale"));
        }

        unowned string[] lang_names = Intl.get_language_names ();
        foreach (var dir in dirs) {
            foreach (string name in lang_names) {
                string lang = name;
                int cut = lang.index_of_char ('.');
                if (cut > 0) lang = lang.substring (0, cut);
                cut = lang.index_of_char ('@');
                if (cut > 0) lang = lang.substring (0, cut);
                var mo = GLib.Path.build_filename (dir, lang, "LC_MESSAGES",
                                                   PhonePasteConfig.GETTEXT_PACKAGE + ".mo");
                if (FileUtils.test (mo, FileTest.IS_REGULAR)) return dir;
            }
        }

        return PhonePasteConfig.LOCALEDIR;
    }
}
