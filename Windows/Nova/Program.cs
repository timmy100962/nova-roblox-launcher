using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Nova;

static class Program {
    [STAThread] static void Main() {
        using var only = new Mutex(true, "NovaLauncher.Windows", out var first);
        if (!first) {
            using var me = Process.GetCurrentProcess();
            foreach (var other in Process.GetProcessesByName(me.ProcessName).Where(p => p.Id != me.Id && p.MainWindowHandle != 0)) { Native.ShowWindow(other.MainWindowHandle, 9); Native.SetForegroundWindow(other.MainWindowHandle); }
            return;
        }
        ApplicationConfiguration.Initialize();
        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        Application.Run(new MainWindow(Path.Combine(local, "NovaLauncher"), Path.Combine(local, "Roblox", "logs")));
    }
}

/// Nova's window, and everything that runs while it's open.
sealed class MainWindow : Form, IHost {
    public readonly Launcher Nova; public readonly HudWindow Hud, Chat; public readonly ShaderController Shaders; public readonly CircleWalk Circle; public NovaView View { get; private set; } public readonly CrosshairWindow Cross = new(); public readonly OpeningWindow Opening; public readonly FakeVerifyWindows Verify = new(); readonly ModBuilder mods;
    public readonly StatsWindow Stats; public readonly MusicPlayer Music; public readonly ZoomSwitch Zoom; readonly Shortcuts keys = new(); readonly DiscordStatus discord; string shot = "";
    /// Where screenshots go. Tests bring their own.
    public string Shots = Screenshot.Folder;
    readonly string folder; readonly RobloxFinder finder = new(); readonly System.Windows.Forms.Timer timer = new() { Interval = 100 }; readonly GameWatch watch; DateTime watched;
    readonly Native.WinEvent switched; readonly nint hook; string told = ""; bool ticking, running; int badge; NotifyIcon? tray; string newsRoom = "", newsPage = "chat"; string? newsJoin;

