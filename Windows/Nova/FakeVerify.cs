using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace Nova;

/// Looks for your name in the Roblox window with Windows' own text reader, and draws the check beside it, or other words over it. Clicks go through.
sealed class FakeVerifyWindows : IDisposable {
    [DllImport("user32.dll")] static extern bool PrintWindow(nint window, nint canvas, uint how);
    /// Where some words are, as parts of the window's size. With a `Text` they get covered, in the colors that were there.
    public sealed record Spot(RectangleF Area, bool Name, string? Text = null, Color Back = default, Color Ink = default);
    sealed class Check : NativeWindow { public string Drawn = ""; public Size Size; public Rectangle Place; public bool Visible, Cover; }
    readonly List<Check> checks = []; readonly OcrEngine? reader = OcrEngine.TryCreateFromUserProfileLanguages() ?? OcrEngine.AvailableRecognizerLanguages.Select(OcrEngine.TryCreateFromLanguage).FirstOrDefault(e => e != null);
    List<Spot> spots = []; DateTime next; bool scanning; int misses, run; string looked = "";
    public bool CanRead => reader != null;
    public Rectangle[] Shown => [.. checks.Where(c => c.Visible && !c.Cover).Select(c => c.Place)];
    public Rectangle[] Covers => [.. checks.Where(c => c.Visible && c.Cover).Select(c => c.Place)];
    public string Message { get; private set; } = "";

