using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Windows.Media.Core;
using Windows.Media.Playback;

namespace Nova;

/// Shortcuts that work while a game is in front.
sealed class Shortcuts : NativeWindow, IDisposable {
    readonly Dictionary<int, bool> held = []; public event Action<int>? Pressed;
    public const int Zoom = 1, Music = 2, Skip = 3; static readonly Dictionary<int, char> Keys = new() { [Zoom] = 'Z', [Music] = 'P', [Skip] = 'N' };
    public Shortcuts() => CreateHandle(new CreateParams { Parent = -3 });
    /// Ctrl + Alt is also Alt Gr, which types letters like ń. So Nova only takes these keys while Roblox is in front.
    public void Set(int id, bool on) { if (held.ContainsKey(id) == on) return; if (on) held[id] = Native.RegisterHotKey(Handle, id, 3 | 0x4000, Keys[id]); else if (held.Remove(id, out var mine) && mine) Native.UnregisterHotKey(Handle, id); }
    /// Another app has this shortcut.
    public bool Taken(int id) => held.TryGetValue(id, out var mine) && !mine;
    protected override void WndProc(ref Message m) { if (m.Msg == 0x312) Pressed?.Invoke((int)m.WParam); base.WndProc(ref m); }
    public void Dispose() { foreach (var id in Keys.Keys) Set(id, false); DestroyHandle(); }
}

/// Counts the new pictures in a window.
sealed class FrameCounter : IDisposable {
    readonly ID3D11Device device; readonly ID3D11DeviceContext context; readonly Film film; readonly Rate rate = new(); public readonly nint Target;
    public FrameCounter(nint target, bool software) {
        Target = target; D3D11.D3D11CreateDevice(null, software ? DriverType.Warp : DriverType.Hardware, DeviceCreationFlags.BgraSupport, [FeatureLevel.Level_11_0], out device!, out context!).CheckError();
        try { film = new(device, target, pool => { using var frame = pool.TryGetNextFrame(); if (frame != null) rate.Add(DateTime.UtcNow); }); film.Start(); } catch { context.Dispose(); device.Dispose(); throw; }
    }
    public int Now => rate.Count(DateTime.UtcNow);
    public void Dispose() { film.Dispose(); context.Dispose(); device.Dispose(); }
}

