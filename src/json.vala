namespace PhonePaste {

    public enum JType {
        NIL,
        BOOL,
        NUM,
        STR,
        ARR,
        OBJ
    }

    public class JVal : GLib.Object {
        public JType type = JType.NIL;
        public bool bval = false;
        public double nval = 0.0;
        public string sval = "";
        public GenericArray<JVal>? arr = null;
        public HashTable<string, JVal>? obj = null;
    }

    private uint hex_val (char c) {
        if (c >= '0' && c <= '9') return (uint) (c - '0');
        if (c >= 'a' && c <= 'f') return (uint) (c - 'a' + 10);
        if (c >= 'A' && c <= 'F') return (uint) (c - 'A' + 10);
        return 0;
    }

    private uint parse_hex4 (string h) {
        return (hex_val (h[0]) << 12) | (hex_val (h[1]) << 8) | (hex_val (h[2]) << 4) | hex_val (h[3]);
    }

    private void append_utf8_cp (StringBuilder sb, uint cp) {
        if (cp <= 0x7f) {
            sb.append_c ((char) cp);
        } else if (cp <= 0x7ff) {
            sb.append_c ((char) (0xc0 | (cp >> 6)));
            sb.append_c ((char) (0x80 | (cp & 0x3f)));
        } else if (cp <= 0xffff) {
            sb.append_c ((char) (0xe0 | (cp >> 12)));
            sb.append_c ((char) (0x80 | ((cp >> 6) & 0x3f)));
            sb.append_c ((char) (0x80 | (cp & 0x3f)));
        } else {
            sb.append_c ((char) (0xf0 | (cp >> 18)));
            sb.append_c ((char) (0x80 | ((cp >> 12) & 0x3f)));
            sb.append_c ((char) (0x80 | ((cp >> 6) & 0x3f)));
            sb.append_c ((char) (0x80 | (cp & 0x3f)));
        }
    }

    private class JsonParser {
        private string s;
        private long pos = 0;
        private long len;

        public JsonParser (string text) {
            s = text;
            len = (long) s.length;
        }

        private void skip_ws () {
            while (pos < len) {
                char c = s[pos];
                if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
                    pos++;
                } else {
                    break;
                }
            }
        }

        public JVal? parse_value () {
            skip_ws ();
            if (pos >= len) {
                return null;
            }
            char c = s[pos];
            if (c == '{') {
                return parse_object ();
            } else if (c == '[') {
                return parse_array ();
            } else if (c == '"') {
                string? str = parse_string ();
                if (str == null) {
                    return null;
                }
                var v = new JVal ();
                v.type = JType.STR;
                v.sval = str;
                return v;
            } else if (c == 't' && len - pos >= 4 && s.substring (pos, 4) == "true") {
                pos += 4;
                var v = new JVal ();
                v.type = JType.BOOL;
                v.bval = true;
                return v;
            } else if (c == 'f' && len - pos >= 5 && s.substring (pos, 5) == "false") {
                pos += 5;
                var v = new JVal ();
                v.type = JType.BOOL;
                return v;
            } else if (c == 'n' && len - pos >= 4 && s.substring (pos, 4) == "null") {
                pos += 4;
                return new JVal ();
            } else if (c == '-' || (c >= '0' && c <= '9')) {
                long start = pos;
                while (pos < len && ((s[pos] >= '0' && s[pos] <= '9') || s[pos] == '-' ||
                                     s[pos] == '+' || s[pos] == '.' || s[pos] == 'e' || s[pos] == 'E')) {
                    pos++;
                }
                var v = new JVal ();
                v.type = JType.NUM;
                v.nval = double.parse (s.substring (start, pos - start));
                return v;
            }
            return null;
        }

        private string? parse_string () {
            if (s[pos] != '"') {
                return null;
            }
            pos++;
            var sb = new StringBuilder ();
            while (pos < len) {
                char c = s[pos++];
                if (c == '"') {
                    return sb.str;
                }
                if (c != '\\') {
                    sb.append_c (c);
                    continue;
                }
                if (pos >= len) {
                    return null;
                }
                char esc = s[pos++];
                switch (esc) {
                    case '"': sb.append_c ('"'); break;
                    case '\\': sb.append_c ('\\'); break;
                    case '/': sb.append_c ('/'); break;
                    case 'b': sb.append_c ('\b'); break;
                    case 'f': sb.append_c ('\f'); break;
                    case 'n': sb.append_c ('\n'); break;
                    case 'r': sb.append_c ('\r'); break;
                    case 't': sb.append_c ('\t'); break;
                    case 'u': {
                        if (pos + 4 > len) {
                            return null;
                        }
                        string hex = s.substring (pos, 4);
                        uint cp = parse_hex4 (hex);
                        pos += 4;
                        if (cp >= 0xd800 && cp <= 0xdbff && pos + 6 <= len &&
                            s[pos] == '\\' && s[pos + 1] == 'u') {
                            string hex2 = s.substring (pos + 2, 4);
                            uint cp2 = parse_hex4 (hex2);
                            if (cp2 >= 0xdc00 && cp2 <= 0xdfff) {
                                pos += 6;
                                cp = 0x10000 + ((cp - 0xd800) << 10) + (cp2 - 0xdc00);
                            }
                        }
                        append_utf8_cp (sb, cp);
                        break;
                    }
                    default:
                        return null;
                }
            }
            return null;
        }

        private JVal? parse_object () {
            pos++; // '{'
            var tbl = new HashTable<string, JVal> (str_hash, str_equal);
            skip_ws ();
            if (pos < len && s[pos] == '}') {
                pos++;
            } else {
                while (true) {
                    skip_ws ();
                    if (pos >= len || s[pos] != '"') {
                        return null;
                    }
                    string? key = parse_string ();
                    if (key == null) {
                        return null;
                    }
                    skip_ws ();
                    if (pos >= len || s[pos] != ':') {
                        return null;
                    }
                    pos++;
                    JVal? val = parse_value ();
                    if (val == null) {
                        return null;
                    }
                    tbl.insert (key, val);
                    skip_ws ();
                    if (pos < len && s[pos] == ',') {
                        pos++;
                        continue;
                    }
                    if (pos < len && s[pos] == '}') {
                        pos++;
                        break;
                    }
                    return null;
                }
            }
            var v = new JVal ();
            v.type = JType.OBJ;
            v.obj = tbl;
            return v;
        }

        private JVal? parse_array () {
            pos++; // '['
            var list = new GenericArray<JVal> ();
            skip_ws ();
            if (pos < len && s[pos] == ']') {
                pos++;
            } else {
                while (true) {
                    JVal? val = parse_value ();
                    if (val == null) {
                        return null;
                    }
                    list.add (val);
                    skip_ws ();
                    if (pos < len && s[pos] == ',') {
                        pos++;
                        continue;
                    }
                    if (pos < len && s[pos] == ']') {
                        pos++;
                        break;
                    }
                    return null;
                }
            }
            var v = new JVal ();
            v.type = JType.ARR;
            v.arr = list;
            return v;
        }
    }

    public JVal? json_parse (string text) {
        var p = new JsonParser (text);
        return p.parse_value ();
    }

    public string json_quote (string s) {
        var sb = new StringBuilder ("\"");
        size_t len = s.length;
        for (long i = 0; i < (long) len; i++) {
            uchar c = (uchar) s[i];
            switch (c) {
                case '"': sb.append ("\\\""); break;
                case '\\': sb.append ("\\\\"); break;
                case '\b': sb.append ("\\b"); break;
                case '\f': sb.append ("\\f"); break;
                case '\n': sb.append ("\\n"); break;
                case '\r': sb.append ("\\r"); break;
                case '\t': sb.append ("\\t"); break;
                default:
                    if (c < 0x20) {
                        sb.append_printf ("\\u%04x", (uint) c);
                    } else {
                        sb.append_c ((char) c);
                    }
                    break;
            }
        }
        sb.append_c ('"');
        return sb.str;
    }
}
