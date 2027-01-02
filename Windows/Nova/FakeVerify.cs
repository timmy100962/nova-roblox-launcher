using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace Nova;

/// Looks for your name in the Roblox window with Windows' own text reader, and draws the check beside it. Clicks go through.
sealed class FakeVerifyWindows : IDisposable {
    [DllImport("user32.dll")] static extern bool PrintWindow(nint window, nint canvas, uint how);
    sealed class Check : NativeWindow { public int Side; public Rectangle Place; public bool Visible; }
    readonly List<Check> checks = []; readonly OcrEngine? reader = OcrEngine.TryCreateFromUserProfileLanguages() ?? OcrEngine.AvailableRecognizerLanguages.Select(OcrEngine.TryCreateFromLanguage).FirstOrDefault(e => e != null);
    List<RectangleF> names = []; DateTime next; bool scanning; int misses, run; string looked = "";
    public bool CanRead => reader != null;
    public Rectangle[] Shown => [.. checks.Where(c => c.Visible).Select(c => c.Place)];
    public string Message { get; private set; } = "";

    public void Follow((nint Window, Rectangle Client)? roblox, FakeVerify look, bool game, nint below) {
        Message = !look.On ? "" : reader == null ? "Windows has no text reader for your language. Add the English language pack in Windows' Settings." : look.Name.Trim().Length < 3 ? "Type your name as Roblox shows it." : "Ready. It shows when Roblox is in front and your name is on the screen.";
        if (!look.On || reader == null || look.Name.Trim().Length < 3 || roblox is not { } r) { if (names.Count > 0 || scanning) { names = []; run++; scanning = false; } looked = ""; Show(default, 0, 0); return; }
        var key = look.Name + game; if (key != looked) { looked = key; names = []; misses = 0; run++; scanning = false; next = default; }
        Show(r.Client, below, r.Window);
        if (!scanning && DateTime.UtcNow >= next) Look(r.Window, r.Client.Size, look.Name, game);
    }
    async void Look(nint window, Size size, string name, bool game) {
        scanning = true; var mine = run; List<RectangleF>? found = null;
        try { found = await Task.Run(() => Scan(window, size, name, game)); } catch (Exception e) when (e is COMException or ArgumentException or ExternalException) { } // The window changed or closed meanwhile.
        if (mine != run) return;
        // shortcut: reads the words twice a second at home and less in a game, to leave power for the game. Follow the picture itself if the check lags too much.
        scanning = false; next = DateTime.UtcNow.AddSeconds(game ? 1.5 : .4); if (found == null) return;
        misses = found.Count == 0 ? misses + 1 : 0; if (found.Count > 0 || !game || misses > 1) names = found;
    }
    /// Where the name is, as parts of the window's size. In a game it only reads the top right, where the player list is.
    async Task<List<RectangleF>> Scan(nint window, Size size, string name, bool game) {
        if (size.Width < 50 || size.Height < 50) return [];
        using var all = new Bitmap(size.Width, size.Height, PixelFormat.Format32bppRgb);
        using (var g = Graphics.FromImage(all)) { var canvas = g.GetHdc(); try { if (!PrintWindow(window, canvas, 3)) return []; } finally { g.ReleaseHdc(canvas); } } // Only what's inside the window, also when a graphics card draws it.
        var part = game ? new Rectangle(size.Width * 6 / 10, 0, size.Width * 4 / 10, size.Height * 7 / 10) : new(Point.Empty, size);
        var scale = Math.Min(2, (float)(OcrEngine.MaxImageDimension - 2) / Math.Max(part.Width, part.Height)); // Small letters are easier to read when they're bigger.
        using var piece = new Bitmap((int)(part.Width * scale), (int)(part.Height * scale), PixelFormat.Format32bppRgb);
        using (var g = Graphics.FromImage(piece)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(all, new Rectangle(Point.Empty, piece.Size), part, GraphicsUnit.Pixel); }
        var data = piece.LockBits(new(Point.Empty, piece.Size), ImageLockMode.ReadOnly, piece.PixelFormat); var bytes = new byte[data.Stride * data.Height]; Marshal.Copy(data.Scan0, bytes, 0, bytes.Length); piece.UnlockBits(data);
        using var picture = SoftwareBitmap.CreateCopyFromBuffer(bytes.AsBuffer(), BitmapPixelFormat.Bgra8, piece.Width, piece.Height, BitmapAlphaMode.Ignore);
        var result = new List<RectangleF>();
        foreach (var line in (await reader!.RecognizeAsync(picture)).Lines) {
            var text = string.Join(' ', line.Words.Select(w => w.Text)); if (NameFinder.Find(name, text) is not { } at) continue;
            var start = 0; double left = double.MaxValue, top = double.MaxValue, right = 0, bottom = 0;
            foreach (var word in line.Words) {
                int from = Math.Max(at.From, start) - start, to = Math.Min(at.To, start + word.Text.Length) - start; start += word.Text.Length + 1; if (from >= to) continue;
                var box = word.BoundingRect; left = Math.Min(left, box.X + box.Width * from / word.Text.Length); right = Math.Max(right, box.X + box.Width * to / word.Text.Length); top = Math.Min(top, box.Y); bottom = Math.Max(bottom, box.Y + box.Height);
            }
            if (right > left) result.Add(new((float)(left / scale + part.X) / size.Width, (float)(top / scale + part.Y) / size.Height, (float)((right - left) / scale) / size.Width, (float)((bottom - top) / scale) / size.Height));
        }
        return result;
    }
    /// The check goes right after the name, as tall as its letters.
    void Show(Rectangle client, nint below, nint roblox) {
        for (var i = 0; i < Math.Max(checks.Count, Math.Min(names.Count, 8)); i++) {
            if (i >= names.Count || client.IsEmpty) { if (i < checks.Count && checks[i].Visible) { Native.SetWindowPos(checks[i].Handle, 0, 0, 0, 0, 0, Native.NoSize | Native.NoMove | Native.NoOrder | Native.NoActivate | Native.HideIt); checks[i].Visible = false; } continue; }
            if (i == checks.Count) { var made = new Check(); made.CreateHandle(new CreateParams { Caption = "Nova check", Style = unchecked((int)0x80000000), ExStyle = 0x8 | 0x20 | 0x80 | 0x80000 | 0x8000000 }); checks.Add(made); }
            var check = checks[i]; var name = names[i]; var side = (int)Math.Clamp(name.Height * client.Height * 1.1f, 12, 60); if (Math.Abs(check.Side - side) < 2) side = check.Side; // Reading gives a slightly different height each time.
            var place = new Rectangle(client.X + (int)(name.Right * client.Width + side * .25f), client.Y + (int)((name.Y + name.Height / 2) * client.Height - side / 2f), side, side);
            if (check.Side != side) { Native.Paint(check.Handle, Pixels(side), side); check.Side = side; }
            var under = check.Visible && Native.Under(check.Handle, roblox); if (check.Visible && check.Place == place && !under) continue;
            Native.SetWindowPos(check.Handle, below == 0 ? Native.OnTop : below, place.X, place.Y, 0, 0, Native.NoSize | Native.NoActivate | Native.Show | (check.Visible && !under ? Native.NoOrder : 0)); (check.Place, check.Visible) = (place, true);
        }
    }
    /// A blue seal with a white check.
    public static uint[] Pixels(int side) {
        using var b = new Bitmap(side, side, PixelFormat.Format32bppPArgb); using (var g = Graphics.FromImage(b)) {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.ScaleTransform(side / 24f, side / 24f); using var blue = new SolidBrush(Color.FromArgb(10, 115, 255));
            for (var i = 0; i < 8; i++) { var turn = i * MathF.PI / 4; g.FillEllipse(blue, 12 + 7.2f * MathF.Cos(turn) - 4.2f, 12 + 7.2f * MathF.Sin(turn) - 4.2f, 8.4f, 8.4f); }
            g.FillEllipse(blue, 3.5f, 3.5f, 17, 17); using var white = new Pen(Color.White, 2.6f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round }; g.DrawLines(white, [new PointF(7.4f, 12.4f), new(10.7f, 15.7f), new(16.8f, 8.8f)]);
        }
        var data = b.LockBits(new(0, 0, side, side), ImageLockMode.ReadOnly, b.PixelFormat); var pixels = new int[side * side]; Marshal.Copy(data.Scan0, pixels, 0, pixels.Length); b.UnlockBits(data); return Array.ConvertAll(pixels, p => (uint)p);
    }
    public void Dispose() { run++; foreach (var c in checks) c.DestroyHandle(); checks.Clear(); }
}
