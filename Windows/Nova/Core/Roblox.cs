using System.Numerics;
using System.Text;

namespace Nova;

/// Which keys walk a circle, and when.
public static class CirclePath {
    static readonly string[] Steps = ["W", "WD", "D", "SD", "S", "SA", "A", "WA"];
    public static string Keys(double elapsed, double step) =>
        elapsed >= 0 && step > 0 && elapsed / step < int.MaxValue ? Steps[(int)(elapsed / step) % Steps.Length] : "";
}

/// Reads from Roblox's own log whether a game ("UGCGame") or the home page ("LuaApp") is showing.
public sealed class RobloxStage {
    const string Mark = "setStage: (stage:";
    readonly string folder; string? stage; long offset; string rest = "";
    public string? File { get; private set; }
    /// What the last read found, with whole lines.
    public string News { get; private set; } = "";
    public RobloxStage(string folder) { this.folder = folder; Look(); }
    static string? Latest(string text) {
        for (var at = text.LastIndexOf(Mark, StringComparison.Ordinal); at >= 0; at = at == 0 ? -1 : text.LastIndexOf(Mark, at - 1, StringComparison.Ordinal))
            if (text.IndexOf(')', at) is > 0 and var end) return text[(at + Mark.Length)..end];
        return null;
    }
    public static List<FileInfo> Logs(string folder) {
        try { return [.. new DirectoryInfo(folder).EnumerateFiles("*_Player_*").Where(f => !f.Name.Contains("CrashHandler"))]; } catch (IOException) { } catch (UnauthorizedAccessException) { }
        return [];
    }
    /// Finds the log Roblox is writing now. shortcut: the newest one, so with two Robloxes open it follows the last one that started.
    public void Look() {
        var newest = Logs(folder).MaxBy(f => f.LastWriteTimeUtc)?.FullName;
        if (newest != File) { File = newest; offset = 0; rest = ""; stage = null; }
    }
    public string? Read() {
        News = "";
        if (File == null) Look();
        if (File == null) return stage;
        try {
            using var stream = new FileStream(File, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            stream.Seek(offset, SeekOrigin.Begin);
            using var copy = new MemoryStream(); stream.CopyTo(copy);
            if (copy.Length == 0) return stage;
            offset += copy.Length;
            News = rest + Encoding.UTF8.GetString(copy.GetBuffer(), 0, (int)copy.Length);
            stage = Latest(News) ?? stage;
            rest = News[(News.LastIndexOf('\n') + 1)..]; // A line can arrive in two parts.
        } catch (IOException) { } catch (UnauthorizedAccessException) { }
        return stage;
    }
}

/// The home page's flat color, and the colors of the see-through cards on it.
public sealed record HomePage(Vector3 Color, List<Vector3> Cards) {
    static float Most(Vector3 v) => Math.Max(v.X, Math.Max(v.Y, v.Z));
    static float Least(Vector3 v) => Math.Min(v.X, Math.Min(v.Y, v.Z));
    /// Finds the flat color behind most of a page, or null when no color covers enough of it. `grid` holds evenly spread BGRA pixels.
    public static HomePage? Find(ReadOnlySpan<uint> grid, int columns, int rows) {
        var counts = new Dictionary<uint, int>(); var strip = new Dictionary<uint, int>();
        for (var i = 0; i < columns * rows; i++) {
            var key = grid[i] & 0xFFFFFF;
            counts[key] = counts.GetValueOrDefault(key) + 1;
            if (i % columns == 0) strip[key] = strip.GetValueOrDefault(key) + 1;
        }
        var total = columns * rows; var common = counts.OrderByDescending(p => p.Value).ToList(); var top = common[0];
        if (top.Value * 100 < total * 8) return null;
        static Vector3 Rgb(uint key) => new Vector3(key >> 16 & 255, key >> 8 & 255, key & 255) / 255;
        var page = Rgb(top.Key); var light = page.X + page.Y + page.Z > 1.5f; var gray = Most(page) - Least(page) < 0.05f;
        // Cards are a little lighter than a dark page, or a little darker than a light one. On a gray page they are gray too.
        var cards = common.Skip(1).TakeWhile(p => p.Value * 400 >= total).Select(p => Rgb(p.Key)).Where(c => {
            var step = light ? page - c : c - page;
            return Least(step) > -0.02f && Most(step) < 0.13f && (!gray || Most(step) - Least(step) < 0.02f);
        }).ToList();
        // The strip with Roblox's own buttons, down the left side, can be darker than the page.
        var side = strip.MaxBy(p => p.Value);
        if (side.Value * 2 > rows && side.Key != top.Key && Most(Vector3.Abs(Rgb(side.Key) - page)) < 0.13f) { cards.Remove(Rgb(side.Key)); cards.Insert(0, Rgb(side.Key)); }
        return new(page, cards.Take(4).ToList());
    }
}
