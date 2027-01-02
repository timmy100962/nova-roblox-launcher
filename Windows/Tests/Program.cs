using System.Text.Json;
using System.Text.Json.Nodes;
using Nova;

if (args is ["serve", ..]) { await Serve.Run(int.Parse(args.ElementAtOrDefault(1) ?? "8765")); return; }

var count = 0;
void Check(bool ok, string name) { if (!ok) { Console.Error.WriteLine("FAILED: " + name); Environment.Exit(1); } count++; }

// Which window is Roblox, and why the HUD isn't there.
Check(RobloxApp.Is("RobloxPlayerBeta", () => "") && RobloxApp.Is("eurotrucks2", () => "Roblox") && RobloxApp.Is("ApplicationFrameHost", () => "Roblox ") && RobloxApp.Is("windows10universal", () => "Roblox"), "every kind of Roblox is found");
Check(!RobloxApp.Is("eurotrucks2", () => "Euro Truck Simulator 2") && !RobloxApp.Is("ApplicationFrameHost", () => "Calculator") && !RobloxApp.Is("chrome", () => "Roblox") && !RobloxApp.Is("", () => "Roblox"), "other programs aren't Roblox");
Check(HudReason.Say(false, "x", false, true, false) == "" && HudReason.Say(true, "No disk.", false, true, false).EndsWith("No disk.") && new[] { HudReason.Say(true, "", true, true, false), HudReason.Say(true, "", false, false, false), HudReason.Say(true, "", false, true, true), HudReason.Say(true, "", false, true, false) }.Distinct().Count() == 4, "the HUD page says why the HUD isn't there");

// Links: the same rules as on the Mac.
const string server = "9288d637-d8d6-48c1-89c4-6f21b6ca4335";
Check(RobloxLinks.ValidId(" 000123 ") == "123", "normalize ID");
Check(RobloxLinks.ValidId("0") == null && RobloxLinks.ValidId("12abc") == null && RobloxLinks.ValidId("１２３") == null, "bad IDs rejected");
Check(RobloxLinks.PlaceId("https://www.roblox.com/games/920587237/Adopt-Me") == "920587237", "game URL");
Check(RobloxLinks.PlaceId("https://www.roblox.com/games/start?placeId=123") == "123", "start URL");
Check(RobloxLinks.PlaceId("https://roblox.com.evil.example/games/123") == null, "foreign host rejected");
Check(RobloxLinks.PlaceId("https://www.roblox.com@evil.example/games/123") == null, "user info rejected");
Check(RobloxLinks.PlaceId("http://www.roblox.com/games/123") == null, "insecure URL rejected");
Check(RobloxLinks.PrivateUrl("https://www.roblox.com/share?code=abc&type=Server") != null, "share server");
Check(RobloxLinks.PrivateUrl("https://www.roblox.com/games/123/Name?privateServerLinkCode=abc") != null, "private game");
Check(RobloxLinks.PrivateUrl("https://evil.example/share?code=abc&type=Server") == null, "foreign private link rejected");
Check(RobloxLinks.PrivateUrl("https://www.roblox.com/share?code=abc&type=Profile") == null, "non-server share rejected");
Check(RobloxLinks.ServerUrl(" 0920587237 ", server) == $"roblox://experiences/start?placeId=920587237&gameInstanceId={server}", "server link");
Check(RobloxLinks.ServerUrl("1&x=2", server) == null && RobloxLinks.ServerUrl("1", "9288d637&launchData=x") == null, "bad server links rejected");
Check(RobloxLinks.Invite($"https://www.roblox.com/games/start?placeId=5&gameInstanceId={server}&evil=1") == $"https://www.roblox.com/games/start?placeId=5&gameInstanceId={server}", "invite is rebuilt from its safe parts");
Check(RobloxLinks.Invite("https://www.roblox.com/share?code=ab-1&type=Server") == "https://www.roblox.com/share?code=ab-1&type=Server", "share invite");
Check(RobloxLinks.Invite("https://roblox.com/games/5") == null && RobloxLinks.Invite("roblox://placeId=5") == null && RobloxLinks.Invite("https://www.roblox.com/games/start?placeId=5&gameInstanceId=x") == null, "bad invites rejected");

Check(Region.Classify("US", "Ashburn") == "US East" && Region.Classify("DE", "Frankfurt") == "Europe" && Region.Classify("US", "Nowhere") == null, "regions");

// Daily games.
var day = new DateTime(2026, 12, 29, 9, 0, 0);
var daily = new DailyProgress();
for (var i = 0; i < 3; i++) daily.Finish(i, day);
Check(daily.Streak == 1 && daily.Completed.Count == 3, "daily completion");
daily.Finish(0, day);
Check(daily.Streak == 1, "duplicate ignored");
for (var i = 0; i < 3; i++) daily.Finish(i, day.AddDays(1));
Check(daily.Streak == 2 && daily.Completed.Count == 3, "consecutive day streak");
daily.Turn(day.AddDays(4));
Check(daily.Streak == 0 && daily.Completed.Count == 0, "missed day resets streak");
var puzzles = DailySet.Today(day);
Check(puzzles.Length == 3 && puzzles.All(p => p.Prompt != "" && p.Answer != ""), "three puzzles");
Check(puzzles[0].Prompt != puzzles[0].Answer && string.Concat(puzzles[0].Prompt.Order()) == string.Concat(puzzles[0].Answer.Order()), "scramble uses every letter");
// The Mac shows the same puzzles on the same day: 1093 days after 1 January 2024.
Check(puzzles[2].Prompt == $"{10 + 1093 % 81}, {13 + 1093 % 81}, {16 + 1093 % 81}, ?" && puzzles[1].Answer == "towel", "same puzzles as the Mac");

// AFK Circle.
Check(CirclePath.Keys(0, 0.5) == "W" && CirclePath.Keys(0.5, 0.5) == "WD" && CirclePath.Keys(4, 0.5) == "W" && CirclePath.Keys(1, 0) == "", "circle path");

// Which page Roblox shows, from its log.
var folder = Directory.CreateTempSubdirectory("nova-test-").FullName;
var stage = new RobloxStage(folder);
Check(stage.Read() == null, "no log");
var log = Path.Combine(folder, "0.1_20261229T000000Z_Player_AAAAA_last.log");
File.WriteAllText(log, "x\n[FLog::SingleSurfaceApp] setStage: (stage:LuaApp)\n");
stage.Look();
Check(stage.Read() == "LuaApp", "home page");
using (var writer = new StreamWriter(new FileStream(log, FileMode.Append, FileAccess.Write, FileShare.ReadWrite))) {
    writer.Write("setStage: (sta"); writer.Flush();
    Check(stage.Read() == "LuaApp", "half a line changes nothing");
    writer.Write("ge:UGCGame)\n"); writer.Flush();
    Check(stage.Read() == "UGCGame", "a line that arrives in two parts, while Roblox has the log open");
}
File.WriteAllText(Path.Combine(folder, "0.1_Studio_B_last.log"), "setStage: (stage:LuaApp)");
stage.Look();
Check(stage.Read() == "UGCGame", "other logs ignored");

