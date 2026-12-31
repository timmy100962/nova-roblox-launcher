using System.Buffers.Binary;
using System.Globalization;
using System.IO.Compression;
using System.Numerics;

namespace Nova;

/// The crosshair on the middle of a game. It only draws. It never aims, clicks or reads the game.
public sealed record Crosshair {
    public static readonly string[] Shapes = ["Cross", "Gap cross", "Cross and dot", "Dot", "Circle", "Circle and dot", "Scope", "T shape", "X shape", "Arrow tip", "Square", "Corners", "Diamond", "Triangle", "Star", "Heart"];
    public bool Enabled { get; set; } public string Shape { get; set; } = "Cross and dot"; public string Color { get; set; } = "#FFFFFF";
    public double Size { get; set; } = 26; public double Thickness { get; set; } = 2; public bool Outline { get; set; } = true;
    /// Moves it up, in points.
    public double Nudge { get; set; }
    public Crosshair Checked() => this with {
        Shape = Shapes.Contains(Shape) ? Shape : "Cross and dot", Color = NovaState.Color(Color) ?? "#FFFFFF", Size = Within(Size, 6, 60, 26), Thickness = Within(Thickness, 1, 8, 2), Nudge = Within(Nudge, -40, 40, 0)
    };
    static double Within(double value, double low, double high, double plain) => double.IsFinite(value) ? Math.Clamp(value, low, high) : plain;

