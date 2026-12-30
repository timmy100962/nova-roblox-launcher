using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text.Json.Nodes;
using Nova;

namespace Nova.AppTests;

static class Program {
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, int data, nint extra);
    static readonly List<string> Log = []; static readonly Stopwatch Clock = Stopwatch.StartNew(); static int failed; static string shots = "";
    static void Check(bool ok, string name) { Log.Add($"{(ok ? "ok      " : "FAILED  ")}{name} [{Clock.Elapsed.TotalSeconds:F0} s]"); if (!ok) failed++; File.WriteAllLines(Path.Combine(shots, "results.txt"), Log); }

    [STAThread] static int Main(string[] args) {
        ApplicationConfiguration.Initialize();
        if (args is ["roblox", var folder]) { Application.Run(new PretendRoblox(folder)); return 0; }
        shots = Path.GetFullPath(args[0]); Directory.CreateDirectory(shots);
        try { using (var gpu = new Gpu(true)) ShaderTests.Run(gpu, Check, shots); } catch (Exception e) { Check(false, "shaders: " + e); }
        // A box that waits for a click would stop everything, so the rest has two and a half minutes.
        using var limit = new System.Threading.Timer(_ => { Check(false, "took too long after the line above"); Shot("stuck"); Environment.Exit(1); }, null, 150_000, Timeout.Infinite);
        var data = Directory.CreateTempSubdirectory("nova-app-test-").FullName; var logs = Directory.CreateDirectory(Path.Combine(data, "logs")).FullName;
        Stage(logs, "UGCGame");
        var window = new MainWindow(Path.Combine(data, "nova"), logs); window.Shaders.Software = true; if (Native.Store) window.WindowState = FormWindowState.Maximized;
        window.Shown += async (_, _) => { try { await Pages(window, data); } catch (Exception e) { Check(false, "pages: " + e); } try { await Game(window, data, logs); } catch (Exception e) { Check(false, "game: " + e); } window.Close(); };
        Application.Run(window);
        Log.Add(failed == 0 ? $"Passed {Log.Count} Windows checks." : $"{failed} of {Log.Count} checks failed."); File.WriteAllLines(Path.Combine(shots, "results.txt"), Log);
        return failed == 0 ? 0 : 1;
    }
    static void Stage(string logs, string stage) => File.AppendAllText(Path.Combine(logs, "0.1_Player_TEST_last.log"), $"[FLog::SingleSurfaceApp] setStage: (stage:{stage})\n");
    static async Task<bool> Until(Func<bool> done, int seconds = 15) { for (var end = DateTime.UtcNow.AddSeconds(seconds); DateTime.UtcNow < end; await Task.Delay(50)) if (done()) return true; return done(); }
    static Bitmap Shot(string name) {
        var all = Screen.PrimaryScreen!.Bounds; var b = new Bitmap(all.Width, all.Height, PixelFormat.Format32bppRgb); using var g = Graphics.FromImage(b); g.CopyFromScreen(all.Location, Point.Empty, all.Size); b.Save(Path.Combine(shots, name + ".png")); return b;
    }
    static (double R, double G, double B) Average(Bitmap b, Rectangle area) {
        double r = 0, g = 0, l = 0; var n = 0; for (var y = area.Top; y < area.Bottom; y += 4) for (var x = area.Left; x < area.Right; x += 4) { var c = b.GetPixel(x, y); r += c.R; g += c.G; l += c.B; n++; } return (r / n, g / n, l / n);
    }
    static async Task Pages(MainWindow nova, string data) {
        // The pages, in the real web view.
        CoreFrame? chat = null; await Until(() => nova.View.CoreWebView2 != null); var web = nova.View.CoreWebView2!;
        web.FrameCreated += (_, e) => chat = new(e.Frame);
        async Task<string> Js(string code) => JsonNode.Parse(await web.ExecuteScriptAsync(code).WaitAsync(TimeSpan.FromSeconds(10)))?.ToString() ?? "";
        async Task<bool> Page(string code, int seconds = 15) { for (var end = DateTime.UtcNow.AddSeconds(seconds); DateTime.UtcNow < end; await Task.Delay(100)) if (await Js(code) == "true") return true; return false; }
        await Page("document.querySelectorAll('.card').length===3");
        // Answers questions such as "Sign out?" by itself. The setting starts with the next page.
        var asked = 0; web.Settings.AreDefaultScriptDialogsEnabled = false; web.ScriptDialogOpening += (_, e) => { asked++; e.Accept(); }; web.Reload(); await Task.Delay(1000);
        async Task Picture(string name) { await Task.Delay(500); using var file = File.Create(Path.Combine(shots, name + ".png")); await web.CapturePreviewAsync(Microsoft.Web.WebView2.Core.CoreWebView2CapturePreviewImageFormat.Png, file); }
        Check(await Page("document.querySelectorAll('.card').length===3"), "the home page shows the starter games"); await Picture("page-home");
        // Roblox's picture server may not answer GitHub's PCs, so the page is only checked when it does.
        var link = (await Web.Images(["920587237"], false)).GetValueOrDefault("920587237"); var reply = "no link";
        if (link != null) try { using var client = new HttpClient(); reply = ((int)(await client.GetAsync(link)).StatusCode).ToString(); } catch (HttpRequestException e) { reply = e.Message; }
        var pictures = await Js("JSON.stringify([...document.images].map(i=>new URL(i.src).host+' '+i.naturalWidth))"); Check(reply != "200" || pictures.Contains("rbxcdn.com 256"), $"game pictures show: {pictures}, picture server: {reply}");
        foreach (var page in new[] { "library", "servers", "shaders", "circle", "daily", "hud", "appearance", "guide" }) { await Js($"go('{page}')"); Check(await Page("document.querySelector('#page').innerText.length>40"), $"the {page} page opens"); await Picture("page-" + page); }
        Check(await Js("!!document.querySelector('[data-page=mods]')") == (Native.Store ? "false" : "true"), "Roblox Mods is left out of the Store version only");
        await Js("go('chat')");
        Check(await Until(() => chat != null), "the chat page opens");
        for (var i = 0; i < 100 && await chat!.Js("document.body.innerText.includes('Get my code')") != "true"; i++) await Task.Delay(100);
        Check(await chat!.Js("document.body.innerText.includes('Get my code')") == "true", "chat asks for a Roblox name, over its own channel"); await Picture("page-chat");
        Check(await chat.Js("location.origin") == "https://chat.nova.example", "chat has its own address");
        await chat.Js("window.r='';window.webkit.messageHandlers.nova.postMessage({action:'play',id:'x'}).then(()=>r='allowed',e=>r=e.message)"); await Task.Delay(500);
        Check(await chat.Js("window.r") == "Unknown request.", "the chat page can't start games: " + await chat.Js("window.r"));
        await chat.Js("window.r='';fetch('https://example.com/').then(()=>r='allowed',()=>r='blocked')"); await Task.Delay(1500);
        Check(await chat.Js("window.r") == "blocked", "the chat page can't reach other websites");
        await chat.Js("window.r='';api('/api/auth/start',{name:'!'},false).then(()=>r='ok',e=>r=e.message)"); await Task.Delay(4000);
        Check(await chat.Js("window.r") is { Length: > 0 } said && !said.Contains("Could not reach"), "the chat server answers: " + await chat.Js("window.r"));
        await chat.Js("setTimeout(()=>{window.r=String(confirm('test'))},0)"); await Task.Delay(1000);
        Check(asked == 1 && await chat.Js("window.r") == "true", $"chat can ask you to confirm: {asked} asked, answer {await chat.Js("window.r")}");
        await Js("location.href='https://example.com/'"); await Task.Delay(700); Check(web.Source.StartsWith("https://nova.example/"), "Nova's window can't be sent to a website"); await Js("go('home')");

        var me = (IHost)nova; var token = new string('x', 43); me.WriteSecret(token);
        Check(me.ReadSecret() == token && !File.ReadAllText(Path.Combine(data, "nova", "chat-login")).Contains(token), "the chat login is stored encrypted"); me.WriteSecret(""); Check(me.ReadSecret() == "", "signing out removes it");

    }
    static async Task Game(MainWindow nova, string data, string logs) {
        // A window that calls itself Roblox.
        var folder = AppContext.BaseDirectory; File.Copy(Path.Combine(folder, "AppTests.exe"), Path.Combine(folder, "RobloxPlayerBeta.exe"), true);
        using var game = Process.Start(new ProcessStartInfo(Path.Combine(folder, "RobloxPlayerBeta.exe"), ["roblox", data]))!;
        try {
            await Until(() => { game.Refresh(); return game.MainWindowHandle != 0; }); var roblox = game.MainWindowHandle;
            async Task Front() { for (var i = 0; i < 20 && Native.GetForegroundWindow() != roblox; i++) { Native.Press('W', false); Native.SetForegroundWindow(roblox); await Task.Delay(100); } }
            await Front(); Check(Native.GetForegroundWindow() == roblox, "the pretend Roblox is in front");
            Check(await Until(() => nova.Hud.Visible), "the HUD shows on Roblox");
            var client = Native.Client(roblox); Check(nova.Hud.Bounds == HudWindow.Place(client, nova.Nova.State.Hud, Native.GetDpiForWindow(roblox) / 96f), "the HUD is in its corner");
            await Task.Delay(1500); var middle = new Rectangle(client.X + client.Width / 2 - 100, client.Y + client.Height / 2 - 60, 200, 120); using var plain = Shot("game-plain"); var before = Average(plain, middle);
            async Task Ask(string action, object? extra = null) { var m = System.Text.Json.JsonSerializer.SerializeToNode(extra ?? new { })!.AsObject(); m["action"] = action; await nova.Nova.Handle(m); }

            await Ask("shader", new { look = "Moonlight" });
            Check(await Until(() => nova.Shaders.Current?.Frames > 60, 40), $"Moonlight is drawn on Roblox: {nova.Shaders.Current?.Frames} pictures, {nova.Shaders.Message}");
            using (var shot = Shot("game-moonlight")) { var now = Average(shot, middle); Check(now.R < before.R * 0.75 && now.B / now.R > before.B / before.R * 1.3, $"it can be seen: {before} became {now}"); }
            using (var shot = Shot("game-border")) { var edge = Native.Frame(roblox); var side = Average(shot, new(edge.X, edge.Y + 100, 1, 200)); Check(Overlay.Border != "Allowed" || !(side.R > 200 && side.G > 130 && side.B < 80), $"no yellow border when Windows allows that: {Overlay.Border}, {side}"); }
            Check(nova.Hud.Visible && Native.GetForegroundWindow() == roblox, "the game keeps the keyboard");
            SetCursorPos(middle.X + 50, middle.Y + 50); mouse_event(2, 0, 0, 0, 0); mouse_event(4, 0, 0, 0, 0);
            Check(await Until(() => Told(data).Contains("click")), "clicks reach the game through the look");
            await Ask("hud", new { open = true }); Check(await Until(() => nova.Hud.Height > 300), "the HUD opens"); await Task.Delay(1500); using (Shot("game-hud-open")) { }
            // A click on the HUD must land on the HUD, on top of the look.
            var bar = nova.Hud.Bounds; SetCursorPos(bar.X + 40, bar.Y + 18); await Task.Delay(200); mouse_event(2, 0, 0, 0, 0); mouse_event(4, 0, 0, 0, 0);
            Check(await Until(() => !nova.Nova.State.Hud.Open, 5), "a click on its bar closes it"); Check(await Until(() => nova.Hud.Visible && nova.Hud.Height < 100), "the HUD stays while you use it");
            await Front();

            Stage(logs, "LuaApp"); Check(await Until(() => nova.Shaders.Current == null, 8), "the look stops on Roblox's home page: " + nova.Shaders.Message);
            await Task.Delay(500); using (var shot = Shot("home-plain")) { }
            await Ask("home", new { style = "Gradient", color = "#0A3C8C", second = "#5A1A73" });
            Check(await Until(() => nova.Shaders.Current?.Frames > 5, 20), "the Roblox background is drawn: " + nova.Shaders.Message); await Task.Delay(700);
            using (var shot = Shot("home-gradient")) { var now = Average(shot, new(client.X + client.Width / 2 - 40, client.Bottom - 60, 80, 40)); Check(now.B > 80 && now.R < 90, $"the page behind the games changed color: {now}"); }
            Stage(logs, "UGCGame"); Check(await Until(() => nova.Shaders.Message.StartsWith("Moonlight"), 8), "back in a game the look returns");

            await Front(); await Ask("circle", new { speed = "Fast", minutes = 1 }); await Ask("circleStart"); await Task.Delay(3000);
            Check(nova.Circle.Active && new[] { "+W", "+D", "+S" }.All(Told(data).Contains), "AFK Circle walks: " + Told(data).Replace("\n", " "));
            await Ask("circleStop"); await Task.Delay(400); var keys = Told(data);
            Check("WASD".All(k => keys.LastIndexOf("+" + k) <= keys.LastIndexOf("-" + k)), "every key is let go when it stops");
            await Front(); await Ask("circleStart"); await Until(() => nova.Circle.Message.StartsWith("Walking")); nova.Activate(); Native.SetForegroundWindow(nova.Handle);
            Check(await Until(() => !nova.Circle.Active, 5), "leaving Roblox stops it: " + nova.Circle.Message);
            Check(await Until(() => !nova.Hud.Visible && nova.Shaders.Current == null, 5), "the HUD and the look go away with it");
        } finally { if (!game.HasExited) game.Kill(); }
    }
    static string Told(string data) { try { using var s = new StreamReader(new FileStream(Path.Combine(data, "heard.txt"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite)); return s.ReadToEnd().ReplaceLineEndings("\n"); } catch (FileNotFoundException) { return ""; } }
    sealed class CoreFrame(Microsoft.Web.WebView2.Core.CoreWebView2Frame frame) { public async Task<string> Js(string code) => JsonNode.Parse(await frame.ExecuteScriptAsync(code).WaitAsync(TimeSpan.FromSeconds(10)))?.ToString() ?? ""; }
}

