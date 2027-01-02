using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text.Json.Nodes;
using Nova;

namespace Nova.AppTests;

static class Program {
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, int data, nint extra);
    [DllImport("user32.dll")] static extern nint WindowFromPoint(Point point);
    [DllImport("user32.dll")] static extern nint GetAncestor(nint window, uint which);
    static readonly List<string> Log = []; static readonly Stopwatch Clock = Stopwatch.StartNew(); static int failed; static string shots = "";
    static void Check(bool ok, string name) { Log.Add($"{(ok ? "ok      " : "FAILED  ")}{name} [{Clock.Elapsed.TotalSeconds:F0} s]"); if (!ok) failed++; File.WriteAllLines(Path.Combine(shots, "results.txt"), Log); }

    [STAThread] static int Main(string[] args) {
        ApplicationConfiguration.Initialize();
        if (args is ["roblox", var folder]) { Application.Run(new PretendRoblox(folder)); return 0; }
        shots = Path.GetFullPath(args[0]); Directory.CreateDirectory(shots);
        try { using (var gpu = new Gpu(true)) ShaderTests.Run(gpu, Check, shots); } catch (Exception e) { Check(false, "shaders: " + e); }
        // A box that waits for a click would stop everything, so the rest has three and a half minutes.
        using var limit = new System.Threading.Timer(_ => { Check(false, "took too long after the line above"); Shot("stuck"); Environment.Exit(1); }, null, 210_000, Timeout.Infinite);
        var data = Directory.CreateTempSubdirectory("nova-app-test-").FullName; var logs = Directory.CreateDirectory(Path.Combine(data, "logs")).FullName;
        Stage(logs, "UGCGame");
        var window = new MainWindow(Path.Combine(data, "nova"), logs); window.Shaders.Software = true;
        window.Shown += async (_, _) => { try { await Pages(window, data); } catch (Exception e) { Check(false, "pages: " + e); } try { Mod(data); } catch (Exception e) { Check(false, "mods: " + e); } try { await Game(window, data, logs); } catch (Exception e) { Check(false, "game: " + e); } window.Close(); };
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
        foreach (var page in new[] { "library", "servers", "mods", "skies", "cursors", "shaders", "extras", "circle", "daily", "hud", "appearance", "themes", "guide", "settings" }) { await Js($"go('{page}')"); Check(await Page("document.querySelector('#page').innerText.length>40"), $"the {page} page opens"); await Picture("page-" + page); }
        // Your own font, in the zip it was downloaded in. The gallery shows it first, in its own letters.
        var star = Path.Combine(data, "star.zip"); using (var zip = System.IO.Compression.ZipFile.Open(star, System.IO.Compression.ZipArchiveMode.Create)) using (var s = zip.CreateEntry("Star.ttf").Open()) s.Write(ModBuilder.Font("Lobster"));
        nova.Nova.Got(await nova.Nova.Shop.Open(star)); await nova.Nova.Handle(new() { ["action"] = "theme", ["font"] = Mods.Own }); await Js("go('themes')");
        Check(await Page("document.querySelector('.fonts article strong')?.textContent==='Star'&&[...document.fonts].some(f=>f.family.includes('My file')&&f.status==='loaded')"), "your own font shows: " + nova.Nova.Shop.Message + await Js("JSON.stringify([...document.fonts].filter(f=>f.status!=='unloaded').map(f=>f.family+f.status).slice(0,3))"));
        await Js("document.querySelector('.fonts').scrollIntoView()"); await Picture("own-font");
        // The fonts from DaFont come by themselves. DaFont may not answer GitHub's PCs, so this only tells how many came, and checks that those show.
        await Until(() => nova.Nova.Shop.Fonts.Length == 7, 45); var here = nova.Nova.Shop.Fonts; Console.WriteLine($"DaFont gave {here.Length} of 7 fonts: {string.Join(", ", here)}");
        Check(here.Length == 0 || await Page($"[...document.querySelectorAll('.fonts article strong')].slice(1,{here.Length + 1}).map(e=>e.textContent).join(', ')==='{string.Join(", ", here)}'&&[...document.fonts].some(f=>f.family.includes('{here[0]}')&&f.status==='loaded')"), "fonts from DaFont show in the gallery"); await Picture("dafont");
        nova.Nova.State.Mods.Font = Mods.Original; await nova.Nova.Handle(new() { ["action"] = "theme", ["font"] = "" });
        // Games have an id of their own. It once took the place of the message's number, so the page never heard back.
        await Js("window.r='';ask('favorite',{id:state.games[0].id}).then(()=>window.r='answered')"); Check(await Page("window.r==='answered'", 5), "the page hears back when it asks something about a game");
        await Js("window.r='';ask('fontGet',{id:'none'}).catch(e=>window.r=e.message)"); Check(await Page("window.r==='Unknown font.'", 5), "and why something didn't work");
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

        using (var number = Native.BadgePicture(12)) { number.Save(Path.Combine(shots, "badge.png")); Check(number.GetPixel(15, 2) is { R: > 200, G: < 90 } && number.GetPixel(0, 0).A == 0, "the red number"); }
        Check(Native.Badge(nova.Handle, 3) && Native.Badge(nova.Handle, 0), "the taskbar takes the number"); nova.Notify(new("dm", "Sam", "", "hello")); Check(!nova.Looking("chat"), "a chat that isn't open isn't read");
        var me = (IHost)nova; var token = new string('x', 43); me.WriteSecret(token);
        Check(me.ReadSecret() == token && !File.ReadAllText(Path.Combine(data, "nova", "chat-login")).Contains(token), "the chat login is stored encrypted"); me.WriteSecret(""); Check(me.ReadSecret() == "", "signing out removes it");
    }
    /// Changes a pretend Roblox folder, with every kind of mod at once.
    static void Mod(string data) {
        var copy = Path.Combine(data, "pretend"); string At(string path) => Path.Combine(copy, path); void Old(string path, byte[] was) { Directory.CreateDirectory(Path.GetDirectoryName(At(path))!); File.WriteAllBytes(At(path), was); }
        string[] sky = [.. new[] { "ft", "lf", "bk", "rt", "up", "dn" }.Select(s => $"PlatformContent/pc/textures/sky/sky512_{s}.tex")];
        string[] changed = [.. sky, "content/textures/ui/LoadingBKG.png", "content/textures/Cursors/KeyboardMouse/ArrowCursor.png", "content/textures/Cursors/KeyboardMouse/ArrowFarCursor.png", "content/textures/MouseLockedCursor.png", "content/sounds/ouch.ogg", "PlatformContent/pc/textures/studs.dds", "content/sounds/action_jump.mp3", "content/sounds/action_falling.ogg"];
        var plain = Dds.Make([.. Enumerable.Range(0, 16 * 16 * 4).Select(i => (byte)(i * 7))], 16);
        foreach (var path in changed) Old(path, path.EndsWith(".dds") ? plain : [1]); Old("content/fonts/families/Test.json", """{"name":"Test","faces":[{"name":"Regular","assetId":"rbxasset://fonts/Test.ttf"}]}"""u8.ToArray()); Old("content/other.txt", [1]);
        var mods = new Mods { Sky = "Milky Way", Font = "Lilita One", Cursor = "Violet Arrow", Sound = "Soft Pop", Fps = true, Quality = 1, ShiftLock = new(), Sounds = new() { ["action_jump.mp3"] = "Soft Pop", ["action_falling.ogg"] = Mods.Own } }; mods.Loading.Style = "Gradient";
        var builder = new ModBuilder(Directory.CreateDirectory(Path.Combine(data, "mods")).FullName); var mine = Path.Combine(data, "mine.mp3"); File.WriteAllBytes(mine, [.. "ID3"u8, 4, 5]); builder.KeepMove("action_falling.ogg", mine);
        builder.Change(copy, mods, [("content/other.txt", [2]), ("RobloxPlayerBeta.exe", [2])]);
        var same = changed.Where(p => File.ReadAllBytes(At(p)).AsSpan().SequenceEqual(p.EndsWith(".dds") ? plain : [1])).ToArray(); Check(same.Length == 0, "every kind of mod changes its files: " + string.Join(", ", same));
        Check(sky.All(p => Dds.Is(File.ReadAllBytes(At(p)))) && sky.Select(p => Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(File.ReadAllBytes(At(p))))).Distinct().Count() == 6, "the sky has six different sides");
        using (var cursor = new Bitmap(At(changed[7]))) Check(cursor.Size == new Size(64, 64) && cursor.GetPixel(34, 36).A > 100 && cursor.GetPixel(28, 26).A < 100, "the arrow's tip is in the middle, where Roblox clicks");
        Check(File.ReadAllText(At("content/fonts/families/Test.json")).Contains("NovaCustomFont") && File.Exists(At("content/fonts/NovaCustomFont.ttf")), "the font is used");
        Check(File.ReadAllText(At("ClientSettings/ClientAppSettings.json")).Contains("DFIntTextureQualityOverride"), "the graphics settings are written"); Check(!File.Exists(At("RobloxPlayerBeta.exe")), "a mod can't add a program");
    }
    static async Task Game(MainWindow nova, string data, string logs) {
        // A window that calls itself Roblox.
        var folder = AppContext.BaseDirectory; File.Copy(Path.Combine(folder, "AppTests.exe"), Path.Combine(folder, "RobloxPlayerBeta.exe"), true);
        using var game = Process.Start(new ProcessStartInfo(Path.Combine(folder, "RobloxPlayerBeta.exe"), ["roblox", data]))!;
        try {
            await Until(() => { game.Refresh(); return game.MainWindowHandle != 0; }); var roblox = game.MainWindowHandle;
            async Task Front() { for (var i = 0; i < 20 && Native.GetForegroundWindow() != roblox; i++) { Native.Press('W', false); Native.SetForegroundWindow(roblox); await Task.Delay(100); } }
            await Front(); Check(Native.GetForegroundWindow() == roblox, "the pretend Roblox is in front");
            // The animation for a Roblox that was just opened. Clicks go through it, and it goes away by itself.
            Check(await Until(() => nova.Opening.Playing && nova.Opening.Visible) && nova.Opening.Bounds == Native.Client(roblox) && !nova.Hud.Visible, $"the opening animation covers Roblox: {nova.Opening.Bounds}"); await Task.Delay(2200);
            if (nova.Opening.Playing) { using var shot = Shot("game-opening"); var seen = Native.Client(roblox); var colors = new HashSet<int>(); for (var x = seen.Left; x < seen.Right; x += 9) for (var y = seen.Top; y < seen.Bottom; y += 9) colors.Add(shot.GetPixel(x, y).ToArgb()); Check(colors.Count > 300, $"it draws something: {colors.Count} colors"); SetCursorPos(seen.X + 300, seen.Y + 300); mouse_event(2, 0, 0, 0, 0); mouse_event(4, 0, 0, 0, 0); Check(await Until(() => Told(data).Contains("click"), 3), "clicks go through it"); }
            Check(await Until(() => !nova.Opening.Playing && !nova.Opening.Visible, 10) && Native.GetForegroundWindow() == roblox, "it goes away by itself, and the game keeps the keyboard");
            Check(await Until(() => nova.Hud.Visible), "the HUD shows on Roblox");
            var client = Native.Client(roblox); Check(nova.Hud.Bounds == HudWindow.Place(client, nova.Nova.State.Hud, Native.GetDpiForWindow(roblox) / 96f), "the HUD is in its corner");
            await Task.Delay(1500); var middle = new Rectangle(client.X + client.Width / 2 - 100, client.Y + client.Height / 2 - 60, 200, 120); using var plain = Shot("game-plain"); var before = Average(plain, middle);

            // Joining a game, the way Roblox writes it down. Its name comes from Roblox, or it waits when Roblox doesn't answer GitHub's PCs.
            RobloxPlace? real = null; try { real = await Web.FindPlace("920587237"); } catch (NovaException) { }
            File.AppendAllText(Path.Combine(logs, "0.1_Player_TEST_last.log"), $"{DateTime.UtcNow:yyyy-MM-ddTHH:mm:ss.fff}Z,1.5,abc,6 [FLog::Output] ! Joining game 'b529252d-3b78-4fea-9e82-907d6a97b2f9' place 920587237 at 10.0.0.1\n");
            Check(real == null || await Until(() => nova.Nova.Playing?.Place == real, 20) && nova.Nova.State.Games.Single(g => g.Place == real.Root).Played != null && nova.Nova.State.LastServer?.Server.StartsWith("b529252d") == true, $"Nova sees which game you join: {real}, {nova.Nova.Playing}");

            // The pretend check. Windows' text reader may be missing on GitHub's PCs, so this says when it is.
            if (!nova.Verify.CanRead) Check(nova.Nova.State.Verify.Name == "", "SKIPPED Fake Verify: this Windows has no text reader");
            else {
                await Ask("verify", new { on = true, name = "PretendPlayer" }); var ends = client.X + PretendRoblox.NameAt.X + PretendRoblox.NameWide;
                Check(await Until(() => nova.Verify.Shown.Length == 1, 12) && Math.Abs(nova.Verify.Shown[0].X - ends) < 14 && Math.Abs(nova.Verify.Shown[0].Y + nova.Verify.Shown[0].Height / 2 - client.Y - PretendRoblox.NameAt.Y - 12) < 9, $"the check is right after your name, and not after another: {string.Join(", ", nova.Verify.Shown)}, the name ends at {ends}"); await Task.Delay(300); using (Shot("game-verify")) { }
                await Ask("verify", new { on = true, name = "PretendPlayer", shownName = "King" });
                Check(await Until(() => nova.Verify.Covers.Length == 1 && nova.Verify.Shown.Length == 1, 12) && nova.Verify.Covers[0].Contains(client.X + PretendRoblox.NameAt.X + 20, client.Y + PretendRoblox.NameAt.Y + 12) && nova.Verify.Covers[0].Right >= ends - 4 && nova.Verify.Shown[0].X < ends, $"a pretend name covers yours, and the check follows it: {string.Join(", ", nova.Verify.Covers)}"); await Task.Delay(300); using (Shot("game-pretend-name")) { }
                await Ask("verify", new { on = false, shownName = "" }); Check(await Until(() => nova.Verify.Shown.Length == 0 && nova.Verify.Covers.Length == 0, 5), "it goes away");
            }

            // The Extras page: numbers and keys, a screenshot, music and zoom.
            nova.Stats.Software = true; await Ask("extras", new { stats = true, fps = true, clicks = true, keys = true, corner = "bottomLeft" }); await Front(); await Task.Delay(1500); Native.Press('W', true); await Task.Delay(200); mouse_event(2, 0, 0, 0, 0); mouse_event(4, 0, 0, 0, 0);
            Check(await Until(() => nova.Stats.Lines.Any(l => l.EndsWith(" FPS") && l != "0 FPS") && nova.Stats.Lines.Contains("1 clicks/s"), 8) && nova.Stats.Visible && client.Contains(nova.Stats.Bounds), $"the numbers show on the game: {string.Join(", ", nova.Stats.Lines)}, {nova.Stats.Bounds}"); using (Shot("game-stats")) { } Native.Press('W', false);
            SetCursorPos(nova.Stats.Bounds.X + 20, nova.Stats.Bounds.Y + 20); var heard = Told(data).Split("click").Length; mouse_event(2, 0, 0, 0, 0); mouse_event(4, 0, 0, 0, 0); Check(await Until(() => Told(data).Split("click").Length > heard, 5), "clicks go through the numbers");
            await Ask("extras", new { stats = false, fps = false, clicks = false, keys = false }); Check(await Until(() => !nova.Stats.Visible, 5), "the numbers can be turned off");
            nova.Shots = Path.Combine(data, "shots"); await Ask("screenshot"); using (var taken = new Bitmap(Directory.GetFiles(nova.Shots, "*.png").Single())) Check(taken.Size == client.Size && Math.Abs(Average(taken, new(middle.X - client.X, middle.Y - client.Y, middle.Width, middle.Height)).G - before.G) < 25, $"a screenshot of the game: {taken.Size}");
            var song = Path.Combine(data, "song.wav"); Wave(song); nova.Music.Add([song]); await Ask("musicToggle"); await Task.Delay(700); Check(nova.Music.Playing && nova.Music.Title == "song" || nova.Music.Message.StartsWith("Nova can't play"), $"music plays, or says why not: {nova.Music.Playing} {nova.Music.Title} {nova.Music.Message}"); await Ask("musicClear"); Check(!nova.Music.Playing && nova.Music.Title == "", "an empty list stops it");
            await Ask("extras", new { zoom = 2 }); var here = nova.Nova.Playing; if (here is { } playing) {
                nova.Nova.Playing = (playing.Join, playing.Place with { Genre = "Shooter" }); nova.Zoom.Press(); Check(!nova.Zoom.On && nova.Zoom.Message.StartsWith("Zoom is off in"), "no zoom in a shooter"); nova.Nova.Playing = (playing.Join, playing.Place with { Genre = "Town" }); nova.Zoom.Press();
                Check(await Until(() => nova.Shaders.Current is { Zoom: 2, Frames: > 3 }, 20), $"zoom is drawn: {nova.Zoom.Message} {nova.Shaders.Message}"); await Task.Delay(300); using (Shot("game-zoom")) { } Check(Native.GetForegroundWindow() == roblox, "the game keeps the keyboard");
                if (nova.Zoom.On) nova.Zoom.Press(); Check(await Until(() => nova.Shaders.Current == null, 5), "and goes back");
            } else { nova.Zoom.Press(); Check(!nova.Zoom.On && nova.Zoom.Message == "Zoom works once you're in a game.", "zoom needs a game"); }
            await Ask("extras", new { zoom = 0 }); await Front();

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

            // The chat is a button beside the HUD. A click opens it right there, a drag moves it, and it keeps its place.
            async Task Mouse(Point at, Point by = default) { SetCursorPos(at.X, at.Y); await Task.Delay(200); mouse_event(2, 0, 0, 0, 0); await Task.Delay(300); if (by != default) { SetCursorPos(at.X + by.X, at.Y + by.Y); await Task.Delay(300); } mouse_event(4, 0, 0, 0, 0); await Task.Delay(300); }
            var scale = Native.GetDpiForWindow(roblox) / 96f; var gap = (int)(8 * scale); Rectangle spot = nova.Chat.Bounds, near = nova.Hud.Bounds;
            Check(nova.Chat.Visible && spot.Size == new Size((int)(42 * scale), (int)(42 * scale)) && (spot.Right + gap == near.Left || near.Right + gap == spot.Left) && spot.Top == near.Top, $"the chat button is beside the HUD: {spot}, {near}");
            Check(nova.Chat.Region is { } round && !round.IsVisible(2, 2) && round.IsVisible(spot.Width / 2, 2), "the button is round");
            await Mouse(new(spot.X + spot.Width / 2, spot.Y + spot.Height / 2));
            Check(await Until(() => nova.Nova.State.Chat.Open && nova.Chat.Height > 300, 5) && client.Contains(nova.Chat.Bounds) && !nova.Chat.Bounds.IntersectsWith(nova.Hud.Bounds), $"a click opens the chat there: {nova.Chat.Bounds}"); await Task.Delay(3000); using (Shot("game-chat-open")) { }
            Check(await nova.Chat.View!.CoreWebView2.ExecuteScriptAsync("document.querySelector(':focus-visible')?.className??'none'") == "\"none\"", "no keyboard ring after a click");
            var was = nova.Chat.Location; await Mouse(new(was.X + 60, was.Y + 18), new(-90, 20)); var now2 = nova.Chat.Location;
            Check(Math.Abs(now2.X - was.X + 90) < 3 && Math.Abs(now2.Y - was.Y - 20) < 3 && nova.Nova.State.Chat is { X: not null, Open: true }, $"a drag moves the chat and it stays open: {was} became {now2}");
            await Mouse(new(now2.X + 60, now2.Y + 18)); Check(await Until(() => !nova.Nova.State.Chat.Open && nova.Chat.Height < 100, 5) && nova.Chat.Visible, "a click on its bar makes it a button again");
            await Ask("chat", new { reset = true }); Check(await Until(() => nova.Chat.Bounds == spot, 5), "it goes back beside the HUD");

            await Ask("crosshair", new { enabled = true, shape = "Square", color = "#FF0000", size = 40, thickness = 8 }); await Front();
            Check(await Until(() => nova.Cross.Visible, 5), "the crosshair shows in a game"); await Task.Delay(700);
            using (var shot = Shot("game-crosshair")) { var red = 0; for (var x = -32; x < 32; x++) for (var y = -32; y < 32; y++) { var c = shot.GetPixel(client.X + client.Width / 2 + x, client.Y + client.Height / 2 + y); if (c.R > 200 && c.G < 60 && c.B < 60) red++; } Check(red > 100, $"it is in the middle: {red} red points"); }
            var clicks = Told(data).Split("click").Length; await Mouse(new(client.X + client.Width / 2, client.Y + client.Height / 2)); Check(Told(data).Split("click").Length > clicks, "clicks go through the crosshair");
            await Ask("crosshair", new { enabled = false }); Check(await Until(() => !nova.Cross.Visible, 5), "the crosshair can be turned off");
            await Front();

            // A streamer's HUD was missing: a game that goes fullscreen puts itself on top of everything, and the HUD stayed under it.
            File.WriteAllText(Path.Combine(data, "size.txt"), "full"); var screen = Screen.PrimaryScreen!.Bounds;
            Check(await Until(() => Native.Client(roblox) == screen, 5), $"the pretend Roblox is fullscreen and on top: {Native.Client(roblox)}"); await Front();
            bool OnTop(Form form) => form.Visible && GetAncestor(WindowFromPoint(new(form.Left + form.Width / 2, form.Top + form.Height / 2)), 2) == form.Handle;
            Check(await Until(() => OnTop(nova.Hud) && OnTop(nova.Chat), 5), $"the HUD and the chat button stay on top of a fullscreen Roblox: {nova.Hud.Bounds}, {nova.Chat.Bounds}"); await Task.Delay(300); using (Shot("game-fullscreen")) { }
            File.WriteAllText(Path.Combine(data, "size.txt"), "normal"); await Until(() => Native.Client(roblox) == client, 5); await Front();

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
            Check(await Until(() => !nova.Hud.Visible && !nova.Chat.Visible && nova.Shaders.Current == null, 5), "the HUD, the chat and the look go away with it");
        } finally { if (!game.HasExited) game.Kill(); }
        // Some launchers give Roblox's program another name.
        game.WaitForExit(5000); await Ask("opening", new { style = "Off" }); File.Copy(Path.Combine(folder, "AppTests.exe"), Path.Combine(folder, "eurotrucks2.exe"), true);
        using var other = Process.Start(new ProcessStartInfo(Path.Combine(folder, "eurotrucks2.exe"), ["roblox", data]))!;
        try {
            await Until(() => { other.Refresh(); return other.MainWindowHandle != 0; }); async Task Front() { for (var i = 0; i < 20 && Native.GetForegroundWindow() != other.MainWindowHandle; i++) { Native.Press('W', false); Native.SetForegroundWindow(other.MainWindowHandle); await Task.Delay(100); } }
            await Front(); Check(await Until(() => nova.Hud.Visible, 8), "the HUD finds a Roblox with another program name");
            // Windows' web view can crash or be closed. The HUD has to come back.
            using (var web = Process.GetProcessById((int)nova.Hud.View!.CoreWebView2.BrowserProcessId)) web.Kill(); await Task.Delay(1500); await Front();
            async Task<string> Words() { try { return await nova.Hud.View!.CoreWebView2.ExecuteScriptAsync("document.querySelector('.bar')?.innerText||''").WaitAsync(TimeSpan.FromSeconds(2)); } catch (Exception) { return ""; } }
            var words = ""; for (var i = 0; i < 40 && !words.Contains("Nova HUD"); i++) { words = await Words(); await Task.Delay(300); } Check(words.Contains("Nova HUD") && nova.Hud.Visible, "the HUD comes back after the web view crashed: " + words);
        } finally { if (!other.HasExited) other.Kill(); }
        async Task Ask(string action, object? extra = null) { var m = System.Text.Json.JsonSerializer.SerializeToNode(extra ?? new { })!.AsObject(); m["action"] = action; await nova.Nova.Handle(m); }
    }
    /// A second of silence.
    static void Wave(string file) { using var w = new BinaryWriter(File.Create(file)); w.Write("RIFF"u8); w.Write(36 + 16000); w.Write("WAVEfmt "u8); w.Write(16); w.Write((short)1); w.Write((short)1); w.Write(8000); w.Write(16000); w.Write((short)2); w.Write((short)16); w.Write("data"u8); w.Write(16000); w.Write(new byte[16000]); }
    static string Told(string data) { try { using var s = new StreamReader(new FileStream(Path.Combine(data, "heard.txt"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite)); return s.ReadToEnd().ReplaceLineEndings("\n"); } catch (FileNotFoundException) { return ""; } }
    sealed class CoreFrame(Microsoft.Web.WebView2.Core.CoreWebView2Frame frame) { public async Task<string> Js(string code) => JsonNode.Parse(await frame.ExecuteScriptAsync(code).WaitAsync(TimeSpan.FromSeconds(10)))?.ToString() ?? ""; }
}