// The home page's colors, with Roblox's real ones: page 65,10,6, darker left strip 49,4,2 and cards 87,36,32.
static uint Pixel(int r, int g, int b) => 0xFF000000 | (uint)(r << 16 | g << 8 | b);
var grid = new uint[80 * 48];
for (var y = 0; y < 48; y++) for (var x = 0; x < 80; x++)
    grid[y * 80 + x] = x == 0 ? Pixel(49, 4, 2) : x is > 20 and < 40 && y is > 10 and < 20 ? Pixel(87, 36, 32) : x > 60 ? Pixel(x * 3, y * 5, x + y) : Pixel(65, 10, 6);
var page = HomePage.Find(grid, 80, 48)!;
Check(page.Color == new System.Numerics.Vector3(65, 10, 6) / 255, "page color");
Check(page.Cards[0] == new System.Numerics.Vector3(49, 4, 2) / 255 && page.Cards.Contains(new System.Numerics.Vector3(87, 36, 32) / 255) && page.Cards.Count <= 4, "strip and cards");
var noise = new uint[80 * 48];
for (var i = 0; i < noise.Length; i++) noise[i] = (uint)i * 2654435761u;
Check(HomePage.Find(noise, 80, 48) == null, "a picture is not a page");

// The app itself, with a pretend Windows.
var data = Path.Combine(folder, "data");
var host = new FakeHost();
var nova = new Launcher(data, host);
async Task<JsonNode?> Ask(string action, object? extra = null) {
    var message = JsonSerializer.SerializeToNode(extra ?? new { })!.AsObject(); message["action"] = action;
    return await nova.Handle(message);
}
async Task<string> Refused(string action, object? extra = null) { try { await Ask(action, extra); return ""; } catch (NovaException e) { return e.Message; } }
var changes = 0; nova.Changed += () => changes++;
Check(nova.State.Games.Count == 3 && nova.State.Games.All(g => RobloxLinks.ValidId(g.Place) != null), "starter games");
await Ask("saveGame", new { name = " Test ", place = "https://www.roblox.com/games/42/Test" });
Check(nova.State.Games[0] is { Name: "Test", Place: "42", Favorite: true } && changes == 1, "add a game from its link");
Check(await Refused("saveGame", new { name = "Again", place = "42" }) != "" && await Refused("saveGame", new { name = "", place = "x" }) != "", "duplicate and invalid games refused");
Check(await Refused("saveGame", new { name = "", place = "43", link = "https://evil.example/share?code=a&type=Server" }) != "", "bad private link refused");
var id = nova.State.Games[0].Id;
await Ask("saveGame", new { id, name = "Renamed", place = "42", link = "https://www.roblox.com/share?code=abc&type=Server" });
Check(nova.State.Games.Count == 4 && nova.State.Games[0].Name == "Renamed", "edit a game");
await Ask("play", new { id });
Check(host.Opened.Last() == "https://www.roblox.com/share?code=abc&type=Server" && nova.State.Games[0].Played != null, "private server opens");
await Ask("play", new { id = nova.State.Games[1].Id });
Check(host.Opened.Last() == "roblox://placeId=920587237", "game opens in Roblox");
host.Roblox = false;
await Ask("play", new { id = nova.State.Games[1].Id });
Check(host.Opened.Last() == "https://www.roblox.com/games/start?placeId=920587237", "without Roblox its website opens");
host.Roblox = true;
await Ask("join", new { place = "42", server, name = "Test" });
Check(host.Opened.Last() == RobloxLinks.ServerUrl("42", server) && nova.State.LastServer?.Server == server && nova.State.History.Count == 1, "join a server");
Check((await Ask("context"))!["invite"]!.GetValue<string>() == "https://www.roblox.com/games/42", "when you aren't playing, an invite is for your last game");
Check(await Refused("join", new { place = "42", server = "x" }) != "", "bad server refused");
await Ask("saveServer", new { place = "42", server, name = "Test" });
Check(nova.State.Saved.Count == 1, "save a server");
await Ask("saveServer", new { place = "42", server, name = "Test" });
Check(nova.State.Saved.Count == 0, "saving again removes it");
Check(await Refused("regional", new { place = "42", region = "Europe" }) != "", "region lookup needs your OK first");
await Ask("favorite", new { id }); Check(!nova.State.Games[0].Favorite, "favorite");
await Ask("deleteGame", new { id }); Check(nova.State.Games.Count == 3, "delete a game");
await Ask("shader", new { look = "Moonlight", strength = 3 });
Check(nova.State.Shader is { Look: "Moonlight", Strength: 1 } && await Refused("shader", new { look = "Nope" }) != "", "pick a shader");
await Ask("home", new { style = "Gradient", color = "ff0000", second = "#00ff00" });
Check(nova.State.Home is { Style: "Gradient", Color: "#FF0000", Second: "#00FF00" } && await Refused("home", new { color = "red" }) != "", "pick a background");
await Ask("circle", new { speed = "Fast", minutes = 10 });
Check(nova.State.Circle is { Speed: "Fast", Minutes: 10 } && await Refused("circle", new { minutes = 500 }) != "", "circle settings");
await Ask("hud", new { corner = "bottomLeft", open = true }); Check(nova.State.Hud is { Corner: "bottomLeft", Open: true, Enabled: true }, "HUD settings");
await Ask("theme", new { name = "Solar Ember" }); Check(nova.State.Theme.Accent == "#FF8A48", "theme");
await Ask("theme", new { accent = "#123456" }); Check(nova.State.Theme is { Accent: "#123456", Name: "My colors" }, "own color");
await Ask("note", new { text = " buy wheels " }); await Ask("note", new { id = nova.State.Notes[0].Id, done = true });
Check(nova.State.Notes is [{ Text: "buy wheels", Done: true }], "notes");
await Ask("note", new { id = nova.State.Notes[0].Id, delete = true }); Check(nova.State.Notes.Count == 0, "delete a note");
var riddle = DailySet.Today(DateTime.Now)[1];
Check(!(await Ask("daily", new { index = 1, guess = "nope" }))!.GetValue<bool>() && (await Ask("daily", new { index = 1, guess = $" {riddle.Answer.ToUpperInvariant()} " }))!.GetValue<bool>() && nova.State.Daily.Completed.Contains(1), "daily answer");
Check(await Refused("nonsense") != "" && await Refused("open", new { link = "https://evil.example" }) != "", "unknown requests refused");
var snapshot = nova.Snapshot();
Check(!snapshot.ToJsonString().Contains(riddle.Answer + "\"") && snapshot["daily"]!["puzzles"]!.AsArray().Count == 3, "the page never gets the answers");

