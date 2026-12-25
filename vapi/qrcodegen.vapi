[CCode (cheader_filename = "qrcodegen.h")]
namespace QrCodeGen {
    [CCode (cname = "qrcodegen_encodeText")]
    public static bool encode_text (
        string text,
        [CCode (array_length = false)] uint8[] temp_buffer,
        [CCode (array_length = false)] uint8[] qrcode_buffer,
        int ecl, int min_version, int max_version, int mask, bool boost_ecl);

    [CCode (cname = "qrcodegen_getSize")]
    public static int get_size ([CCode (array_length = false)] uint8[] qrcode_buffer);

    [CCode (cname = "qrcodegen_getModule")]
    public static bool get_module ([CCode (array_length = false)] uint8[] qrcode_buffer, int x, int y);
}
