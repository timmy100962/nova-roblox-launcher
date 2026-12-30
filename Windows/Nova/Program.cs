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
    public readonly Launcher Nova; public readonly HudWindow Hud; public readonly ShaderController Shaders; public readonly CircleWalk Circle; public readonly NovaView View; readonly ModBuilder mods;
    readonly string folder; readonly RobloxFinder finder = new(); readonly System.Windows.Forms.Timer timer = new() { Interval = 100 };
    readonly Native.WinEvent switched; readonly nint hook; string told = ""; bool ticking;

    public MainWindow(string folder, string logs) {
        this.folder = folder; mods = new(folder); Nova = new(folder, this);
        Text = "Nova Launcher"; ClientSize = new(1120, 740); MinimumSize = new(640, 480); StartPosition = FormStartPosition.CenterScreen; AutoScaleMode = AutoScaleMode.Dpi;
        BackColor = ColorTranslator.FromHtml(Nova.State.Theme.Background); Icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        Controls.Add(View = new(Nova, false)); Hud = new(Nova, folder); Shaders = new(Nova, folder, logs);
        Circle = new(() => finder.Front()?.Window); // The HUD doesn't count here: keys would go to it instead of the game.
        Nova.Changed += () => { Tick(); Tell(true); };
        timer.Tick += (_, _) => Tick();
        switched = (_, _, _, _, _, _, _) => { if (!IsDisposed) Tick(); }; // Another app came to the front.
        hook = Native.SetWinEventHook(3, 3, 0, switched, 0, 0, 0);
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.DarkTitle(Handle); }
    protected override async void OnLoad(EventArgs e) {
        base.OnLoad(e);
        try { await View.Start(folder); timer.Start(); }
        catch (WebView2RuntimeNotFoundException) {
            if (MessageBox.Show(this, "Nova needs Microsoft Edge WebView2, a free part of Windows that this PC doesn't have.\n\nOpen Microsoft's page to get it?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes) Open("https://developer.microsoft.com/microsoft-edge/webview2/");
            Close();
        }
    }
    protected override void OnFormClosed(FormClosedEventArgs e) {
        timer.Stop(); Native.UnhookWinEvent(hook); Circle.Dispose(); Shaders.Dispose(); Hud.Close(); base.OnFormClosed(e);
    }
    void Tick() {
        if (ticking || !timer.Enabled) return; // Showing a window can bring on another tick.
        ticking = true;
        try { var roblox = finder.Front(Hud.IsHandleCreated ? Hud.Handle : 0); Hud.Follow(roblox); Shaders.Tick(roblox, Hud.Visible ? Hud.Handle : 0); Tell(false); } finally { ticking = false; }
    }
    /// Tells the pages about a change.
    void Tell(bool always) {
        var status = Status().ToJsonString() + DateTime.Now.Date;
        if (!always && status == told) return;
        told = status; var message = new JsonObject { ["state"] = Nova.Snapshot() }; View.Send(message); Hud.View?.Send(message);
    }

    bool installed; DateTime checkedAt;
    public bool HasRoblox {
        get {
            if (DateTime.UtcNow - checkedAt < TimeSpan.FromSeconds(5)) return installed;
            checkedAt = DateTime.UtcNow; using var key = Registry.ClassesRoot.OpenSubKey(@"roblox\shell\open\command"); return installed = key != null;
        }
    }
    public bool Open(string link) { try { if (!Native.Store && link.StartsWith("roblox:") && mods.Open(link)) return true; Process.Start(new ProcessStartInfo(link) { UseShellExecute = true })?.Dispose(); return true; } catch (System.ComponentModel.Win32Exception) { return false; } }
    string Secret => Path.Combine(folder, "chat-login");
    public string ReadSecret() { try { return File.Exists(Secret) ? Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(Secret), null, DataProtectionScope.CurrentUser)) : ""; } catch (CryptographicException) { return ""; } }
    public void WriteSecret(string value) { if (value == "") File.Delete(Secret); else File.WriteAllBytes(Secret, ProtectedData.Protect(Encoding.UTF8.GetBytes(value), null, DataProtectionScope.CurrentUser)); }
    public JsonObject Status() => new() {
        ["roblox"] = HasRoblox, ["shader"] = Shaders.Message, ["chat"] = NovaView.Chat, ["version"] = Application.ProductVersion.Split('+')[0], ["store"] = Native.Store, ["mods"] = mods.Status(),
        ["walk"] = new JsonObject { ["active"] = Circle.Active, ["message"] = Circle.Message, ["left"] = Circle.Left }
    };
    Task<JsonNode?> IHost.Handle(string action, JsonObject message) {
        if (Native.Store && action.StartsWith("mod")) throw new NovaException("The Microsoft Store version has no Roblox Mods."); // The Store does not allow changing another app.
        switch (action) {
            case "circleStart": Circle.Start(Nova.State.Circle); break;
            case "circleStop": Circle.Stop(); break;
            case "modBuild": _ = mods.Build(Nova.State.Mods); break;
            case "modOpen": if (!mods.Open(null)) throw new NovaException("Build your copy first."); break;
            case "modRemove": mods.Remove(); break;
            case "modFile": {
                var kind = message["kind"]?.ToString() ?? ""; using var pick = new OpenFileDialog { Title = "Choose your own " + kind, Filter = ModBuilder.Filter(kind) };
                if (pick.ShowDialog(this) != DialogResult.OK) break;
                mods.Keep(kind, pick.FileName); Nova.State.Mods.Set(kind, Mods.Own); Nova.Save(); break;
            }
            case "show":
                if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
                Activate(); View.Send(new() { ["page"] = message["page"]?.DeepClone() }); break;
            case "homeImage": {
                using var pick = new OpenFileDialog { Title = "Choose a background", Filter = "Pictures|*.png;*.jpg;*.jpeg;*.bmp;*.gif" };
                if (pick.ShowDialog(this) != DialogResult.OK) break;
                HomeArt.Keep(pick.FileName, folder); Nova.State.Home.Style = "Image"; Nova.State.Home.Picture++; Nova.Save(); break;
            }
            default: throw new NovaException("Unknown request.");
        }
        Tell(true);
        return Task.FromResult<JsonNode?>(true);
    }
}