    public MainWindow(string folder, string logs) {
        this.folder = folder; mods = new(folder); Nova = new(folder, this); watch = new(Nova, logs);
        Text = "Nova Launcher"; ClientSize = new(1120, 740); MinimumSize = new(640, 480); StartPosition = FormStartPosition.CenterScreen; AutoScaleMode = AutoScaleMode.Dpi;
        BackColor = ColorTranslator.FromHtml(Nova.State.Theme.Background); Icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        Controls.Add(View = Page()); Hud = new(Nova, folder, Own); Chat = new(Nova, folder, Own, true); Shaders = new(Nova, folder, logs); Opening = new(Nova, folder);
        Stats = new(Nova); Music = new(Nova); Zoom = new(Nova, Shaders); discord = new(Nova); keys.Pressed += id => { if (id == Shortcuts.Zoom) Zoom.Press(); else if (id == Shortcuts.Music) Music.Toggle(); else Music.Skip(1); };
        Circle = new(() => finder.Front()?.Window); // The HUD doesn't count here: keys would go to it instead of the game.
        Nova.Changed += () => { Music.Volume(); if (Nova.State.Extras.Music.Count == 0) Music.Empty(); Tick(); Tell(true); };
        timer.Tick += (_, _) => Tick();
        switched = (_, _, _, _, _, _, _) => { if (!IsDisposed) Tick(); }; // Another app came to the front.
        hook = Native.SetWinEventHook(3, 3, 0, switched, 0, 0, 0);
    }
    NovaView Page() { var page = new NovaView(Nova, "", Own); page.Lost += Again; return page; }
    /// Puts a new page in the window after the web view crashed.
    async void Again() {
        var old = View; Controls.Add(View = Page()); Controls.Remove(old); old.Dispose();
        for (var i = 0; i < 5 && !IsDisposed; i++) try { await View.Start(folder); return; } catch (Exception) { await Task.Delay(3000); }
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.DarkTitle(Handle); }
    /// Pictures that you picked yourself.
    byte[]? Own(string name) {
        var file = name switch { "home.jpg" => HomeArt.File(folder), "window.jpg" => HomeArt.File(folder, "window-picture"), "loading.jpg" => HomeArt.File(folder, "loading-picture"), "own/font.ttf" => mods.Own("font"), "own/sound.ogg" => mods.Own("sound"), _ when name.StartsWith("own/move-") && MoveSound.Spots.ContainsKey(name[9..]) => mods.Own(name[4..]), _ => name.StartsWith("fonts/") ? FontTip.Kept(folder, Path.GetFileNameWithoutExtension(Uri.UnescapeDataString(name))) : null };
        return name == "cursor.png" ? mods.Cursor(Nova.State.Mods) : file != null && File.Exists(file) ? File.ReadAllBytes(file) : null;
    }
    protected override async void OnLoad(EventArgs e) {
        base.OnLoad(e);
        try { await View.Start(folder); timer.Start(); _ = Nova.GetFonts(); }
        catch (WebView2RuntimeNotFoundException) {
            if (MessageBox.Show(this, "Nova needs Microsoft Edge WebView2, a free part of Windows that this PC doesn't have.\n\nOpen Microsoft's page to get it?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes) Open("https://developer.microsoft.com/microsoft-edge/webview2/");
            Close();
        }
    }
    protected override void OnFormClosed(FormClosedEventArgs e) {
        timer.Stop(); tray?.Dispose(); Opening.Close(); Stats.Dispose(); Music.Dispose(); keys.Dispose(); discord.Dispose(); Native.UnhookWinEvent(hook); Circle.Dispose(); Shaders.Dispose(); Cross.Dispose(); Verify.Dispose(); Chat.Close(); Hud.Close(); base.OnFormClosed(e);
    }
    void Watch() {
        if (DateTime.UtcNow - watched < TimeSpan.FromSeconds(3)) return;
        watched = DateTime.UtcNow; running = RobloxFinder.Running().Count > 0;
        _ = watch.Tick(running); _ = Nova.Alerts.Tick(Native.Away); _ = Nova.Alerts.Share(); _ = Nova.Updates.Tick(); _ = discord.Tick();
    }
    /// The chat on this page is really in front of you.
    public bool Looking(string page) => page == "chat" ? Chat.Visible && Nova.State.Chat.Open : WindowState != FormWindowState.Minimized && Native.GetForegroundWindow() == Handle;
    public void Notify(ChatNews news) => Balloon(news.Place == "" ? news.Title : $"{news.Title} · {news.Place}", (news.Text == "" ? "New message" : news.Text) + (news.Invite == null ? "" : "\nClick here to join."), "chat", news.Room, news.Invite);
    public void Notice(string title, string text, string page) => Balloon(title, text, page, "");
    public void Copy(string text) { try { Clipboard.SetText(text); } catch (System.Runtime.InteropServices.ExternalException) { throw new NovaException("Another app is using the clipboard. Try again."); } }
    void Balloon(string title, string text, string page, string room, string? join = null) {
        if (tray == null) {
            tray = new() { Icon = Icon, Text = "Nova Launcher", Visible = true }; tray.BalloonTipClicked += (_, _) => { if (newsJoin is { } link) { Open(link); return; } if (newsPage == "chat") Nova.ChatRoom = newsRoom; ShowPage(newsPage); }; tray.Click += (_, _) => ShowPage("chat");
        }
        (newsPage, newsRoom, newsJoin) = (page, room, join); tray.ShowBalloonTip(5000, title, text, ToolTipIcon.None);
    }
    void ShowPage(string? page) { if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal; Activate(); View.Send(new() { ["page"] = page }); }
    void Tick() {
        if (ticking || !timer.Enabled) return; // Showing a window can bring on another tick.
        Watch();
        ticking = true;
        try { var roblox = finder.Front(Hud.IsHandleCreated ? Hud.Handle : 0, Chat.IsHandleCreated ? Chat.Handle : 0); if (Opening.Follow(roblox)) roblox = null; /* The rest waits until it's over. */ Hud.Follow(roblox); Chat.Follow(roblox);
            var hud = Hud.Visible ? Hud.Handle : 0; Cross.Follow(Nova.State.Crosshair.Enabled && roblox != null && Shaders.InGame() ? roblox : null, Nova.State.Crosshair, hud); Verify.Follow(roblox, Nova.State.Verify, Nova.State.Verify.Any && Shaders.InGame(), hud); Zoom.Follow(roblox); Stats.Follow(Nova.Playing != null || Shaders.InGame() ? roblox : null, hud);
            keys.Set(Shortcuts.Zoom, roblox != null && Nova.State.Extras.Zoom != null); keys.Set(Shortcuts.Music, roblox != null && Nova.State.Extras.Music.Count > 0); keys.Set(Shortcuts.Skip, roblox != null && Nova.State.Extras.Music.Count > 0); Shaders.Tick(roblox, Cross.Visible ? Cross.Handle : hud); Tell(false); } finally { ticking = false; }
    }
    /// Tells the pages about a change.
    void Tell(bool always) {
        if (badge != Nova.Alerts.Total && IsHandleCreated) Native.Badge(Handle, badge = Nova.Alerts.Total);
        var status = Status().ToJsonString() + Nova.Shop.Message + DateTime.Now.Date;
        if (!always && status == told) return;
        told = status; var message = new JsonObject { ["state"] = Nova.Snapshot() }; View.Send(message); Hud.View?.Send(message); Chat.View?.Send(message);
    }

    bool installed; DateTime checkedAt;
    public bool HasRoblox {
        get {
            if (DateTime.UtcNow - checkedAt < TimeSpan.FromSeconds(5)) return installed;
            checkedAt = DateTime.UtcNow; using var key = Registry.ClassesRoot.OpenSubKey(@"roblox\shell\open\command"); return installed = key != null;
        }
    }
    public bool Open(string link) { try { if (link.StartsWith("roblox:") && mods.Open(link)) return true; Process.Start(new ProcessStartInfo(link) { UseShellExecute = true })?.Dispose(); return true; } catch (System.ComponentModel.Win32Exception) { return false; } }
    string Secret => Path.Combine(folder, "chat-login");
    public string ReadSecret() { try { return File.Exists(Secret) ? Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(Secret), null, DataProtectionScope.CurrentUser)) : ""; } catch (CryptographicException) { return ""; } }
    public void WriteSecret(string value) { if (value == "") File.Delete(Secret); else File.WriteAllBytes(Secret, ProtectedData.Protect(Encoding.UTF8.GetBytes(value), null, DataProtectionScope.CurrentUser)); }
    public JsonObject Status() => new() {
        ["roblox"] = HasRoblox, ["shader"] = Shaders.Message, ["verify"] = Verify.Message, ["hud"] = HudReason.Say(Nova.State.Hud.Enabled, Hud.Problem, Hud.Visible, running, finder.Small), ["chat"] = NovaView.Chat, ["version"] = Application.ProductVersion.Split('+')[0], ["mods"] = mods.Status(Nova.State.Mods),
        ["extras"] = new JsonObject { ["zoom"] = keys.Taken(Shortcuts.Zoom) ? "Another app uses Ctrl + Alt + Z, so zoom doesn't work." : Zoom.Message, ["song"] = Music.Title, ["playing"] = Music.Playing, ["music"] = Music.Message, ["discord"] = discord.Message, ["shot"] = shot },
        ["walk"] = new JsonObject { ["active"] = Circle.Active, ["message"] = Circle.Message, ["left"] = Circle.Left }
    };
    public string? RobloxFolder => ModBuilder.Installed();
    public int PictureSide(byte[] picture) => ModBuilder.Side(picture);
    public byte[] PictureSquare(byte[] picture, int side) => ModBuilder.Square(picture, side);
    public void KeepFont(string file) => File.Copy(file, mods.Own("font"), true);
    string? Pick(string title, string filter) { using var pick = new OpenFileDialog { Title = title, Filter = filter }; return pick.ShowDialog(this) == DialogResult.OK ? pick.FileName : null; }
    const string Pictures = "Pictures|*.png;*.jpg;*.jpeg;*.bmp;*.gif";
    async Task<JsonNode?> IHost.Handle(string action, JsonObject message) {
        switch (action) {
            case "circleStart": Circle.Start(Nova.State.Circle); break;
            case "circleStop": Circle.Stop(); break;
            case "modBuild": { var picked = Nova.State.Mods.Copy(); _ = mods.Build(picked, () => Nova.Shop.Files(picked.Packs), message["open"]?.ToString() == "true"); break; }
            case "modOpen": if (!mods.Open(null)) throw new NovaException("Build your copy first."); break;
            case "modRemove": mods.Remove(); break;
            case "modFile": {
                var kind = message["kind"]?.ToString() ?? "";
                if (Pick("Choose your own " + (kind == "move" ? "sound" : kind), ModBuilder.Filter(kind)) is not { } file) break;
                if (kind == "move") { var spot = message["spot"]?.ToString() ?? ""; if (!MoveSound.Spots.ContainsKey(spot)) throw new NovaException("Unknown request."); mods.KeepMove(spot, file); Nova.State.Mods.Sounds[spot] = Mods.Own; Nova.Save(); break; }
                if (kind is "mod" or "font") { var got = Nova.Got(await Nova.Shop.Open(file)); return kind == "font" && Nova.Shop.Font == null ? throw new NovaException(Nova.Shop.Message) : got; }
                mods.Keep(kind, file); Nova.State.Mods.Set(kind, Mods.Own); if (kind == "cursor") Nova.State.Mods.Tip = null; Nova.Save(); break;
            }
            case "show":
                ShowPage(message["page"]?.ToString()); break;
            case "homeImage": {
                var (home, name) = message["kind"]?.ToString() switch { "window" => (Nova.State.Window, "window-picture"), "loading" => (Nova.State.Mods.Loading, "loading-picture"), _ => (Nova.State.Home, "roblox-background") };
                if (Pick("Choose a picture", Pictures) is not { } file) break;
                HomeArt.Keep(file, HomeArt.File(folder, name)); home.Style = "Image"; home.Picture++; Nova.Save(); break;
            }
            case "screenshot": { var window = finder.Window; if (window == 0) throw new NovaException("Open Roblox first, and don't minimize it."); var file = await Task.Run(() => Screenshot.Take(window, Shots)); shot = $"Saved {Path.GetFileName(file)}."; break; }
            case "shotFolder": Open(Directory.CreateDirectory(Shots).FullName); break;
            case "musicAdd": { using var pick = new OpenFileDialog { Title = "Add songs", Multiselect = true, Filter = "Songs|" + string.Join(';', Songs.Endings.Select(e => "*" + e)) }; if (pick.ShowDialog(this) == DialogResult.OK) Music.Add(pick.FileNames); break; }
            case "musicFolder": { using var pick = new FolderBrowserDialog { Description = "Add a folder with songs", UseDescriptionForTitle = true }; if (pick.ShowDialog(this) == DialogResult.OK) Music.Add([pick.SelectedPath]); break; }
            case "musicToggle": Music.Toggle(); break;
            case "musicSkip": Music.Skip(message["by"]?.ToString() == "-1" ? -1 : 1); break;
            case "modFolder": Open(Directory.CreateDirectory(Path.Combine(folder, "Roblox")).FullName); break;
            case "drag": (message["from"]?.ToString() == "chat" ? Chat : Hud).Drag(); break;
            default: throw new NovaException("Unknown request.");
        }
        Tell(true);
        return true;
    }
}