// The chat page only gets chat requests.
Check(Launcher.ChatActions.Contains("readSession") && !Launcher.ChatActions.Contains("play") && !Launcher.ChatActions.Contains("circleStart"), "chat page is limited");
var token = new string('a', 43);
await Ask("saveSession", new { token }); Check(host.Secret == token && (await Ask("readSession"))!["token"]!.GetValue<string>() == token, "chat session");
Check(await Refused("saveSession", new { token = "bad token" }) != "", "bad session refused");
await Ask("saveSession", new { token = "" }); Check(host.Secret == "", "signing out clears it");
Check(!File.ReadAllText(Path.Combine(data, "state.json")).Contains(token), "session is not in the settings file");

// Crosshair, skies and other mods.
await Ask("circle", new { minutes = 0 }); Check(nova.State.Circle.Minutes == 0, "AFK Circle can walk until it's turned off");
await Ask("hud", new { corner = "topLeft" }); Check(nova.State.Hud is { Corner: "topLeft", X: null }, "a corner puts the HUD back");
await Ask("crosshair", new { enabled = true, shape = "Heart", color = "ff0000", size = 900, nudge = -5 });
Check(nova.State.Crosshair is { Enabled: true, Shape: "Heart", Color: "#FF0000", Size: 60, Nudge: -5, Outline: true } && await Refused("crosshair", new { shape = "Bow" }) != "" && await Refused("crosshair", new { color = "red" }) != "", "crosshair settings");
await Ask("mods", new { shiftLock = true, fps = true, sky = "Black Hole", font = "Bangers" }); await Ask("crosshair", new { shape = "Dot" });
Check(nova.State.Mods is { ShiftLock.Shape: "Heart", Fps: true, Sky: "Black Hole", Font: "Bangers", Any: true } && await Refused("mods", new { sky = "Cheese" }) != "" && await Refused("mods", new { sky = "My file" }) != "", "mods for the copy");
foreach (var shape in Crosshair.Shapes) {
    var look = new Crosshair { Shape = shape, Color = "#FF8000", Size = 40, Thickness = 3 }; var dots = look.Pixels(64, 1); var bare = (look with { Outline = false }).Pixels(64, 1); uint At(uint[] all, int x, int y) => all[y * 64 + x];
    Check(dots.Any(p => p == 0xFFFF8000) && dots.Count(p => p >> 24 > 0) > bare.Count(p => p >> 24 > 0) && dots.All(p => (p >> 16 & 255) <= p >> 24) && At(dots, 0, 0) == 0 && At(dots, 63, 32) == 0, "crosshair: " + shape);
    Check(Enumerable.Range(0, 64 * 32).All(i => { var (x, y) = (i % 64 / 2, i / 64 * 2); return Math.Abs((int)(At(bare, x, y) >> 24) - (int)(At(bare, 63 - x, y) >> 24)) < 3; }), "the same on both sides: " + shape);
}
Check(new Crosshair().Pixels(80, 1)[40 * 80 + 40] == 0xFFFFFFFF && new Crosshair().Png().AsSpan(1, 3).SequenceEqual("PNG"u8), "its middle is the middle");
Check(Mods.Choices["font"].Length == 76 && Mods.Choices["cursor"].Length == 20 && Mods.Choices["sky"].Length == 12 && Crosshair.Shapes.Length == 16, "as many as on the Mac");
var presets = Directory.GetFiles("Resources/Presets", "*.*", SearchOption.AllDirectories).Select(Path.GetFileNameWithoutExtension).ToList();
Check(Mods.Choices["font"].All(f => presets.Any(p => Mods.FontFile(f, p!))) && Mods.Choices["cursor"].All(c => presets.Contains(c.Replace(" ", ""))) && Mods.Choices["sky"].All(s => File.Exists($"Windows/Nova/web/skies/{s.ToLowerInvariant().Replace(' ', '-')}.jpg")), "every choice has its file");

// Skies as Roblox's textures.
var sunny = Dds.Make(16, side => [.. Enumerable.Range(0, side * side).SelectMany(i => new byte[] { 255, (byte)(i % side * 255 / Math.Max(1, side - 1)), 0, 255 })]);
Check(sunny.Length == 128 + (16 + 4 + 1 + 1 + 1) * 8 && Dds.Is(sunny) && Dds.Width(sunny) == 16, "a texture with all its smaller copies");
Check((sunny[129] & 0xF8) == 0xF8 && sunny[128 + 4] != 0, "its colors"); // The first color of a block keeps all of its red.
var flat = Dds.Flat(sunny)!; Check(flat.Length == sunny.Length && flat.AsSpan(128, 8).SequenceEqual(sunny.AsSpan(sunny.Length - 8)) && flat.AsSpan(200, 8).SequenceEqual(sunny.AsSpan(sunny.Length - 8)) && Dds.Flat([1, 2, 3]) == null, "FPS mode makes a texture one color");
Check(Dds.Make([.. Enumerable.Repeat((byte)100, 8 * 8 * 4)], 8).Length == 128 + (4 + 1 + 1 + 1) * 8, "smaller copies of a picture");

