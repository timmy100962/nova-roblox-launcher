using System.Text.Json;
using System.Text.Json.Nodes;
using Nova;

if (args is ["serve", ..]) { await Serve.Run(int.Parse(args.ElementAtOrDefault(1) ?? "8765")); return; }

var count = 0;
void Check(bool ok, string name) { if (!ok) { Console.Error.WriteLine("FAILED: " + name); Environment.Exit(1); } count++; }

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
Check((await Ask("context"))!["invite"]!.GetValue<string>() == $"https://www.roblox.com/games/start?placeId=42&gameInstanceId={server}", "invite to the last server");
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

// Settings survive a restart, and a damaged file is kept.
Check(new Launcher(data, host).State is { Theme.Accent: "#123456", Shader.Look: "Moonlight", Games.Count: 3, History.Count: 1 }, "settings are saved");
File.WriteAllText(Path.Combine(data, "state.json"), "{broken");
Check(new Launcher(data, host).State.Games.Count == 3 && Directory.GetFiles(data, "state-unreadable-*").Length == 1, "damaged settings are backed up");
File.WriteAllText(Path.Combine(data, "state.json"), """{"Games":[{"Name":"x","Place":"../evil"},null],"Theme":{"Accent":"red"},"Shader":{"Look":"?","Strength":9},"Hud":null}""");
Check(new Launcher(data, host).State is { Games.Count: 0, Theme.Accent: "#9B7BFF", Shader.Look: "Off", Hud.Enabled: true }, "edited settings are checked");
Directory.Delete(folder, true); // Only this test's own temporary folder.
Console.WriteLine($"Passed {count} Windows logic checks.");

sealed class FakeHost : IHost {
    public List<string> Opened = []; public bool Roblox = true; public string Secret = "";
    public bool HasRoblox => Roblox;
    public bool Open(string link) { Opened.Add(link); return true; }
    public string ReadSecret() => Secret;
    public void WriteSecret(string value) => Secret = value;
    public Task<JsonNode?> Handle(string action, JsonObject message) => throw new NovaException("Unknown request.");
    public JsonObject Status() => [];
}