/// Stands in for Roblox: a moving world, or a home page when its log says so. Writes down the keys and clicks it gets.
sealed class PretendRoblox : Form {
    readonly StreamWriter heard; readonly string folder; int step; bool home;
    public PretendRoblox(string folder) {
        this.folder = folder; heard = new(new FileStream(Path.Combine(folder, "heard.txt"), FileMode.Create, FileAccess.Write, FileShare.ReadWrite)) { AutoFlush = true };
        Text = "Roblox"; ClientSize = new(900, 560); StartPosition = FormStartPosition.CenterScreen; DoubleBuffered = true;
        KeyDown += (_, e) => heard.WriteLine("+" + e.KeyCode); KeyUp += (_, e) => heard.WriteLine("-" + e.KeyCode); MouseDown += (_, _) => heard.WriteLine("click");
        var timer = new System.Windows.Forms.Timer { Interval = 16 }; timer.Tick += (_, _) => { step++; if (step % 20 == 0) home = new RobloxStage(Path.Combine(folder, "logs")).Read() == "LuaApp"; Invalidate(); }; timer.Start();
    }
    protected override void OnPaint(PaintEventArgs e) {
        var g = e.Graphics; void Box(int x, int y, int w, int h, int r, int gr, int b) { using var brush = new SolidBrush(Color.FromArgb(r, gr, b)); g.FillRectangle(brush, x, y, w, h); }
        if (home) {
            g.Clear(Color.FromArgb(65, 10, 6)); Box(0, 0, 40, ClientSize.Height, 49, 4, 2); Box(80, 60, 240, 150, 87, 36, 32); for (var x = 0; x < 12; x++) for (var y = 0; y < 8; y++) Box(380 + x * 20, 60 + y * 20, 20, 20, 120 + x * 10, 60 + y * 20, 200 - x * 9);
            using var font = new Font("Segoe UI", 18, FontStyle.Bold); g.DrawString("Recommended For You", font, Brushes.White, 80, 250); return;
        }
        for (var x = 0; x < 70; x++) for (var y = 0; y < 15; y++) { var shade = 60 + (x * 37 + y * 91) % 130; Box(x * 40 - step * 4 % 1600, y * 40, 40, 40, 90 + shade / 2, 200 - shade, 90); }
        using var menu = new Font("Segoe UI", 22, FontStyle.Bold); g.DrawString("Shop   Pets   Trade", menu, Brushes.White, 30, ClientSize.Height - 70);
    }
}