/// Numbers and keys over the game. Clicks go through them, and nothing you press is saved.
sealed class StatsWindow(Launcher nova) : NativeWindow, IDisposable {
    static readonly (string Name, int Code, RectangleF Place)[] Pad = [("W", 'W', new(1, 0, 1, 1)), ("A", 'A', new(0, 1, 1, 1)), ("S", 'S', new(1, 1, 1, 1)), ("D", 'D', new(2, 1, 1, 1)), ("Shift", 0x10, new(0, 2, 1.25f, 1)), ("Space", 0x20, new(1.25f, 2, 1.75f, 1)), ("Left", 1, new(0, 3, 1.5f, 1)), ("Right", 2, new(1.5f, 3, 1.5f, 1))];
    readonly System.Windows.Forms.Timer timer = new(); readonly Rate clicks = new(); readonly bool[] down = new bool[2]; FrameCounter? frames; DateTime retry; (nint Window, Rectangle Client) roblox; nint below; string drawn = ""; Size size; bool started;
    public bool Visible { get; private set; } public Rectangle Bounds { get; private set; } public bool Software;
    /// What it says, for tests.
    public string[] Lines { get; private set; } = [];
    public void Follow((nint Window, Rectangle Client)? now, nint below) {
        var x = nova.State.Extras;
        if (now is not { } r || !x.AnyStats) { Hide(); return; }
        (roblox, this.below) = (r, below); if (!started) { started = true; timer.Tick += (_, _) => Draw(); } timer.Interval = x.Keys || x.Clicks ? 33 : 250;
        if (!x.Fps || frames?.Target != r.Window) { frames?.Dispose(); frames = null; }
        if (x.Fps && frames == null && DateTime.UtcNow >= retry) try { frames = new(r.Window, Software); } catch (Exception e) when (e is COMException or SharpGen.Runtime.SharpGenException or InvalidCastException or ArgumentException) { retry = DateTime.UtcNow.AddSeconds(5); }
        if (!timer.Enabled) { timer.Start(); Draw(); }
    }
    void Hide() {
        timer.Stop(); frames?.Dispose(); frames = null; if (!Visible) return;
        Native.SetWindowPos(Handle, 0, 0, 0, 0, 0, Native.NoSize | Native.NoMove | Native.NoOrder | Native.NoActivate | Native.HideIt); Visible = false;
    }
    void Draw() {
        var x = nova.State.Extras; var now = DateTime.UtcNow; var lines = new List<string>();
        // shortcut: looks 30 times a second, so more than 30 clicks a second count as 30. Use Windows' raw input if someone clicks faster.
        for (var i = 0; i < 2; i++) { var (held, since) = Native.Look(i + 1); if (held && !down[i] || !held && since && !down[i]) clicks.Add(now); down[i] = held; }
        if (x.Fps && frames != null) lines.Add(frames.Now + " FPS"); if (x.Clicks) lines.Add(clicks.Count(now) + " clicks/s");
        if (x.Stats) { lines.Add(DateTime.Now.ToString("H:mm")); if (nova.Playing is { } p) lines.Add(PlayTime.Text(Math.Max(0, (now - p.Join.Date).TotalSeconds))); } if (x.Place && nova.Where is { } city) lines.Add(city);
        Lines = [.. lines]; var keys = x.Keys ? Pad.Select(k => Native.Look(k.Code).Held).ToArray() : []; if (lines.Count == 0 && keys.Length == 0) { if (Visible) { Native.SetWindowPos(Handle, 0, 0, 0, 0, 0, Native.NoSize | Native.NoMove | Native.NoOrder | Native.NoActivate | Native.HideIt); Visible = false; } return; }
        var scale = Native.GetDpiForWindow(roblox.Window) / 96f; if (scale <= 0) return; // Roblox was just closed.
        if (Handle == 0) CreateHandle(new CreateParams { Caption = "Nova stats", Style = unchecked((int)0x80000000), ExStyle = 0x8 | 0x20 | 0x80 | 0x80000 | 0x8000000 });
        var key = string.Join('|', lines) + string.Concat(keys.Select(k => k ? '1' : '0')) + scale; if (key != drawn) { using var picture = Picture(lines, keys, scale); Native.Paint(Handle, picture); (drawn, size) = (key, picture.Size); }
        int edge = (int)(12 * scale), top = (int)(62 * scale); var c = roblox.Client; // At the top it leaves room for the HUD's bar.
        var place = new Rectangle(x.Corner.EndsWith("Right") ? c.Right - edge - size.Width : c.X + edge, x.Corner.StartsWith("top") ? c.Y + top : c.Bottom - edge - size.Height, size.Width, size.Height);
        var under = Visible && Native.Under(Handle, roblox.Window); if (Visible && place == Bounds && !under) return;
        Native.SetWindowPos(Handle, below == 0 ? Native.OnTop : below, place.X, place.Y, 0, 0, Native.NoSize | Native.NoActivate | Native.Show | (Visible && !under ? Native.NoOrder : 0)); (Bounds, Visible) = (place, true);
    }
    public static Bitmap Picture(IReadOnlyList<string> lines, bool[] keys, float scale) {
        using var font = new Font("Segoe UI", 14 * scale, FontStyle.Bold, GraphicsUnit.Pixel); using var small = new Font("Segoe UI", 11 * scale, FontStyle.Bold, GraphicsUnit.Pixel); using var flat = new StringFormat(StringFormat.GenericTypographic); using var middle = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
        float pad = 10 * scale, row = 20 * scale, cell = 32 * scale, wide = keys.Length > 0 ? cell * 3 : 0; using (var tiny = new Bitmap(1, 1)) using (var g = Graphics.FromImage(tiny)) foreach (var line in lines) wide = Math.Max(wide, g.MeasureString(line, font, 2000, flat).Width);
        var high = lines.Count * row + (keys.Length > 0 ? cell * 4 + (lines.Count > 0 ? 6 * scale : 0) : 0); var picture = new Bitmap((int)Math.Ceiling(wide + 2 * pad), (int)Math.Ceiling(high + 2 * pad), PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(picture)) {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit; using var dark = new SolidBrush(Color.FromArgb(170, 12, 13, 22)); using var box = Round(new(0, 0, picture.Width - 1, picture.Height - 1), 12 * scale); g.FillPath(dark, box);
            for (var i = 0; i < lines.Count; i++) g.DrawString(lines[i], font, Brushes.White, new PointF(pad, pad + i * row), flat);
            var top = pad + high - cell * 4; using var off = new SolidBrush(Color.FromArgb(60, 255, 255, 255));
            for (var i = 0; i < keys.Length; i++) { var p = Pad[i].Place; var at = new RectangleF(pad + p.X * cell + scale, top + p.Y * cell + scale, p.Width * cell - 2 * scale, p.Height * cell - 2 * scale); using var shape = Round(at, 6 * scale); g.FillPath(keys[i] ? Brushes.White : off, shape); g.DrawString(Pad[i].Name, small, keys[i] ? Brushes.Black : Brushes.White, at, middle); }
        }
        return picture;
    }
    static GraphicsPath Round(RectangleF r, float d) { d *= 2; var p = new GraphicsPath(); p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90); p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90); p.CloseFigure(); return p; }
    public void Dispose() { Hide(); timer.Dispose(); if (Handle != 0) DestroyHandle(); }
}

