namespace PhonePaste {

    public class QrMatrix : GLib.Object {
        public int size = 0;
        public uint8[] modules = new uint8[0];

        public bool encode (string text) {
            // qrcodegen_BUFFER_LEN_MAX = 3918；ecl=1 为 MEDIUM，mask=-1 自动选掩码
            uint8[] temp_buf = new uint8[3918];
            uint8[] qr_buf = new uint8[3918];
            bool ok = QrCodeGen.encode_text (text, temp_buf, qr_buf, 1, 1, 40, -1, true);
            if (!ok) {
                return false;
            }
            size = QrCodeGen.get_size (qr_buf);
            modules = new uint8[size * size];
            for (int y = 0; y < size; y++) {
                for (int x = 0; x < size; x++) {
                    modules[y * size + x] = QrCodeGen.get_module (qr_buf, x, y) ? 1 : 0;
                }
            }
            return true;
        }

        public bool is_dark (int x, int y) {
            return modules[y * size + x] != 0;
        }

    }

    public class QrArea : Gtk.DrawingArea {
        private QrMatrix matrix;

        public QrArea (QrMatrix matrix) {
            this.matrix = matrix;
            set_draw_func (on_draw);
        }

        private void on_draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
            cr.set_source_rgb (1.0, 1.0, 1.0);
            cr.paint ();

            if (matrix.size <= 0) {
                return;
            }
            double total = matrix.size;
            double scale = double.min ((double) width, (double) height) / total;
            double ox = ((double) width - matrix.size * scale) / 2.0;
            double oy = ((double) height - matrix.size * scale) / 2.0;

            cr.set_source_rgb (0.0, 0.0, 0.0);
            for (int y = 0; y < matrix.size; y++) {
                int x = 0;
                while (x < matrix.size) {
                    if (matrix.is_dark (x, y)) {
                        int x0 = x;
                        while (x < matrix.size && matrix.is_dark (x, y)) {
                            x++;
                        }
                        cr.rectangle (ox + x0 * scale, oy + y * scale, (x - x0) * scale, scale);
                    } else {
                        x++;
                    }
                }
            }
            cr.fill ();
        }
    }
}