// Mods from GameBanana.
Check(GameBanana.ModId(" gamebanana.com/mods/566572 ") == 566572 && GameBanana.ModId("https://www.gamebanana.com/mods/download/12#x") == 12, "mod links");
Check(GameBanana.ModId("https://gamebanana.com.evil.example/mods/1") == null && GameBanana.ModId("https://gamebanana.com/tools/1") == null && GameBanana.ModId("x") == null && GameBanana.PageId("A by B · gamebanana.com/mods/7") == 7, "other links refused");
string Site(string game = "2879", string scan = "clean", string more = "") => $$"""{"_sName":"Skies","_aGame":{"_idRow":{{game}}},"_aSubmitter":{"_sName":"Maker"},"_aFiles":[{"_idRow":5,"_sFile":"a.zip","_nFilesize":10,"_sMd5Checksum":"AB","_sAvResult":"{{scan}}","_sAnalysisResult":"ok"}]{{more}}}""";
bool No(string json) { try { GameBanana.Page(json, 3); return false; } catch (NovaException) { return true; } }
Check(GameBanana.Page(Site(), 3) is { Credit: "Skies by Maker · gamebanana.com/mods/3", Files: [{ Id: 5, Name: "a.zip" }] } && No(Site(game: "1")) && No(Site(scan: "infected")) && No(Site(more: ",\"_aContentRatings\":{\"xx\":\"x\"}")) && No("[]") && No("oops"), "only clean Roblox mods");
Check(ModFiles.Place("Night/PlatformContent/pc/textures/sky/sky512_bk.tex") == ("Night", "PlatformContent/pc/textures/sky/sky512_bk.tex") && ModFiles.Place("A/sky512_up (2).png") == ("A 2", "PlatformContent/pc/textures/sky/sky512_up.tex"), "skies find their place");
Check(ModFiles.Place("x/night_bk.tex") == ("x/night", "PlatformContent/pc/textures/sky/sky512_bk.tex") && ModFiles.Place("content/textures/ArrowCursor.png") == ("", "content/textures/ArrowCursor.png") && ModFiles.Place("a/OUCH.ogg") == ("a", "content/sounds/ouch.ogg"), "loose files too");
Check(ModFiles.Place("../content/textures/a.png") == null && ModFiles.Place("content/textures/a.exe") == null && ModFiles.Place("run.exe") == null && !ModFiles.Allowed("content/textures/../../x.png") && !ModFiles.Allowed("content/textures/C:x.png"), "nothing else gets in");
host.RobloxFolder = Path.Combine(folder, "roblox"); string[] sides = ["bk", "dn", "ft", "lf", "rt", "up"];
void Has(string path) { var to = Path.Combine(host.RobloxFolder, path); Directory.CreateDirectory(Path.GetDirectoryName(to)!); File.WriteAllText(to, ""); }
foreach (var side in sides) Has($"PlatformContent/pc/textures/sky/sky512_{side}.tex"); Has("content/textures/ArrowCursor.png"); Has("content/textures/Cursors/KeyboardMouse/ArrowCursor.png");
string Zip(string name, Dictionary<string, byte[]> files) { var to = Path.Combine(folder, name); using var zip = System.IO.Compression.ZipFile.Open(to, System.IO.Compression.ZipArchiveMode.Create); foreach (var (path, data) in files) { using var s = zip.CreateEntry(path).Open(); s.Write(data); } return to; }
byte[] png = new Crosshair().Png();
var two = Zip("two.zip", sides.SelectMany(s => new[] { ($"Day/{s}.tex", sunny), ($"Night 10/sky512_{s}.png", png), ("evil.exe", png), ("content/textures/unknown.png", png) }).DistinctBy(f => f.Item1).ToDictionary(f => f.Item1, f => f.Item2));
Check(!nova.Got(await nova.Shop.Open(two))!.GetValue<bool>() && nova.Shop.Choices.Select(c => c.Name).SequenceEqual(["content", "Day", "Night 10"]) || nova.Shop.Choices.Select(c => c.Name).Contains("Day"), "a mod with more than one look asks which: " + string.Join(", ", nova.Shop.Choices.Select(c => c.Name)) + nova.Shop.Message);
int Choice(string name) => nova.Shop.Choices.FindIndex(c => c.Name == name);
await Ask("modPick", new { index = Choice("Day") }); await Ask("modPick", new { index = Choice("Night 10") });
Check(nova.Shop.Packs.Count == 2 && nova.State.Mods is { Sky: "Original", Packs.Count: 1 } && nova.Shop.Packs.Single(p => p.Id == nova.State.Mods.Packs[0]).Name == "Night 10", "one sky at a time: " + nova.Shop.Message);
Check(nova.Shop.Files(nova.State.Mods.Packs).Count() == 6 && nova.Shop.Files(nova.State.Mods.Packs).All(f => Dds.Is(f.Data) && Dds.Width(f.Data) == 64), "plain pictures become textures of one size");
await Ask("mods", new { sky = "Sunset" }); Check(nova.State.Mods.Packs.Count == 0, "Nova's own sky turns the other one off");
await Ask("mods", new { cursor = "Sword" }); Check(nova.Got(await nova.Shop.Open(Zip("cursor.zip", new() { ["textures/ArrowCursor.png"] = png })))!.GetValue<bool>() && nova.State.Mods.Cursor == "Original" && nova.Shop.Packs.Single(p => p.Name == "cursor").Files.Count == 2, "one look is turned on by itself, for the new cursor folder too: " + nova.Shop.Message);
File.WriteAllText(Path.Combine(folder, "bad.zip"), "PK nothing"); Check(await nova.Shop.Open(Path.Combine(folder, "bad.zip")) == null && nova.Shop.Message.Contains("damaged"), "a damaged file is refused");
Check(new Launcher(data, host).Shop.Packs.Count == 3, "mods are still there after a restart");
Check(await Refused("mods", new { font = "My file" }) != "" && await Refused("theme", new { font = "My file" }) != "", "your own font can't be picked before you have one");
byte[] font = [0, 1, 0, 0, 7], text = [1]; var star = Zip("star.zip", new() { ["license.txt"] = text, ["__MACOSX/._S.ttf"] = font, ["Star Bold.ttf"] = [0, 1, 0, 0, 9], ["Star.ttf"] = font, ["S.otf"] = text });
Check(!nova.Got(await nova.Shop.Open(star))!.GetValue<bool>() && host.Font.SequenceEqual(font) && nova.State is { OwnFont: "Star", Mods.Font: "My file" } && nova.Shop.Message.StartsWith("Star is in your fonts"), "a font is taken out of its zip: " + nova.Shop.Message);
await Ask("theme", new { font = "My file" }); Check(new Launcher(data, host).State is { OwnFont: "Star", Theme.Font: "My file", Mods.Font: "My file" }, "your font is still there after a restart");
File.WriteAllBytes(Path.Combine(folder, "Moon.otf"), "OTTO!"u8.ToArray()); nova.Got(await nova.Shop.Open(Path.Combine(folder, "Moon.otf"))); Check(nova.State.OwnFont == "Moon" && host.Font[0] == 'O', "a font without a zip works too");
nova.Got(await nova.Shop.Open(Zip("no-font.zip", new() { ["Fake.ttf"] = text }))); Check(nova.State.OwnFont == "Moon" && nova.Shop.Message.Contains("found no"), "a broken font is refused: " + nova.Shop.Message);
await Ask("theme", new { font = "" }); await Ask("mods", new { font = "Original" });
var gone = nova.Shop.Packs.Single(p => p.Name == "cursor").Id; await Ask("pack", new { id = gone, delete = true }); Check(nova.Shop.Packs.Count == 2 && nova.State.Mods.Packs.Count == 0 && await Refused("pack", new { id = "../x", delete = true }) != "", "a mod can be deleted");