/// Plays your songs, also while you're in a game.
sealed class MusicPlayer(Launcher nova) : IDisposable {
    MediaPlayer? player; int at; int failed; bool loaded; readonly SynchronizationContext? main = SynchronizationContext.Current;
    public string Message { get; private set; } = ""; public bool Playing { get; private set; }
    List<string> List => nova.State.Extras.Music;
    public string Title => loaded && at < List.Count ? Path.GetFileNameWithoutExtension(List[at]) : "";
    public void Add(IEnumerable<string> picked) { Message = Songs.Add(List, picked) == 0 && List.Count == 0 ? "There are no songs in there." : ""; nova.Save(); }
    public void Toggle() {
        if (List.Count == 0) return;
        if (Playing) { player!.Pause(); Playing = false; } else if (loaded) { player!.Play(); Playing = true; } else { failed = 0; Load(); }
        nova.Tell();
    }
    public void Skip(int by) { if (List.Count == 0) return; at = ((at + by) % List.Count + List.Count) % List.Count; failed = 0; Load(); nova.Tell(); }
    void Load() {
        if (player == null) {
            player = new() { AudioCategory = MediaPlayerAudioCategory.Media }; player.CommandManager.IsEnabled = false;
            player.MediaEnded += (_, _) => main?.Post(_ => Next(false), null); player.MediaFailed += (_, _) => main?.Post(_ => Next(true), null);
        }
        if (at >= List.Count) at = 0;
        player.Volume = nova.State.Extras.Volume; (loaded, Playing, Message) = (true, true, "");
        try { player.Source = MediaSource.CreateFromUri(new(List[at])); player.Play(); } catch (Exception e) when (e is UriFormatException or COMException or ArgumentException) { main?.Post(_ => Next(true), null); }
    }
    /// A song ended, or can't be played. When none of them can, it stops.
    void Next(bool bad) {
        if (!Playing || List.Count == 0) return;
        failed = bad ? failed + 1 : 0; if (failed >= List.Count) { Stop(); Message = "Nova can't play these files. They may have been moved."; nova.Tell(); return; }
        at = (at + 1) % List.Count; Load(); nova.Tell();
    }
    public void Volume() { if (player != null) player.Volume = nova.State.Extras.Volume; }
    /// The list was cleared.
    public void Empty() { if (loaded) Stop(); }
    void Stop() { if (player != null) player.Source = null; (Playing, loaded, at, Message) = (false, false, 0, ""); }
    public void Dispose() { player?.Dispose(); player = null; }
}

/// Zooms into the middle of a game. The picture is made bigger on top, and clicks still go where they would without zoom.
sealed class ZoomSwitch(Launcher nova, ShaderController shaders) {
    (nint Window, Rectangle Client)? last; (nint Window, Rectangle Client) from; string server = ""; string said = "";
    public bool On { get; private set; }
    public string Message => nova.State.Extras.Zoom == null ? "" : On && shaders.Broken ? shaders.Message : said;
    public void Press() {
        if (On) { Stop(); nova.Tell(); return; }
        if (nova.State.Extras.Zoom is not { } factor) return;
        if (nova.Playing is not { } now || last is not { } r || !shaders.InGame()) said = "Zoom works once you're in a game.";
        else if (!ZoomRule.Allowed(now.Place)) said = $"Zoom is off in {now.Place.Name}, because it's a shooter or Nova doesn't know what kind of game it is.";
        else { (On, from, server, said) = (true, r, now.Join.Server, "Zoomed in. Press Ctrl + Alt + Z to go back."); shaders.Zoom = factor; }
        nova.Tell();
    }
    /// It ends when you leave Roblox, move its window or go to another game.
    public void Follow((nint Window, Rectangle Client)? roblox) { last = roblox; if (On && (roblox != from || nova.Playing?.Join.Server != server || nova.State.Extras.Zoom != shaders.Zoom)) Stop(); }
    void Stop() { On = false; said = ""; shaders.Zoom = 1; }
}

/// Pictures of the Roblox window.
static class Screenshot {
    public static string Folder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Nova");
    public static string Take(nint window, string folder) {
        var size = Native.Client(window).Size; if (size.Width < 50 || size.Height < 50) throw new NovaException("Open Roblox first, and don't minimize it.");
        using var picture = FakeVerifyWindows.Film(window, size) ?? throw new NovaException("Windows didn't give Nova a picture of Roblox. Try again.");
        Directory.CreateDirectory(folder); var name = "Roblox " + DateTime.Now.ToString("yyyy-MM-dd HH.mm.ss"); var file = Path.Combine(folder, name + ".png"); for (var i = 2; File.Exists(file); i++) file = Path.Combine(folder, $"{name} {i}.png");
        picture.Save(file, ImageFormat.Png); return file;
    }
}
