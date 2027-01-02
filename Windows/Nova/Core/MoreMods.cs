using System.Buffers.Binary;

namespace Nova;

/// The sounds your character makes. They are files inside Roblox.
public static class MoveSound {
    public static readonly Dictionary<string, string> Spots = new() {
        ["action_jump.mp3"] = "Jump", ["action_jump_land.mp3"] = "Land", ["action_footsteps_plastic.mp3"] = "Walk", ["action_swim.mp3"] = "Swim", ["impact_water.mp3"] = "Fall in water", ["action_falling.ogg"] = "Fall", ["action_get_up.mp3"] = "Get up"
    };
    /// OGG, or MP3 with or without a title in front.
    public static bool Fits(ReadOnlySpan<byte> d) => d.Length is >= 4 and <= 2_000_000 && (d.StartsWith("OggS"u8) || d.StartsWith("ID3"u8) || d[0] == 0xFF && (d[1] & 0xE0) == 0xE0 && (d[1] & 6) != 0);
}

/// Other colors for Roblox's emojis. The letters stay the same, only the font's list of colors changes.
public static class EmojiFont {
    public static readonly string[] Styles = ["Black and white", "Gold", "Ice", "Pastel", "Neon"];
    static (double R, double G, double B) Color(string style, double r, double g, double b) {
        var light = r * .3 + g * .59 + b * .11; double Strong(double x) => light + (x - light) * 1.9;
        return style switch {
            "Black and white" => (light, light, light), "Gold" => (.22 + light, .1 + light * .78, light * .38), "Ice" => (light * .72, .1 + light * .84, .3 + light * .8),
            "Pastel" => (r * .5 + .5, g * .5 + .5, b * .5 + .5), _ => (Strong(r), Strong(g), Strong(b))
        };
    }
    /// Null when the font has no list of colors.
    public static byte[]? Recolor(byte[] font, string style) {
        var b = (byte[])font.Clone(); int Short(int i) => BinaryPrimitives.ReadUInt16BigEndian(b.AsSpan(i)); long Long(int i) => BinaryPrimitives.ReadUInt32BigEndian(b.AsSpan(i)); void Put(int i, uint v) => BinaryPrimitives.WriteUInt32BigEndian(b.AsSpan(i), v);
        uint Sum(int from, int count) { uint total = 0; for (var i = 0; i < count && from + i < b.Length; i++) total += (uint)b[from + i] << 24 - 8 * (i % 4); return total; }
        if (b.Length <= 12 || b.Length < 12 + Short(4) * 16) return null;
        (int Entry, int Start, int Size)? Table(ReadOnlySpan<byte> name) { for (var i = 0; i < Short(4); i++) { var e = 12 + i * 16; if (b.AsSpan(e, 4).SequenceEqual(name)) return Long(e + 8) + Long(e + 12) <= b.Length && Long(e + 12) >= 12 ? (e, (int)Long(e + 8), (int)Long(e + 12)) : null; } return null; }
        if (Table("CPAL"u8) is not { } colors || Table("head"u8) is not { } head) return null;
        long first = colors.Start + Long(colors.Start + 8); var many = Short(colors.Start + 6); if (many == 0 || first + many * 4 > colors.Start + colors.Size) return null;
        static byte Whole(double x) => (byte)Math.Round(Math.Clamp(x, 0, 1) * 255, MidpointRounding.AwayFromZero);
        for (var i = 0; i < many; i++) { var at = (int)first + i * 4; var c = Color(style, b[at + 2] / 255.0, b[at + 1] / 255.0, b[at] / 255.0); (b[at], b[at + 1], b[at + 2]) = (Whole(c.B), Whole(c.G), Whole(c.R)); } // Blue, green, red, and how solid it is.
        // Fonts carry sums over their own bytes.
        Put(colors.Entry + 4, Sum(colors.Start, colors.Size)); Put(head.Start + 8, 0); Put(head.Start + 8, unchecked(0xB1B0AFBA - Sum(0, b.Length))); return b;
    }
}