/// Stands in for Roblox: a moving world, or a home page when its log says so. Writes down the keys and clicks it gets.
sealed class PretendRoblox : Form {
    public static readonly Point NameAt = new(640, 60); public static int NameWide { get { using var f = new Font("Segoe UI", 12, FontStyle.Bold); return TextRenderer.MeasureText("PretendPlayer", f, Size.Empty, TextFormatFlags.NoPadding).Width; } }
    readonly StreamWriter heard; readonly string folder; int step; bool home;
    public PretendRoblox(string folder) {
        this.folder = folder; heard = new(new FileStream(Path.Combine(folder, "heard.txt"), FileMode.Create, FileAccess.Write, FileShare.ReadWrite)) { AutoFlush = true };
        Text = "Roblox"; ClientSize = new(900, 560); StartPosition = FormStartPosition.CenterScreen; DoubleBuffered = true;
        KeyDown += (_, e) => heard.WriteLine("+" + e.KeyCode); KeyUp += (_, e) => heard.WriteLine("-" + e.KeyCode); MouseDown += (_, _) => heard.WriteLine("click");
        var timer = new System.Windows.Forms.Timer { Interval = 16 }; timer.Tick += (_, _) => { step++; if (step % 20 == 0) { home = new RobloxStage(Path.Combine(folder, "logs")).Read() == "LuaApp"; Fit(); } Invalidate(); }; timer.Start();
    }
    /// Goes fullscreen and back when the test asks for it, the way Windows does that for games: without borders and on top of other windows.
    void Fit() {
        var file = Path.Combine(folder, "size.txt"); var full = File.Exists(file) && File.ReadAllText(file) == "full"; if (full == TopMost) return;
        if (full) { before = Bounds; FormBorderStyle = FormBorderStyle.None; Bounds = Screen.PrimaryScreen!.Bounds; } else { FormBorderStyle = FormBorderStyle.Sizable; Bounds = before; }
        TopMost = full;
    }
    Rectangle before;
    protected override void OnPaint(PaintEventArgs e) {
        var g = e.Graphics; void Box(int x, int y, int w, int h, int r, int gr, int b) { using var brush = new SolidBrush(Color.FromArgb(r, gr, b)); g.FillRectangle(brush, x, y, w, h); }
        if (home) {
            g.Clear(Color.FromArgb(65, 10, 6)); Box(0, 0, 40, ClientSize.Height, 49, 4, 2); Box(80, 60, 240, 150, 87, 36, 32); for (var x = 0; x < 12; x++) for (var y = 0; y < 8; y++) Box(380 + x * 20, 60 + y * 20, 20, 20, 120 + x * 10, 60 + y * 20, 200 - x * 9);
            using var font = new Font("Segoe UI", 18, FontStyle.Bold); g.DrawString("Recommended For You", font, Brushes.White, 80, 250); return;
        }
        for (var x = 0; x < 70; x++) for (var y = 0; y < 15; y++) { var shade = 60 + (x * 37 + y * 91) % 130; Box(x * 40 - step * 4 % 1600, y * 40, 40, 40, 90 + shade / 2, 200 - shade, 90); }
        Box(620, 50, 250, 90, 25, 27, 32); using (var list = new Font("Segoe UI", 12, FontStyle.Bold)) { TextRenderer.DrawText(g, "PretendPlayer", list, NameAt, Color.White, TextFormatFlags.NoPadding); TextRenderer.DrawText(g, "PretendPlayer2", list, new Point(NameAt.X, NameAt.Y + 34), Color.White, TextFormatFlags.NoPadding); }
        using var menu = new Font("Segoe UI", 22, FontStyle.Bold); g.DrawString("Shop   Pets   Trade", menu, Brushes.White, 30, ClientSize.Height - 70);
    }
}