/// The small panel on top of Roblox.
sealed class HudWindow : Form {
    readonly Launcher nova; readonly string folder; bool ready;
    public NovaView? View { get; private set; }
    public HudWindow(Launcher nova, string folder) {
        this.nova = nova; this.folder = folder; Text = "Nova HUD"; FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; AutoScaleMode = AutoScaleMode.None;
        BackColor = ColorTranslator.FromHtml(nova.State.Theme.Background);
    }
    protected override bool ShowWithoutActivation => true; // The game keeps the keyboard.
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x8 | 0x80; return p; } } // On top, and not in Alt + Tab.
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.RoundCorners(Handle); }
    /// Where the panel goes on a game that fills `client`.
    public static Rectangle Place(Rectangle client, Hud hud, float scale) {
        int Px(int points) => (int)(points * scale);
        var size = new Size(Math.Min(client.Width - Px(24), Px(hud.Open ? 400 : 156)), Math.Min(client.Height - Px(48), Px(hud.Open ? 480 : 42)));
        return new(new(hud.Corner.EndsWith("Right") ? client.Right - size.Width - Px(12) : client.X + Px(12), hud.Corner.StartsWith("top") ? client.Y + Px(12) : client.Bottom - size.Height - Px(12)), size);
    }
    public async void Follow((nint Window, Rectangle Client)? roblox) {
        if (roblox is not { } r || !nova.State.Hud.Enabled) { if (Visible) Hide(); return; }
        if (View == null) {
            Controls.Add(View = new(nova, true)); _ = View.Handle; View.Shown += () => ready = true;
            await View.Start(folder); return;
        }
        if (!ready) return;
        var place = Place(r.Client, nova.State.Hud, Native.GetDpiForWindow(r.Window) / 96f);
        if (Bounds != place) Bounds = place;
        if (!Visible) { Show(); Native.SetWindowPos(Handle, Native.OnTop, 0, 0, 0, 0, Native.NoMove | Native.NoSize | Native.NoActivate); }
    }
}