/// The small panel on top of Roblox.
sealed class HudWindow : Form {
    readonly Launcher nova; readonly string folder; readonly Func<string, byte[]?> own; readonly bool chat; bool ready, moved; DateTime retry; Rectangle client, start; Point grabbed; float scale = 1; readonly System.Windows.Forms.Timer drag = new() { Interval = 10 };
    public NovaView? View { get; private set; }
    /// Why the panel couldn't start, in Windows' words.
    public string Problem { get; private set; } = "";
    Hud Look => chat ? nova.State.Chat : nova.State.Hud;
    /// With `chat` it is the chat button, which opens into the chat.
    public HudWindow(Launcher nova, string folder, Func<string, byte[]?> own, bool chat = false) {
        this.nova = nova; this.folder = folder; this.own = own; this.chat = chat; Text = chat ? "Nova Chat" : "Nova HUD"; FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; AutoScaleMode = AutoScaleMode.None;
        BackColor = ColorTranslator.FromHtml(nova.State.Theme.Background); drag.Tick += (_, _) => Dragged();
    }
    protected override bool ShowWithoutActivation => true; // The game keeps the keyboard.
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x8 | 0x80; return p; } } // On top, and not in Alt + Tab.
    /// Round corners, as on the Mac. shortcut: Windows cuts along whole pixels, use a see-through window if the edge looks rough.
    protected override void OnSizeChanged(EventArgs e) {
        base.OnSizeChanged(e); var d = Math.Min(Math.Min(Width, Height), (int)(42 * scale)); if (d < 2) return;
        using var shape = new System.Drawing.Drawing2D.GraphicsPath(); shape.AddArc(0, 0, d, d, 180, 90); shape.AddArc(Width - d, 0, d, d, 270, 90); shape.AddArc(Width - d, Height - d, d, d, 0, 90); shape.AddArc(0, Height - d, d, d, 90, 90); shape.CloseFigure();
        var old = Region; Region = new(shape); old?.Dispose();
    }
    /// Where the panel goes on a game that fills `client`. The chat gets the HUD as its `next`, and sits beside it until you drag it away.
    public static Rectangle Place(Rectangle client, Hud look, float scale, Hud? next = null) {
        int Px(int points) => (int)(points * scale); var (wide, high) = next == null ? look.Open ? (400, 480) : (156, 42) : look.Open ? (340, 480) : (42, 42);
        var size = new Size(Math.Min(client.Width - Px(24), Px(wide)), Math.Min(client.Height - Px(48), Px(high))); var free = Free(client, size, scale);
        if (next is { Enabled: true } && look.X == null) {
            var hud = Place(client, next, scale); bool right = hud.X + hud.Width / 2 > client.X + client.Width / 2, low = hud.Y + hud.Height / 2 > client.Y + client.Height / 2;
            return new(Math.Clamp(right ? hud.Left - Px(8) - size.Width : hud.Right + Px(8), free.Left, free.Right), Math.Clamp(low ? hud.Bottom - size.Height : hud.Top, free.Top, free.Bottom), size.Width, size.Height);
        }
        double x = look.X ?? (look.Corner.EndsWith("Right") ? 1 : 0), y = look.Y ?? (look.Corner.StartsWith("top") ? 0 : 1);
        return new(free.X + (int)(free.Width * x), free.Y + (int)(free.Height * y), size.Width, size.Height);
    }
    /// Where the panel's top left corner may be.
    static Rectangle Free(Rectangle client, Size size, float scale) { var edge = (int)(12 * scale); return new(client.X + edge, client.Y + edge, Math.Max(0, client.Width - size.Width - 2 * edge), Math.Max(0, client.Height - size.Height - 2 * edge)); }
    /// Follows the mouse until you let go. A small move is still a click.
    public void Drag() { if (drag.Enabled) return; (grabbed, start, moved) = (Cursor.Position, Bounds, false); drag.Start(); }
    void Dragged() {
        var free = Free(client, Size, scale); Point now = Cursor.Position, by = new(now.X - grabbed.X, now.Y - grabbed.Y); moved |= Math.Abs(by.X) + Math.Abs(by.Y) > 5;
        if (moved) Location = new(Math.Clamp(start.X + by.X, free.Left, free.Right), Math.Clamp(start.Y + by.Y, free.Top, free.Bottom));
        if (Native.Holding) return;
        drag.Stop(); if (!moved) return;
        Look.X = free.Width == 0 ? 0 : (double)(Left - free.X) / free.Width; Look.Y = free.Height == 0 ? 0 : (double)(Top - free.Y) / free.Height; nova.Save();
    }
    public async void Follow((nint Window, Rectangle Client)? roblox) {
        if (roblox is not { } r || !Look.Enabled) { if (Visible) Hide(); return; }
        if (View == null) {
            if (DateTime.UtcNow < retry) return;
            var view = View = new(nova, chat ? "chat" : "hud", own); Controls.Add(view); _ = view.Handle; view.Shown += () => { if (View == view) (ready, Problem) = (true, ""); }; view.Lost += () => Drop(view);
            try { await view.Start(folder); } catch (Exception e) { if (!IsDisposed) { Problem = e.Message; retry = DateTime.UtcNow.AddSeconds(5); Drop(view); } } // Tried again soon.
            return;
        }
        if (!ready) return;
        client = r.Client; scale = Native.GetDpiForWindow(r.Window) / 96f; var place = Place(client, Look, scale, chat ? nova.State.Hud : null);
        if (Bounds != place && !drag.Enabled) Bounds = place;
        if (!Visible) { Show(); Raise(); } else if (Native.Under(Handle, r.Window)) Raise();
    }
    void Raise() => Native.SetWindowPos(Handle, Native.OnTop, 0, 0, 0, 0, Native.NoMove | Native.NoSize | Native.NoActivate);
    /// Takes away a page that doesn't work, so that a new one is made.
    void Drop(NovaView view) { if (View != view) return; (View, ready) = (null, false); if (Visible) Hide(); Controls.Remove(view); view.Dispose(); }
}