    public void Follow((nint Window, Rectangle Client)? roblox, FakeVerify look, bool game, nint below) {
        var swaps = look.Swaps(); var check = look.On && look.Name.Trim().Length >= 3; var any = check || swaps.Length > 0;
        Message = !look.Any ? "" : reader == null ? "Windows has no text reader for your language. Add the English language pack in Windows' Settings." : !any ? "Type your name as Roblox shows it." : "Ready. It shows when Roblox is in front and your name is on the screen.";
        if (!any || reader == null || roblox is not { } r) { if (spots.Count > 0 || scanning) { spots = []; run++; scanning = false; } looked = ""; Show(default, 0, 0); return; }
        var key = $"{check}{look.Name}|{string.Join('|', swaps)}{game}"; if (key != looked) { looked = key; spots = []; misses = 0; run++; scanning = false; next = default; }
        Show(r.Client, below, r.Window);
        if (!scanning && DateTime.UtcNow >= next) Look(r.Window, r.Client.Size, check ? look.Name : null, swaps, game);
    }
    async void Look(nint window, Size size, string? name, (string, string)[] swaps, bool game) {
        scanning = true; var mine = run; List<Spot>? found = null;
        try { found = await Task.Run(() => Scan(window, size, name, swaps, game)); } catch (Exception e) when (e is COMException or ArgumentException or ExternalException) { } // The window changed or closed meanwhile.
        if (mine != run) return;
        // shortcut: reads the words twice a second at home and less in a game, to leave power for the game. Follow the picture itself if the check lags too much.
        scanning = false; next = DateTime.UtcNow.AddSeconds(game ? 1.5 : .4); if (found == null) return;
        misses = found.Count == 0 ? misses + 1 : 0; if (found.Count > 0 || !game || misses > 1) spots = found;
    }
    /// A picture of what's inside the window, also when a graphics card draws it.
    public static Bitmap? Film(nint window, Size size) {
        var all = new Bitmap(size.Width, size.Height, PixelFormat.Format32bppRgb); using var g = Graphics.FromImage(all); var canvas = g.GetHdc(); var good = false;
        try { good = PrintWindow(window, canvas, 3); } finally { g.ReleaseHdc(canvas); } if (good) return all; all.Dispose(); return null;
    }
    /// In a game it only reads the top right, where the player list is, and your Robux don't show.
    async Task<List<Spot>> Scan(nint window, Size size, string? name, (string Real, string Shown)[] swaps, bool game) {
        if (size.Width < 50 || size.Height < 50) return [];
        using var all = Film(window, size); if (all == null) return [];
        var part = game ? new Rectangle(size.Width * 6 / 10, 0, size.Width * 4 / 10, size.Height * 7 / 10) : new(Point.Empty, size);
        var scale = Math.Min(2, (float)(OcrEngine.MaxImageDimension - 2) / Math.Max(part.Width, part.Height)); // Small letters are easier to read when they're bigger.
        using var piece = new Bitmap((int)(part.Width * scale), (int)(part.Height * scale), PixelFormat.Format32bppRgb);
        using (var g = Graphics.FromImage(piece)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(all, new Rectangle(Point.Empty, piece.Size), part, GraphicsUnit.Pixel); }
        var data = piece.LockBits(new(Point.Empty, piece.Size), ImageLockMode.ReadOnly, piece.PixelFormat); var bytes = new byte[data.Stride * data.Height]; Marshal.Copy(data.Scan0, bytes, 0, bytes.Length); piece.UnlockBits(data);
        using var picture = SoftwareBitmap.CreateCopyFromBuffer(bytes.AsBuffer(), BitmapPixelFormat.Bgra8, piece.Width, piece.Height, BitmapAlphaMode.Ignore);
        var wanted = swaps.Select(s => (s.Real, (string?)s.Shown)).ToList(); if (name != null && swaps.All(s => s.Real != name)) wanted.Add((name, null)); var result = new List<Spot>();
        foreach (var line in (await reader!.RecognizeAsync(picture)).Lines) foreach (var (real, shown) in wanted) {
            var text = string.Join(' ', line.Words.Select(w => w.Text)); if (NameFinder.Find(real, text) is not { } at) continue;
            var start = 0; double left = double.MaxValue, top = double.MaxValue, right = 0, bottom = 0;
            foreach (var word in line.Words) {
                int from = Math.Max(at.From, start) - start, to = Math.Min(at.To, start + word.Text.Length) - start; start += word.Text.Length + 1; if (from >= to) continue;
                var box = word.BoundingRect; left = Math.Min(left, box.X + box.Width * from / word.Text.Length); right = Math.Max(right, box.X + box.Width * to / word.Text.Length); top = Math.Min(top, box.Y); bottom = Math.Max(bottom, box.Y + box.Height);
            }
            if (right <= left) continue;
            var area = new RectangleF((float)(left / scale + part.X) / size.Width, (float)(top / scale + part.Y) / size.Height, (float)((right - left) / scale) / size.Width, (float)((bottom - top) / scale) / size.Height);
            var (back, ink) = shown == null ? default : Colors(all, Rectangle.Round(new(area.X * size.Width, area.Y * size.Height, area.Width * size.Width, area.Height * size.Height))); result.Add(new(area, real == name, shown, back, ink));
        }
        return result;
    }
    /// The color around the words, and the one that differs most from it.
    public static (Color Back, Color Ink) Colors(Bitmap all, Rectangle words) {
        var box = Rectangle.Intersect(Rectangle.Inflate(words, 3, 2), new(Point.Empty, all.Size)); if (box.Width < 2 || box.Height < 2) return (Color.Black, Color.White);
        static int Far(Color a, Color b) => Math.Abs(a.R - b.R) + Math.Abs(a.G - b.G) + Math.Abs(a.B - b.B);
        var back = Enumerable.Range(box.Top, box.Height).Select(y => all.GetPixel(box.Left, y)).OrderBy(c => c.R + c.G + c.B).ElementAt(box.Height / 2); var ink = back;
        for (var y = box.Top; y < box.Bottom; y++) for (var x = box.Left; x < box.Right; x++) if (all.GetPixel(x, y) is var c && Far(c, back) > Far(ink, back)) ink = c;
        return (Color.FromArgb(255, back), Color.FromArgb(255, ink));
    }
    /// Other words go over the real ones. The check goes right after the name, as tall as its letters.
    void Show(Rectangle client, nint below, nint roblox) {
        var want = new List<(string Key, Size Size, Point At, bool Cover, Func<Bitmap> Draw)>();
        if (!client.IsEmpty) foreach (var s in spots.Take(12)) {
            var real = new RectangleF(client.X + s.Area.X * client.Width, client.Y + s.Area.Y * client.Height, s.Area.Width * client.Width, s.Area.Height * client.Height); var end = real.Right;
            if (s.Text is { } text) {
                var high = (int)Math.Max(9, real.Height) + 4; using var font = Letters(high); var wide = TextRenderer.MeasureText(text, font, Size.Empty, TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix).Width; end = real.X + wide;
                var size = new Size((int)Math.Max(real.Width, wide) + 4, high); want.Add(($"{text}{s.Back}{s.Ink}", size, new((int)real.X - 2, (int)real.Y - 2), true, () => Cover(text, size, s.Back, s.Ink)));
            }
            if (!s.Name) continue;
            var side = (int)Math.Clamp(real.Height * 1.1f, 12, 60); want.Add(("check", new(side, side), new((int)(end + side * .25f), (int)(real.Y + real.Height / 2 - side / 2f)), false, () => Seal(side)));
        }
        for (var i = 0; i < Math.Max(checks.Count, want.Count); i++) {
            if (i >= want.Count) { if (checks[i].Visible) { Native.SetWindowPos(checks[i].Handle, 0, 0, 0, 0, 0, Native.NoSize | Native.NoMove | Native.NoOrder | Native.NoActivate | Native.HideIt); checks[i].Visible = false; } continue; }
            if (i == checks.Count) { var made = new Check(); made.CreateHandle(new CreateParams { Caption = "Nova check", Style = unchecked((int)0x80000000), ExStyle = 0x8 | 0x20 | 0x80 | 0x80000 | 0x8000000 }); checks.Add(made); }
            var check = checks[i]; var (key, size, at, cover, draw) = want[i]; var place = new Rectangle(at, size);
            // Reading gives a slightly different height each time.
            var was = check.Size; if (check.Drawn != key || Math.Abs(was.Height - size.Height) >= 2 || Math.Abs(was.Width - size.Width) >= 4) { using var b = draw(); Native.Paint(check.Handle, b); (check.Drawn, check.Size) = (key, size); } else place.Size = was;
            check.Cover = cover; var under = check.Visible && Native.Under(check.Handle, roblox); if (check.Visible && check.Place == place && !under) continue;
            Native.SetWindowPos(check.Handle, below == 0 ? Native.OnTop : below, place.X, place.Y, 0, 0, Native.NoSize | Native.NoActivate | Native.Show | (check.Visible && !under ? Native.NoOrder : 0)); (check.Place, check.Visible) = (place, true);
        }
    }
    static Font Letters(int high) => new("Segoe UI", Math.Max(7, high * .74f), FontStyle.Bold, GraphicsUnit.Pixel);
    static Bitmap Cover(string text, Size size, Color back, Color ink) {
        var b = new Bitmap(size.Width, size.Height, PixelFormat.Format32bppPArgb); using var g = Graphics.FromImage(b); g.Clear(back); g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        using var font = Letters(size.Height); using var brush = new SolidBrush(ink); using var middle = new StringFormat(StringFormat.GenericTypographic) { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap | StringFormatFlags.NoClip }; g.DrawString(text, font, brush, new RectangleF(2, 0, size.Width, size.Height), middle); return b;
    }
    /// A blue seal with a white check.
    static Bitmap Seal(int side) {
        var b = new Bitmap(side, side, PixelFormat.Format32bppPArgb); using (var g = Graphics.FromImage(b)) {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.ScaleTransform(side / 24f, side / 24f); using var blue = new SolidBrush(Color.FromArgb(10, 115, 255));
            for (var i = 0; i < 8; i++) { var turn = i * MathF.PI / 4; g.FillEllipse(blue, 12 + 7.2f * MathF.Cos(turn) - 4.2f, 12 + 7.2f * MathF.Sin(turn) - 4.2f, 8.4f, 8.4f); }
            g.FillEllipse(blue, 3.5f, 3.5f, 17, 17); using var white = new Pen(Color.White, 2.6f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round }; g.DrawLines(white, [new PointF(7.4f, 12.4f), new(10.7f, 15.7f), new(16.8f, 8.8f)]);
        }
        return b;
    }
    public void Dispose() { run++; foreach (var c in checks) c.DestroyHandle(); checks.Clear(); }
}