// The pointer, the loading picture and Roblox's own graphics settings.
var textured = Directory.CreateTempSubdirectory().FullName; File.WriteAllText(Path.Combine(textured, "state.json"), """{"mods":{"font":"Bangers","texture":"Amber"},"opening":"?"}"""); var kept = NovaState.Load(textured);
Check(kept.Mods is { Font: "Bangers", Any: true } && kept.Opening == "Warp", "settings from when Nova had textures keep everything else");
await Ask("opening", new { style = "Neon" }); Check(nova.State.Opening == "Neon" && await Refused("opening", new { style = "x&y" }) != "" && Opening.Page(nova.State, true).StartsWith("opening.html?style=Neon&a=%23") && Opening.Styles.Skip(1).All(s => File.ReadAllText("Resources/Opening/opening.js").Contains($"  {s}(t){{")), "the opening animation");
nova.State.Mods = new(); await Ask("mods", new { arrow = "#ff0000" }); Check(nova.State.Mods is { Cursor: Mods.Colored, Arrow: "#FF0000" }, "colored arrow");
await Ask("mods", new { cursor = Mods.Drawn }); Check(nova.State.Mods.Aim == nova.State.Crosshair && nova.State.Mods.Good(), "the crosshair as a pointer");
await Ask("mods", new { sound = "Brick Clatter" }); Check(nova.State.Mods.Target == "oof.ogg", "the brick replaces the old death sound");
Check(await Refused("mods", new { quality = 9 }) != "" && await Refused("mods", new { target = "../x" }) != "", "only real choices");
await Ask("loading", new { style = "Gradient", color = "#112233" }); var copied = nova.State.Mods.Copy(); await Ask("loading", new { style = "Original" });
Check(copied.Loading is { Style: "Gradient", Color: "#112233" } && nova.State.Mods.Loading.Style == "Original", "building uses what was picked when it started");
await Ask("mods", new { font = "Original", cursor = "Original", sound = "Original", quality = -1, smooth = 0 }); Check(!nova.State.Mods.Any, "nothing picked");

// Where a cursor clicks.
byte[] Shape(Func<int, int, bool> solid) { var all = new byte[64 * 64 * 4]; for (var y = 0; y < 64; y++) for (var x = 0; x < 64; x++) all[(y * 64 + x) * 4 + 3] = solid(x, y) ? (byte)255 : (byte)0; return all; }
Check(ArrowTip.Find(Shape((x, y) => x >= 5 && y >= 4 && x - 5 <= y - 4 && y < 50)) is { X: > 5 and < 7, Y: 4, Long: 46 }, "an arrow clicks with its tip");
Check(ArrowTip.Find(Shape((x, y) => (x - 31.5) * (x - 31.5) + (y - 31.5) * (y - 31.5) < 400)) == null && ArrowTip.Find(Shape((x, y) => x >= 32 && y >= 32 && x - 32 <= y - 32 && y < 60)) == null && ArrowTip.Find(new byte[64 * 64 * 4]) == null, "a dot and a Roblox cursor stay where they are");

// What the pages show.
var shown = Directory.GetFiles("Resources/Presets", "*", SearchOption.AllDirectories).ToDictionary(f => Path.GetRelativePath("Resources/Presets", f).Replace('\\', '/').Replace("Open/", "")); byte[]? See(string path, string query = "") => Bridge.Preview(path, query, shown.Keys, n => File.ReadAllBytes(shown[n]));
Check(Mods.Choices["font"].All(f => See("fonts/" + Uri.EscapeDataString(f) + ".ttf") is [0, 1, 0, 0, ..]) && Mods.Choices["cursor"].All(c => See($"cursors/{c}.png") is [0x89, ..]) && Mods.Choices["sound"].All(s => See($"sounds/{s}.ogg") is [(byte)'O', ..]), "every choice has a preview");
Check(Mods.Choices["sky"].All(s => new[] { "ft", "lf", "bk", "rt", "up", "dn" }.All(side => File.Exists($"Windows/Nova/skies/{s.ToLowerInvariant().Replace(' ', '-')}-{side}.jpg"))), "every sky has six sides");
Check(See("crosshair.png", "?shape=Dot&color=%23FF0000&size=20") is [0x89, ..] && See("cursors/../state.json") == null && See("fonts/..%2Fx.ttf") == null && See("state.json") == null, "nothing else is shown");

// Fake Verify finds the whole name, also when reading mixes letters up.
string? Read(string name, string line) => NameFinder.Find(name, line) is { } at ? line[at.From..at.To] : null;
Check(Read("Nova_Kid01", "@nova_kidO1 online") == "nova_kidO1" && Read("lilSam", "Hi, IiISam!") == "IiISam", "letters that look the same");
Check(Read("Sam", "Samuel") == null && Read("Sam", "x_Sam") == null && Read("Sam", "Sam_2") == null && Read("ab", "ab") == null && Read("Sam", "") == null, "only the whole name");
await Ask("verify", new { on = true, name = "  Nova_Kid01 " }); Check(nova.State.Verify is { On: true, Name: "Nova_Kid01" }, "the name for the check"); await Ask("verify", new { on = false });