    /// How far a spot is from the crosshair's edge, in points. Less than zero is inside. The middle is 0, 0 and y goes up.
    static Func<Vector2, float> Distance(string shape, float r, float t) {
        float half = t / 2, i = r - half; var parts = new List<Func<Vector2, float>>();
        void Line(float ax, float ay, float bx, float by, float more = 0) { // `more` makes the first end longer, to fill a corner.
            Vector2 b = new(bx, by), way = Vector2.Normalize(b - new Vector2(ax, ay)), a = new Vector2(ax, ay) - way * more, middle = (a + b) / 2; var reach = Vector2.Distance(a, b) / 2;
            parts.Add(p => { var d = p - middle; var q = new Vector2(Math.Abs(Vector2.Dot(d, way)) - reach, Math.Abs(d.X * way.Y - d.Y * way.X) - half); return Vector2.Max(q, default).Length() + Math.Min(Math.Max(q.X, q.Y), 0); });
        }
        void Edge(Func<Vector2, float> shape) => parts.Add(p => Math.Abs(shape(p)) - half);
        void Dot(float q) => parts.Add(p => p.Length() - q);
        void Arms(float from, float to, bool top = true) { Line(from, 0, to, 0); Line(-from, 0, -to, 0); Line(0, -from, 0, -to); if (top) Line(0, from, 0, to); }
        void Solid(Vector2[] c) => parts.Add(p => {
            var near = float.MaxValue; var inside = false;
            for (var k = 0; k < c.Length; k++) {
                Vector2 a = c[k], b = c[(k + 1) % c.Length], e = b - a, w = p - a; near = Math.Min(near, (w - e * Math.Clamp(Vector2.Dot(w, e) / e.LengthSquared(), 0, 1)).Length());
                if (a.Y > p.Y != b.Y > p.Y && p.X < e.X * (p.Y - a.Y) / e.Y + a.X) inside = !inside;
            }
            return inside ? -near : near;
        });
        var small = Math.Max(1, t * 0.75f);
        switch (shape) {
            case "Cross": Line(-r, 0, r, 0); Line(0, -r, 0, r); break;
            case "Gap cross": Arms(r * 0.36f, r); break;
            case "Dot": Dot(r * 0.4f); break;
            case "Circle": Edge(p => p.Length() - i); break;
            case "Circle and dot": Edge(p => p.Length() - i); Dot(Math.Max(1.5f, t)); break;
            case "Scope": Edge(p => p.Length() - r * 0.68f); Arms(r * 0.4f, r); break;
            case "T shape": Arms(r * 0.3f, r, false); break;
            case "X shape": foreach (var x in new[] { 1, -1 }) foreach (var y in new[] { 1, -1 }) Line(x * r * 0.25f, y * r * 0.25f, x * r * 0.75f, y * r * 0.75f); break;
            case "Arrow tip": foreach (var x in new[] { 1, -1 }) Line(0, 0, x * r * 0.75f, -r * 0.75f, half); break;
            case "Square": Edge(p => Math.Max(Math.Abs(p.X), Math.Abs(p.Y)) - i); Dot(small); break;
            case "Corners": foreach (var x in new[] { 1, -1 }) foreach (var y in new[] { 1, -1 }) { Line(x * i, y * i, x * i * 0.45f, y * i, half); Line(x * i, y * i, x * i, y * i * 0.45f, half); } Dot(small); break;
            case "Diamond": Edge(p => (Math.Abs(p.X) + Math.Abs(p.Y) - i) * 0.7071f); Dot(small); break;
            case "Triangle": Edge(p => Math.Max(-p.Y, Math.Abs(p.X) * 0.866f + p.Y * 0.5f) - i / 2); Dot(small); break;
            case "Star": Solid([.. Enumerable.Range(0, 10).Select(k => { var (y, x) = MathF.SinCos(MathF.PI / 2 + k * MathF.PI / 5); return new Vector2(x, y) * (k % 2 == 0 ? r : r * 0.42f); })]); break;
            case "Heart": Solid([.. Enumerable.Range(0, 48).Select(k => { // Two curves that mirror each other.
                float s = k < 24 ? k / 24f : (48 - k) / 24f, u = 1 - s; Vector2 a = new(0, -r * 0.85f), b = new(-r * 1.55f, r * 0.25f), c = new(-r * 0.6f, r * 1.25f), d = new(0, r * 0.45f);
                var p = a * u * u * u + b * 3 * u * u * s + c * 3 * u * s * s + d * s * s * s; return k < 24 ? p : p with { X = -p.X }; })]); break;
            default: Arms(r * 0.45f, r); Dot(small); break;
        }
        return p => parts.Min(part => part(p));
    }
    /// BGRA pixels, already multiplied with how solid they are, in a square of `side` points.
    public uint[] Pixels(int side, float scale) {
        var pixels = (int)(side * scale); var all = new uint[pixels * pixels]; float edge = Outline ? 1 : 0, r = Math.Min((float)Size, side - 2 * edge) / 2;
        var distance = Distance(Shape, r, Math.Min((float)Thickness, r)); var tint = uint.Parse(Color.AsSpan(1), NumberStyles.HexNumber);
        for (var y = 0; y < pixels; y++) for (var x = 0; x < pixels; x++) {
            var d = distance(new((x + 0.5f - pixels / 2f) / scale, (pixels / 2f - y - 0.5f) / scale));
            var color = Math.Clamp(0.5f - d * scale, 0, 1); var solid = color + (1 - color) * (Outline ? Math.Clamp(0.5f - (d - edge) * scale, 0, 1) * 0.85f : 0);
            uint Part(int shift) => (uint)MathF.Round((tint >> shift & 255) * color) << shift;
            all[y * pixels + x] = (uint)MathF.Round(solid * 255) << 24 | Part(16) | Part(8) | Part(0);
        }
        return all;
    }
    public byte[] Png(int side = 64, float scale = 1) {
        var width = (int)(side * scale); var rows = new MemoryStream();
        using (var zip = new ZLibStream(rows, CompressionLevel.Fastest, true)) {
            var pixels = Pixels(side, scale);
            for (var i = 0; i < pixels.Length; i++) {
                if (i % width == 0) zip.WriteByte(0);
                var p = pixels[i]; var a = p >> 24; byte Part(int shift) => a == 0 ? (byte)0 : (byte)Math.Min(255, ((p >> shift & 255) * 255 + a / 2) / a);
                zip.Write([Part(16), Part(8), Part(0), (byte)a]);
            }
        }
        var file = new MemoryStream(); file.Write([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]);
        void Chunk(string kind, ReadOnlySpan<byte> data) {
            Span<byte> number = stackalloc byte[4]; byte[] body = [.. System.Text.Encoding.ASCII.GetBytes(kind), .. data];
            var sum = 0xFFFFFFFF; foreach (var b in body) { sum ^= b; for (var k = 0; k < 8; k++) sum = (sum & 1) != 0 ? sum >> 1 ^ 0xEDB88320 : sum >> 1; }
            BinaryPrimitives.WriteInt32BigEndian(number, data.Length); file.Write(number); file.Write(body); BinaryPrimitives.WriteUInt32BigEndian(number, ~sum); file.Write(number);
        }
        var size = new byte[13]; BinaryPrimitives.WriteInt32BigEndian(size, width); BinaryPrimitives.WriteInt32BigEndian(size.AsSpan(4), width); size[8] = 8; size[9] = 6;
        Chunk("IHDR", size); Chunk("IDAT", rows.ToArray()); Chunk("IEND", []); return file.ToArray();
    }
}
