using System.Buffers.Binary;
using System.Numerics;

namespace Nova;

/// DXT1 pictures with smaller copies inside: the format of Roblox's own sky.
public static class Dds {
    static byte[] Header(int size, int levels) {
        var h = new byte[128]; void Put(int word, uint value) => BinaryPrimitives.WriteUInt32LittleEndian(h.AsSpan(word * 4), value);
        Put(0, 0x20534444); Put(1, 124); Put(2, 0xA1007); Put(3, (uint)size); Put(4, (uint)size); Put(5, (uint)(size * size / 2)); Put(7, (uint)levels); // "DDS "
        Put(19, 32); Put(20, 4); Put(21, 0x31545844); Put(27, 0x401008); // "DXT1"
        return h;
    }
    public static bool Is(ReadOnlySpan<byte> data) => data.Length > 128 && data.StartsWith("DDS "u8);
    public static int Width(ReadOnlySpan<byte> data) => (int)BinaryPrimitives.ReadUInt32LittleEndian(data[16..]);
    /// `draw` gives the RGBA pixels of the picture at a size. Sizes are powers of two.
    public static byte[] Make(int size, Func<int, byte[]> draw) {
        var levels = BitOperations.TrailingZeroCount(size) + 1; var all = new MemoryStream(); all.Write(Header(size, levels));
        for (var side = size; side >= 1; side /= 2) all.Write(Squeeze(draw(side), side));
        return all.ToArray();
    }
    public static byte[] Make(byte[] rgba, int size) => Make(size, side => side == size ? rgba : rgba = Half(rgba, side));
    static byte[] Half(byte[] big, int side) {
        var small = new byte[side * side * 4]; var row = side * 8;
        for (var y = 0; y < side; y++) for (var x = 0; x < side * 4; x++) { var at = y * 2 * row + x / 4 * 8 + x % 4; small[y * side * 4 + x] = (byte)((big[at] + big[at + 4] + big[at + row] + big[at + row + 4] + 2) / 4); }
        return small;
    }
    static byte[] Squeeze(byte[] rgba, int side) {
        var count = Math.Max(1, side / 4); var blocks = new byte[count * count * 8];
        Parallel.For(0, count, y => {
            Span<Vector3> c = stackalloc Vector3[16];
            for (var x = 0; x < count; x++) {
                for (var i = 0; i < 16; i++) { var at = (Math.Min(y * 4 + i / 4, side - 1) * side + Math.Min(x * 4 + i % 4, side - 1)) * 4; c[i] = new Vector3(rgba[at], rgba[at + 1], rgba[at + 2]) / 255; }
                Block(c, blocks.AsSpan((y * count + x) * 8, 8));
            }
        });
        return blocks;
    }
    /// Sixteen pixels as two colors on the line the pixels spread out on, and which mix of them each pixel gets.
    static void Block(ReadOnlySpan<Vector3> c, Span<byte> to) {
        Vector3 mean = default, low = Vector3.One, high = default;
        foreach (var p in c) { mean += p / 16; low = Vector3.Min(low, p); high = Vector3.Max(high, p); }
        var axis = high - low;
        for (var k = 0; k < 4; k++) { Vector3 next = default; foreach (var p in c) next += Vector3.Dot(p - mean, axis) * (p - mean); var n = next.Length(); if (n < 1e-7f) break; axis = next / n; }
        axis = axis.Length() > 1e-6f ? Vector3.Normalize(axis) : new(0.577f);
        float from = float.MaxValue, end = float.MinValue; foreach (var p in c) { var t = Vector3.Dot(p - mean, axis); from = Math.Min(from, t); end = Math.Max(end, t); }
        var (a, b) = (Pack(mean + axis * end), Pack(mean + axis * from)); if (a < b) (a, b) = (b, a);
        uint bits = 0;
        if (a != b) {
            Vector3 x = Unpack(a), y = Unpack(b); ReadOnlySpan<Vector3> colors = [x, y, Vector3.Lerp(x, y, 1 / 3f), Vector3.Lerp(x, y, 2 / 3f)];
            for (var i = 0; i < 16; i++) { var best = 0; for (var k = 1; k < 4; k++) if (Vector3.DistanceSquared(c[i], colors[k]) < Vector3.DistanceSquared(c[i], colors[best])) best = k; bits |= (uint)best << (i * 2); }
        }
        BinaryPrimitives.WriteUInt16LittleEndian(to, a); BinaryPrimitives.WriteUInt16LittleEndian(to[2..], b); BinaryPrimitives.WriteUInt32LittleEndian(to[4..], bits);
    }
    static ushort Pack(Vector3 c) { c = Vector3.Clamp(c, default, Vector3.One); return (ushort)((int)(c.X * 31 + .5f) << 11 | (int)(c.Y * 63 + .5f) << 5 | (int)(c.Z * 31 + .5f)); }
    static Vector3 Unpack(int c) => new((c >> 11 & 31) / 31f, (c >> 5 & 63) / 63f, (c & 31) / 31f);
    /// The same picture in one color. The smallest copy inside the file is already its average, so that block is used everywhere.
    public static byte[]? Flat(byte[] data) {
        if (!Is(data)) return null;
        var block = data.AsSpan(84, 4).SequenceEqual("DXT1"u8) ? 8 : data.AsSpan(84, 4).SequenceEqual("DXT5"u8) ? 16 : 0;
        if (block == 0 || (data.Length - 128) % block != 0) return null;
        var flat = (byte[])data.Clone(); for (var at = 128; at < flat.Length; at += block) data.AsSpan(data.Length - block).CopyTo(flat.AsSpan(at));
        return flat;
    }
}