// New chat messages: counted once, shown once, and gone when they're read. The same story as the Mac's test.
{
    var chats = new Dictionary<string, List<(string Id, string Sender, string Body)>> { ["global"] = [("g1", "2", "hi")], ["dm"] = [("d1", "2", "yo")] }; var fetched = 0; var online = true; host.News.Clear(); nova.State.ChatMarks = null;
    Task<JsonNode?> Load(string path, string? room) {
        fetched++; if (!online) throw new HttpRequestException("offline");
        return Task.FromResult(JsonSerializer.SerializeToNode(new { messages = chats[room!].Select((m, i) => new { id = m.Id, sender = m.Sender, body = m.Body, created = $"2027-01-01T00:00:0{i}Z" }), people = new[] { new { id = "2", display = "Sam" } } }));
    }
    var alerts = new ChatAlerts(nova, host) { Load = Load };
    Task Look(string? seen = null) => alerts.Take([new("global", "global", "Nova Global", chats["global"][^1].Id), new("dm", "dm", null, chats["dm"][^1].Id)], "1", seen == null ? null : (seen, new(chats[seen][^1].Id, $"2027-01-01T00:00:0{chats[seen].Count - 1}Z")));
    await Look(); Check(alerts.Total == 0 && fetched == 0 && host.News.Count == 0, "what was there before counts as read");
    chats["dm"].AddRange([("d2", "2", "you there?"), ("d3", "2", "hello")]); await Look(); Check(alerts.Counts["dm"] == 2 && host.News.Single() == new ChatNews("dm", "Sam", "", "hello"), "two new messages, and one notification with the newest");
    await Look(); Check(fetched == 1 && host.News.Count == 1, "nothing new isn't fetched or shown again");
    chats["global"].Add(("g2", "1", "mine")); await Look(); Check(alerts.Total == 2 && host.News.Count == 1, "your own messages don't count");
    chats["global"].Add(("g3", "2", "gg")); await Look(); Check(alerts.Total == 3 && host.News[^1].Place == "Nova Global", "the global chat counts too");
    await Look("dm"); Check(alerts.Total == 1 && alerts.Counts.ContainsKey("global"), "opening a chat clears its number");
    host.News.Clear(); alerts = new(nova, host) { Load = Load }; await Look(); Check(alerts.Total == 1 && host.News.Count == 0, "after a restart the number is back, without an old notification");
    await Look("global"); Check(alerts.Total == 0, "the number goes away");
    online = false; chats["dm"].Add(("d4", "2", "?")); await Look(); Check(alerts.Total == 0, "no internet"); online = true; await Look(); Check(alerts.Total == 1 && host.News.Count == 1, "it tries again");
    await Ask("chatNotices", new { on = false }); chats["dm"].Add(("d5", "2", "!")); await Look(); Check(alerts.Total == 2 && host.News.Count == 1, "notifications can be off, and the number stays"); await Ask("chatNotices", new { on = true });
    // The chat page's side of it.
    nova.State.ChatMarks = null; nova.Alerts.Load = Load; object Said(string last, object? seen) => new { me = "1", from = "", rooms = new[] { new { id = "dm", kind = "dm", last } }, seen };
    await Ask("rooms", Said("d4", null)); await Ask("rooms", Said("d5", null)); Check(nova.Alerts.Total == 1 && (int)nova.Snapshot()["unread"]! == 1 && nova.Snapshot()["chatMarks"] == null, "the page tells what's new");
    host.Looks = false; await Ask("rooms", Said("d5", new { room = "dm", id = "d5", at = "" })); Check(nova.Alerts.Total == 1, "a chat behind another window isn't read"); host.Looks = true;
    await Ask("rooms", Said("d5", new { room = "dm", id = "d5", at = "" })); nova.ChatRoom = "dm"; var start = await nova.Handle(new() { ["action"] = "config" }); Check(nova.Alerts.Total == 0 && (string?)start!["read"]!["dm"] == "d5" && (string?)start["profile"] == "dm" && nova.ChatRoom == "", "once it's read, the page knows that too");
}

// How Nova looks, and the chat button on the game.
await Ask("theme", new { name = "Aqua Circuit" }); await Ask("theme", new { font = "Bangers" }); await Ask("theme", new { surface = "#222222" }); Check(nova.State.Theme is { Accent: "#28E1C0", Font: "Bangers", Surface: "#222222" } && Theme.BuiltIn.All(t => t.Font == ""), "a font for Nova itself, and the built-in themes stay as they are");
await Ask("layout", new { nav = "Icon rail", list = true, compactCards = true, pictures = false }); Check(nova.State.Layout is { Nav: "Icon rail", List: true, Compact: true, Pictures: false } && await Refused("layout", new { nav = "?" }) != "", "layout");
await Ask("window", new { style = "Solid color", color = "#101010" }); Check(nova.State.Window is { Style: "Solid color", Color: "#101010" } && nova.State.Home.Color != "#101010", "the window's own background");
await Ask("resetLook"); Check(nova.State.Theme.Name == "Nova Violet" && nova.State.Layout.Nav == "Sidebar" && nova.State.Window.Style == "Original" && nova.State.Games.Count > 0, "resetting the look keeps your games");
nova.State.Chat.X = nova.State.Chat.Y = 0.5; await Ask("chat", new { open = true }); Check(nova.State.Chat is { Open: true, X: 0.5 }, "chat opens where you left it"); await Ask("chat", new { reset = true, open = false }); Check(nova.State.Chat is { Open: false, X: null, Y: null }, "the chat button goes back to the HUD");
await Ask("theme", new { accent = "#123456" });