/// The crosshair in the middle of a game. Clicks pass through it.
sealed class CrosshairWindow : NativeWindow, IDisposable {
    const int Side = 64; (Crosshair, float)? drawn; Rectangle place;
    public bool Visible { get; private set; }
    public void Follow((nint Window, Rectangle Client)? roblox, Crosshair look, nint below) {
        if (roblox is not { } r) { if (Visible) { Native.SetWindowPos(Handle, 0, 0, 0, 0, 0, Native.NoSize | Native.NoMove | Native.NoOrder | Native.NoActivate | Native.HideIt); Visible = false; } return; }
        if (Handle == 0) CreateHandle(new CreateParams { Caption = "Nova crosshair", Style = unchecked((int)0x80000000), ExStyle = 0x8 | 0x20 | 0x80 | 0x80000 | 0x8000000 });
        var scale = Native.GetDpiForWindow(r.Window) / 96f; var side = (int)(Side * scale);
        if (drawn != (look, scale)) { Native.Paint(Handle, look.Pixels(Side, scale), side); drawn = (look, scale); }
        var now = new Rectangle(r.Client.X + (r.Client.Width - side) / 2, r.Client.Y + (r.Client.Height - side) / 2 - (int)(look.Nudge * scale), side, side);
        var under = Visible && Native.Under(Handle, r.Window); if (Visible && now == place && !under) return;
        Native.SetWindowPos(Handle, below == 0 ? Native.OnTop : below, now.X, now.Y, 0, 0, Native.NoSize | Native.NoActivate | Native.Show | (Visible && !under ? Native.NoOrder : 0)); (place, Visible) = (now, true);
    }
    public void Dispose() => DestroyHandle();
}