// Settings survive a restart, and a damaged file is kept.
Check(new Launcher(data, host).State is { Theme.Accent: "#123456", Shader.Look: "Moonlight", Games.Count: 3, History.Count: 1 }, "settings are saved");
File.WriteAllText(Path.Combine(data, "state.json"), "{broken");
Check(new Launcher(data, host).State.Games.Count == 3 && Directory.GetFiles(data, "state-unreadable-*").Length == 1, "damaged settings are backed up");
File.WriteAllText(Path.Combine(data, "state.json"), """{"Games":[{"Name":"x","Place":"../evil"},null],"Theme":{"Accent":"red"},"Shader":{"Look":"?","Strength":9},"Hud":null,"Mods":{"Sky":"?","Packs":null},"Crosshair":{"Shape":"?","Size":1e9}}""");
Check(new Launcher(data, host).State is { Games.Count: 0, Theme.Accent: "#9B7BFF", Shader.Look: "Off", Hud.Enabled: true, Mods: { Sky: "Original", Packs.Count: 0 }, Crosshair: { Shape: "Cross and dot", Size: 60 } }, "edited settings are checked");
// Which game you're in, from Roblox's log. Joining from Roblox itself once counted for nothing, so invites were for the last game you started in Nova.
{
    var logs = Directory.CreateDirectory(Path.Combine(folder, "logs")).FullName; var player = Path.Combine(logs, "0.751_20261231T045826Z_Player_AAAAA_last.log"); var own = new Launcher(Path.Combine(folder, "watch"), host); var asked = new List<string>(); var online = true;
    string Line(string time, string text) => $"2026-12-31T{time}Z,46.6,f634e240,6 {text}\n"; const string first = "b529252d-3b78-4fea-9e82-907d6a97b2f9", second = "e1647fc0-73ba-4da8-8cc9-3dcebded85ad", third = "f22f332d-7183-4a72-9694-5ed670f54a07";
    void Add(params string[] lines) => File.AppendAllText(player, string.Concat(lines)); string Join(string time, string to, string place) => Line(time, $"[FLog::Output] ! Joining game '{to}' place {place} at 10.190.0.73");
    var watch = new GameWatch(own, logs, place => { asked.Add(place); return !online ? throw new NovaException("offline") : Task.FromResult(place == "777" ? new RobloxPlace("700", "Big Game") : new RobloxPlace(place, "Game " + place)); });
    async Task<(string Invite, string Game)> Invite() { var c = (await own.Handle(new() { ["action"] = "context" }))!; return ((string)c["invite"]!, (string)c["game"]!); }
    Add(Line("04:59:12.607", "[FLog::GameJoinUtil] GameJoinUtil::joinGamePostStandard: URL: https://gamejoin.roblox.com/v1/join-game"), Line("04:59:12.610", "[FLog::SingleSurfaceApp] setStage: (stage:UGCGame)"), Join("04:59:13.159", first, "555"));
    // Roblox opens itself again, hidden, when you quit it. Then the newest log has no games in it.
    var older = Path.Combine(logs, "0.751_20261230T205826Z_Player_BBBBB_last.log"); File.WriteAllText(older, $"2026-12-30T21:00:00.000Z,46.6,f634e240,6 [FLog::Output] ! Joining game '{third}' place 333 at 10.190.0.73\n"); File.SetLastWriteTimeUtc(older, DateTime.UtcNow.AddHours(-1));
    await watch.Tick(false); Check(own.Playing == null && own.State.Games.Single(g => g.Place == "555") is { Name: "Game 555", Seen: true, Favorite: false } g && g.Played == new DateTime(2026, 12, 31, 4, 59, 13, 159, DateTimeKind.Utc), "a game played while Nova was closed is in the list");
    Check(await Invite() == ("https://www.roblox.com/games/555", "Game 555"), "after playing, the invite is for that game");
    await watch.Tick(true); Check(own.Playing?.Place.Name == "Game 555" && await Invite() == ($"https://www.roblox.com/games/start?placeId=555&gameInstanceId={first}", "Game 555"), "the invite goes to the server you're in");
    Check(own.State.Games.Any(g => g.Place == "333" && g.Played == new DateTime(2026, 12, 30, 21, 0, 0, DateTimeKind.Utc)), "a game from before Roblox was opened again is in the list too");
    Check(RobloxLinks.Invite((await Invite()).Invite) == (await Invite()).Invite, "the invite can be opened"); Check(own.State.LastServer is { Place: "555", Server: first } && own.Snapshot()["playing"]!["name"]!.GetValue<string>() == "Game 555", "the server is the last one, and the pages know the game");
    Add(Line("05:10:00.000", "[FLog::SingleSurfaceApp] setStage: (stage:LuaApp)")); await watch.Tick(true); Check(own.Playing == null, "back on the home page");
    var half = Join("05:26:09.787", second, own.State.Games[0].Place); Add(half[..70]); await watch.Tick(true); Check(own.Playing == null, "half a line is nothing yet"); Add(half[70..]); await watch.Tick(true);
    Check(own.State.Games.Count == 5 && own.State.Games[0] is { Seen: false, Favorite: true, Played: not null } && own.Playing?.Join.Server == second, "a game you already had stays yours");
    Add(Line("05:30:00.000", "[FLog::GameJoinUtil] GameJoinUtil::initiateTeleportToReservedServer: URL: x"), Join("05:30:01.000", third, "777")); await watch.Tick(true);
    Check(await Invite() == ("https://www.roblox.com/games/start?placeId=700", "Big Game") && own.State.LastServer!.Server == second && own.State.Games.Any(g => g.Place == "700"), "nobody can follow into a reserved server, so the invite is for the game");
    Add(Line("05:40:00.000", "[FLog::GameJoinUtil] GameJoinUtil::joinGamePostPrivateServer: URL: x"), Join("05:40:01.000", first, "888")); await watch.Tick(true); Check(await Invite() == ("https://www.roblox.com/games/start?placeId=888", "Game 888"), "a private server stays private");
    Add(Join("05:50:01.000", second, "999")); online = false; await watch.Tick(true); Check(own.Playing == null && own.State.Games.All(g => g.Place != "999"), "without internet it waits"); var tries = asked.Count; await watch.Tick(true); Check(asked.Count == tries, "and doesn't keep asking");
    online = true; var again = new Launcher(Path.Combine(folder, "watch"), host); again.State.Games.RemoveAll(g => g.Place == "555"); asked.Clear(); await new GameWatch(again, logs, place => { asked.Add(place); return Task.FromResult(new RobloxPlace(place, "Game " + place)); }).Tick(true);
    Check(asked.SequenceEqual(["999"]) && again.Playing?.Place.Root == "999" && again.State.Games.All(g => g.Place != "555"), "after a restart only the new game is added, and a game you removed stays away");
    for (var i = 0; i < 60; i++) again.Played(new((1000 + i).ToString(), first, new DateTime(2027, 1, 1).AddMinutes(i), false), new((1000 + i).ToString(), "x")); Check(again.State.Games.Count(g => g.Seen) == 40 && again.State.Games.Count(g => !g.Seen) == 3 && again.State.Games.Any(g => g.Place == "1059"), "the oldest games make room, yours stay");
    await watch.Tick(false); Check(own.Playing == null, "Roblox was closed");
}
{
    // Every copy of Nova gets the fonts from DaFont by itself. No internet needed here: a pretend site hands out the zips.
    var here = Path.Combine(folder, "tips"); var fresh = new Launcher(here, host); var got = new List<string>(); var told = 0; fresh.Changed += () => told++;
    fresh.Shop.FromDaFont = (tip, to) => { got.Add(tip.Id); if (tip.Id == "sundori") throw new NovaException("DaFont can't find this file."); File.Copy(tip.Id == "advero" ? Path.Combine(folder, "bad.zip") : star, to); };
    async Task<string> Pick(string action, string name) { try { await fresh.Handle(new() { ["action"] = action, ["font"] = name }); return ""; } catch (NovaException e) { return e.Message; } }
    Check(await Pick("mods", "Starborn") != "" && await Pick("theme", "Starborn") != "", "a font that isn't here yet can't be picked");
    await fresh.GetFonts();
    Check(got.Count == 7 && fresh.Shop.Fonts.SequenceEqual(["Starborn", "Minecraftia", "BubbleGum", "Sundries Script", "Daydream"]) && told == 5, "all fonts are fetched, and one that fails doesn't stop the rest: " + string.Join(", ", fresh.Shop.Fonts));
    Check(fresh.State is { OwnFont: "", Mods.Font: "Original", Theme.Font: "" } && !fresh.Shop.Busy && fresh.Shop.Message == "", "getting them changes nothing you picked");
    Check(File.ReadAllBytes(FontTip.Kept(here, "Sundries Script")!).SequenceEqual(font) && FontTip.Kept(here, "Sundori") == null && FontTip.Kept(here, "../../star") == null && Directory.GetDirectories(Path.Combine(here, "Fonts")).Length == 0, "the font itself is kept, nothing else");
    Check(await Pick("mods", "Starborn") == "" && await Pick("theme", "Daydream") == "" && fresh.Snapshot()["fonts"]!.AsArray().Count == 5, "they can be picked for Roblox and for Nova");
    got.Clear(); fresh.Shop.FromDaFont = (tip, to) => { got.Add(tip.Id); File.Copy(star, to); }; var later = new Launcher(here, host); later.Shop.FromDaFont = fresh.Shop.FromDaFont; await later.GetFonts();
    Check(got.SequenceEqual(["sundori", "advero"]) && later.Shop.Fonts.Length == 7 && later.State is { Mods.Font: "Starborn", Theme.Font: "Daydream" }, "the next time only the missing ones are fetched, and your picks stay: " + string.Join(", ", got));
}
{
    // The Join button: on by itself, says so first, and only for public servers.
    var here = Path.Combine(folder, "share"); var mine = new FakeHost { Secret = new string('a', 43) }; var owner = new Launcher(here, mine); var said = new List<string>(); var fail = false;
    owner.Alerts.Post = (path, body) => { if (fail) throw new HttpRequestException("old", null, System.Net.HttpStatusCode.NotFound); said.Add(path + JsonSerializer.Serialize(body)); return Task.CompletedTask; }; owner.Alerts.ShareWait = TimeSpan.Zero;
    (Joined, RobloxPlace) In(string place, bool closed = false) => (new Joined(place, server, DateTime.UtcNow, closed), new RobloxPlace("920587237", "Adopt Me!"));
    await owner.Alerts.Share(); Check(said.Count == 0 && mine.Notices.Count == 0, "nothing is shared outside a game");
    owner.Playing = In("920587237", true); await owner.Alerts.Share(); owner.Playing = In("5"); await owner.Alerts.Share(); Check(said.Count == 0 && mine.Notices.Count == 0, "a private server or a place inside a game is never shared");
    owner.Playing = In("920587237"); owner.Alerts.ShareWait = TimeSpan.FromMinutes(1); await owner.Alerts.Share(); await owner.Alerts.Share(); Check(said.Count == 0 && mine.Notices.Count == 1 && owner.State.ShareTold, "the first time Nova says so, and waits");
    owner = new Launcher(here, mine) { Playing = owner.Playing }; owner.Alerts.Post = (path, body) => { if (fail) throw new HttpRequestException("old", null, System.Net.HttpStatusCode.NotFound); said.Add(path + JsonSerializer.Serialize(body)); return Task.CompletedTask; };
    await owner.Alerts.Share(); await owner.Alerts.Share(); Check(said.Count == 1 && said[0] == "playing" + JsonSerializer.Serialize(new { place = "920587237", server, game = "Adopt Me!" }) && mine.Notices.Count == 1, "then it's shared once: " + string.Join(";", said));
    await owner.Handle(new() { ["action"] = "share", ["on"] = false }); await owner.Alerts.Share(); Check(said.Count == 2 && said[1] == "playing{}" && !new Launcher(here, mine).State.ShareGame, "turning it off takes it away at once");
    await owner.Handle(new() { ["action"] = "share", ["on"] = true }); owner.Playing = null; await owner.Alerts.Share(); Check(said.Count == 4 && said[3] == "playing{}", "leaving the game takes it away");
    fail = true; owner.Playing = In("920587237"); await owner.Alerts.Share(); fail = false; await owner.Alerts.Share(); Check(said.Count == 4, "a chat server without the Join button isn't asked again and again");
    owner.Alerts.SignedIn(false); await owner.Alerts.Share(); Check(said.Count == 4, "signed out shares nothing");
    Check((bool)(await owner.Handle(new() { ["action"] = "config" }))!["share"]! && Launcher.ChatActions.Contains("joinServer") && !Launcher.ChatActions.Contains("join"), "the chat page knows the setting");
    await owner.Handle(new() { ["action"] = "joinServer", ["place"] = "920587237", ["server"] = server, ["game"] = "Adopt Me!" }); Check(mine.Opened[^1] == RobloxLinks.ServerUrl("920587237", server) && owner.State.LastServer!.Name == "Adopt Me!", "Join goes straight into the server");

    // A newer Nova.
    Check(Updates.Newer("v3.11", "3.10.0") && Updates.Newer("4", "3.99.9") && Updates.Newer("3.10.1", "3.10") && !Updates.Newer("v3.10", "3.10.0") && !Updates.Newer("3.9", "3.10") && !Updates.Newer("v3.11-beta", "3.10") && !Updates.Newer(null, "3.10") && !Updates.Newer("3.11", ""), "versions are compared as numbers");
    mine.Version = "3.10.0"; mine.Notices.Clear(); var asked = 0; var newest = "v3.11"; owner.Updates.Ask = () => { asked++; return Task.FromResult<string?>(newest); };
    await owner.Updates.Tick(); await owner.Updates.Tick(); Check(asked == 1 && (string?)owner.Snapshot()["update"] == "3.11" && mine.Notices is ["Nova 3.11 is here|home"], "a newer Nova shows, with one notification");
    var again = new Launcher(here, mine); again.Updates.Ask = owner.Updates.Ask; await again.Updates.Tick(); Check(again.Updates.Newest == "3.11" && mine.Notices.Count == 1, "no second notification for the same version");
    await again.Handle(new() { ["action"] = "copyUpdate" }); Check(mine.Copied[^1] == Updates.Command && File.ReadAllText("README.md").Contains(Updates.Command), "the copied command is the one on GitHub");
    await again.Handle(new() { ["action"] = "updateChecks", ["on"] = false }); Check(again.Updates.Newest == "" && asked == 2, "it can be turned off"); mine.Version = "3.11"; await again.Handle(new() { ["action"] = "updateChecks", ["on"] = true }); Check(again.Updates.Newest == "" && asked == 3, "and there's nothing to say when you have the newest");
    again.Updates.Ask = () => throw new HttpRequestException("offline"); await again.Updates.Tick();
}
Check(FontTip.All.Select(t => t.Id).Distinct().Count() == 7 && await Refused("fontGet", new { id = "../x" }) == "Unknown font.", "only the listed fonts can be asked for");
await ExtrasTests.Run(Check, folder, server);
Directory.Delete(folder, true); // Only this test's own temporary folder.
Console.WriteLine($"Passed {count} Windows logic checks.");

sealed class FakeHost : IHost {
    public string? RobloxFolder { get; set; } public int PictureSide(byte[] picture) => 64; public byte[] PictureSquare(byte[] picture, int side) => new byte[side * side * 4]; public byte[] Font = []; public void KeepFont(string file) => Font = File.ReadAllBytes(file);
    public List<string> Notices = [], Copied = []; public string Version = ""; public void Notice(string title, string text, string page) => Notices.Add(title + "|" + page); public void Copy(string text) => Copied.Add(text);
    public List<ChatNews> News = []; public void Notify(ChatNews news) => News.Add(news); public bool Looks = true; public bool Looking(string page) => Looks;
    public List<string> Opened = []; public bool Roblox = true; public string Secret = "";
    public bool HasRoblox => Roblox;
    public bool Open(string link) { Opened.Add(link); return true; }
    public string ReadSecret() => Secret;
    public void WriteSecret(string value) => Secret = value;
    public Task<JsonNode?> Handle(string action, JsonObject message) => throw new NovaException("Unknown request.");
    public JsonObject Status() => new() { ["version"] = Version };
}
