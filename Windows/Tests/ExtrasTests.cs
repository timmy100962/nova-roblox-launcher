using System.Text.Json;
using System.Text.Json.Nodes;
using Nova;

/// The Extras page: the same rules as on the Mac.
static class ExtrasTests {
    public static async Task Run(Action<bool, string> Check, string folder, string server) {
var day = new DateTime(2026, 12, 29, 9, 0, 0);
// The Extras page.
Check(PlayTime.Text(59) == "Under a minute" && PlayTime.Text(600) == "10 min" && PlayTime.Text(5400) == "1 h 30 min", "time played in words");
Check(ServerPlace.Open("128.116.1.2") && new[] { "10.0.0.1", "127.0.0.1", "192.168.1.5", "172.20.1.1", "169.254.1.1", "100.64.0.1", "224.0.0.1", "1.2.3", "a", "::1" }.All(a => !ServerPlace.Open(a)), "only addresses on the internet are looked up");
Check(ServerPlace.Say("Ashburn", "Virginia", "US") == "Ashburn, Virginia, United States" && ServerPlace.Say("Warsaw", "Mazovia", "PL") == "Warsaw, Poland" && ServerPlace.Say(null, null, "XK") == "XK" && ServerPlace.Say("x", "y", null) == null, "the server's city in words");
Check(ZoomRule.Allowed(new("1", "Adopt Me!", "Town and City")) && !ZoomRule.Allowed(new("1", "Adopt Me!")) && !ZoomRule.Allowed(new("1", "Arsenal", "Fun")) && !ZoomRule.Allowed(new("1", "RIVALS", "Shooter FPS")) && ZoomRule.Allowed(new("1", "Gunpowder Farm", "Simulation")), "no zoom in shooters, or when nobody knows");
Check(Seasons.On(Seasons.Auto, new(2026, 12, 3)) == "Snow" && Seasons.On(Seasons.Auto, new(2027, 1, 11)) == null && Seasons.On(Seasons.Auto, new(2027, 10, 9)) == null && Seasons.On(Seasons.Auto, new(2027, 2, 14)) == "Hearts" && Seasons.On("Hearts", new(2027, 7, 1)) == "Hearts" && Seasons.On(null, new(2026, 12, 3)) == null, "seasons by date");
var rate = new Rate(); for (var i = 0; i < 10; i++) rate.Add(day.AddMilliseconds(i * 200)); Check(rate.Count(day.AddMilliseconds(1800)) == 6 && rate.Count(day.AddSeconds(9)) == 0, "counts the last second");
Check(NameFinder.Find("1,234", "Robux 1,234") is (6, 11) && NameFinder.Find("1,234", "51,234,000") == null && NameFinder.Find("1,234", "1,234,000") == null && NameFinder.Find("1,234", "9,1,234") == null, "a number isn't found inside a bigger one");
var faked = new FakeVerify { Name = "Sam1", ShownName = "King", Robux = "12", ShownRobux = "9999" }; Check(faked.Swaps() is [("Sam1", "King")] && faked.Any && !new FakeVerify { Name = "Sam1" }.Any, "only names of three letters and more are covered");
Check(MoveSound.Fits("OggS1"u8) && MoveSound.Fits("ID3\x04"u8) && MoveSound.Fits([0xFF, 0xFB, 0x90, 0]) && !MoveSound.Fits([0xFF, 0xF1, 0x50, 0]) && !MoveSound.Fits("RIFF"u8) && !MoveSound.Fits(new byte[2_000_001]), "MP3 and OGG sounds");
{
    // A tiny font with two colors, a red and a see-through white.
    var font = new byte[12 + 32 + 20 + 24]; void Put(int at, params byte[] what) => what.CopyTo(font, at); Put(4, 0, 2); Put(12, [.. "CPAL"u8]); Put(23, 44); Put(27, 20); Put(28, [.. "head"u8]); Put(39, 64); Put(43, 24);
    Put(50, 0, 2); Put(55, 12); Put(56, 0, 0, 255, 255); Put(60, 255, 255, 255, 7); var gray = EmojiFont.Recolor(font, "Black and white")!;
    Check(gray[56] == 77 && gray[57] == 77 && gray[58] == 77 && gray[59] == 255 && gray[60] == 255 && gray[63] == 7 && font[58] == 255, "emojis get other colors and stay as solid");
    uint sum = 0; for (var i = 0; i < gray.Length; i += 4) sum += System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(gray.AsSpan(i)); Check(sum == 0xB1B0AFBA, "the font's own sum is right"); Check(EmojiFont.Recolor(new byte[64], "Gold") == null && EmojiFont.Recolor([1], "Gold") == null, "a font without colors is left alone");
}
{
    var songs = Directory.CreateDirectory(Path.Combine(folder, "songs")).FullName; foreach (var name in new[] { "10 b.mp3", "2 a.MP3", "cover.jpg" }) File.WriteAllText(Path.Combine(songs, name), ""); var list = new List<string>();
    Check(Songs.Add(list, [songs]) == 2 && Songs.Add(list, [Path.Combine(songs, "2 a.MP3")]) == 0 && Path.GetFileName(list[0]) == "2 a.MP3", "songs come in order, and only once"); Check(Songs.Add(list, Enumerable.Range(0, 600).Select(i => $"/x/{i}.ogg")) == 498, "500 songs at most");
}
{
    const string mac = "NOVA1-TY-xDsIwDER_pTIrQpUQQ9lggYWPSBO3CTU2SlIhQP134hYhMt09X87JG2yUlLwJEfbVG3h0PRbVNOsKSGSYqYyZAivPccQySeGlblur9uauBs5oYoZCsg92YExJI8VbIdF6WHVdXQ5MBSKbltB9O6elyOHyjJ-EiwhT6P1cnHJE7rMvg3qzm-8MT021ZOxwFkJN2TGmZR-j8CFGeSjGm1yD0pOQU3AnE_jvT2iSqIfjs3ImI0wf";
    var code = SetupCode.Read(" " + mac + "\n")!; Check(code.Summary == "Moonlight shader, Heart crosshair, Black Hole sky, Neon Arrow cursor, Gold emojis, Plain textures, Season by date", "a code from a Mac: " + code.Summary);
    var s = new NovaState(); s.Mods.Font = Mods.Own; s.Mods.Fps = true; code.Use(s); Check(s.Crosshair is { Nudge: 40, Color: "#FF0000", Shape: "Heart", Enabled: true } && s.Mods is { Sky: "Black Hole", Cursor: "Neon Arrow", Fps: false, Plain: true, Font: Mods.Own } && s.Shader.Strength == .5 && s.Mods.Good(), "using it replaces those picks, and leaves your own files");
    Check(SetupCode.Read(SetupCode.Of(s).Text) is { } twice && twice.Summary == code.Summary && SetupCode.Of(s).Text.Length < 400, "a code goes there and back"); Check(SetupCode.Of(new()).Summary == "Everything off", "nothing picked");
    Check(new[] { "", "hello", "NOVA1-", "NOVA1-!!!", "NOVA1-AAAA", "NOVA1-7cExEQAgDAQwLy-jlhhZ4Lh6rwb2JC973VQOAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPAtPQ", "NOVA1-" + new string('A', 5000) }.All(t => SetupCode.Read(t) == null), "made-up codes are refused"); Console.WriteLine("A code from Windows: " + SetupCode.Of(s).Text);
}
{
    // Looks for each game, time played and the party, while the log says where you are.
    var here = Path.Combine(folder, "extras"); var logs = Directory.CreateDirectory(Path.Combine(here, "logs")).FullName; var log = Path.Combine(logs, "0.1_Player_A_last.log"); var mine = new FakeHost { Secret = new string('a', 43) }; var me = new Launcher(here, mine);
    async Task Ask(string action, object? extra = null) { var m = JsonSerializer.SerializeToNode(extra ?? new { })!.AsObject(); m["action"] = action; await me.Handle(m); }
    async Task<string> Wrong(string action, object? extra = null) { try { await Ask(action, extra); return ""; } catch (NovaException e) { return e.Message; } }
    void Join(string place, string id, string address) => File.AppendAllText(log, $"{DateTime.UtcNow:yyyy-MM-ddTHH:mm:ss.fff}Z,1,a,6 [FLog::Output] ! Joining game '{id}' place {place} at 10.0.0.1\n2027,1 [FLog::Network] UDMUX Address = {address}, Port = 5\n");
    var looked = new List<string>(); var sent = new List<(string Path, string Body)>(); var refuse = false;
    me.Alerts.Load = (path, _) => Task.FromResult<JsonNode?>(JsonNode.Parse("""{"me":{"id":"me"},"global":{"id":"g","kind":"global"},"rooms":[{"id":"r1","kind":"dm","people":[{"id":"me","display":"Me"},{"id":"b","display":"Bo"}]},{"id":"r2","kind":"group","name":"Squad"},{"id":"r3","kind":"dm","status":"pending"}]}"""));
    me.Alerts.Post = (path, body) => { sent.Add((path, JsonSerializer.Serialize(body))); return refuse && sent.Count(x => x.Path == "message") % 2 == 1 ? throw new HttpRequestException("no", null, System.Net.HttpStatusCode.BadRequest) : Task.CompletedTask; };
    Check(await Wrong("partyCall") == "Pick a chat first." && await Wrong("extras", new { partyRoom = "r1" }) != "", "a party needs a chat of yours"); await Ask("partyRooms"); Check(me.Alerts.Parties is [("r1", "Bo"), ("r2", "Squad")], "your chats, without the ones you haven't answered");
    await Ask("extras", new { partyRoom = "r1", partyTell = true, place = true }); Check(await Wrong("partyCall") == "Join a game first. Then your party can join you.", "and a game");
    var watch = new GameWatch(me, logs, place => Task.FromResult(new RobloxPlace(place, "Game " + place, "Fun")), address => { looked.Add(address); return Task.FromResult<string?>("Warsaw, Poland"); }); File.WriteAllText(log, "[FLog::SingleSurfaceApp] setStage: (stage:UGCGame)\n"); await watch.Tick(true);
    await Ask("crosshair", new { enabled = true, shape = "Dot" }); Join("920587237", server, "128.116.1.2"); await watch.Tick(true); await watch.Tick(true);
    Check(looked is ["128.116.1.2"] && me.Where == "Warsaw, Poland", "asks for each server's city once"); Check(sent.Where(x => x.Path == "message").ToList() is [var told] && told.Body.Contains("playing Game 920587237") && told.Body.Contains("gameInstanceId=" + server) && told.Body.Contains("r1"), "the chat hears which game you joined, with a link");
    await Ask("shader", new { look = "Vivid" }); await Ask("crosshair", new { shape = "Heart" }); await Ask("saveLook"); Stage("LuaApp"); await watch.Tick(true);
    Check(me.State.Shader.Look == "Off" && me.State.Crosshair.Shape == "Dot" && me.Where == null, "your normal look comes back when you leave"); void Stage(string stage) => File.AppendAllText(log, $"[FLog::SingleSurfaceApp] setStage: (stage:{stage})\n");
    Stage("UGCGame"); Join("920587237", "aaaaaaaa-d8d6-48c1-89c4-6f21b6ca4335", "128.116.1.3"); await watch.Tick(true); Check(me.State.Shader.Look == "Vivid" && me.State.Crosshair.Shape == "Heart" && sent.Count(x => x.Path == "message") == 1, "the game's own look comes on, and the chat isn't told twice");
    var crashed = new Launcher(here, mine); Check(crashed.State.Shader.Look == "Vivid", "a look is still on after a crash"); await new GameWatch(crashed, Path.Combine(here, "none")).Tick(false); Check(crashed.State.Shader.Look == "Off" && crashed.State.Extras.Looks.Count == 1, "and your normal one comes back when Nova opens");
    sent.Clear(); refuse = true; await Ask("partyCall"); Check(sent.Count == 2 && sent[1].Body.Contains("Game invite") && me.Party.Message.StartsWith("Sent"), "a game with a refused name is still sent"); refuse = false; me.Alerts.Post = (_, _) => throw new HttpRequestException("offline"); await Ask("partyCall"); Check(me.Party.Message.StartsWith("The invite wasn't sent"), "and says when it isn't");
    var at = DateTime.UtcNow; var played = me.State.PlayTime.GetValueOrDefault("920587237"); watch.Count(at, "920587237"); for (var i = 1; i <= 10; i++) watch.Count(at.AddSeconds(i * 3), "920587237"); watch.Count(at.AddHours(5), "920587237"); watch.Count(at.AddHours(5).AddSeconds(10), null);
    Check(Math.Abs(me.State.PlayTime["920587237"] - played - 40) < 3, $"time played adds up, without the hours the PC slept: {me.State.PlayTime["920587237"] - played}"); Check(new Launcher(here, mine).State.PlayTime.Count == 1, "it is kept");
    await Ask("extras", new { zoom = 2, season = "Snow", discordApp = "id 123456789012345678 ", volume = 7 }); Check(me.State.Extras is { Zoom: 2, Season: "Snow", DiscordApp: "123456789012345678", Volume: 1 } && await Wrong("extras", new { zoom = 9 }) != "" && await Wrong("extras", new { season = "Mud" }) != "", "Extras only takes what it offers");
    await Ask("moveSound", new { spot = "action_jump.mp3", name = "Soft Pop" }); Check(me.State.Mods.Any && me.State.Mods.Good() && await Wrong("moveSound", new { spot = "../x", name = "Soft Pop" }) != "", "movement sounds"); var copied = me.State.Mods.Copy(); await Ask("moveSound", new { spot = "action_jump.mp3", name = "Original" }); Check(copied.Sounds.Count == 1 && !me.State.Mods.Any, "and back");
    await Ask("setupCopy"); Check(SetupCode.Read(mine.Copied[^1]) != null && me.Snapshot()["extras"]!["music"] == null, "the setup code is copied");

    // A pretend Discord on the other side of a real pipe.
    var name = "nova-test-" + Guid.NewGuid().ToString("N")[..8]; using var door = new System.IO.Pipes.NamedPipeServerStream(name, System.IO.Pipes.PipeDirection.InOut, 1, System.IO.Pipes.PipeTransmissionMode.Byte, System.IO.Pipes.PipeOptions.Asynchronous);
    var opened = 0; using var status = new DiscordStatus(me, async () => { opened++; var c = new System.IO.Pipes.NamedPipeClientStream(".", name, System.IO.Pipes.PipeDirection.InOut, System.IO.Pipes.PipeOptions.Asynchronous); await c.ConnectAsync(3000); return c; });
    await status.Tick(); Check(status.Message == "" && opened == 0, "no Discord without asking"); await Ask("extras", new { discord = true });
    async Task<(int Kind, JsonNode Body)> Hear() { var head = new byte[8]; await door.ReadExactlyAsync(head); var body = new byte[BitConverter.ToInt32(head, 4)]; await door.ReadExactlyAsync(body); return (BitConverter.ToInt32(head), JsonNode.Parse(body)!); }
    var tick = status.Tick(); await door.WaitForConnectionAsync(); var hello = await Hear(); await door.WriteAsync(DiscordStatus.Frame(1, new() { ["evt"] = "READY" })); var activity = await Hear(); await door.WriteAsync(DiscordStatus.Frame(1, new() { ["evt"] = null })); await tick;
    Check(hello.Kind == 0 && (string?)hello.Body["client_id"] == "123456789012345678" && activity.Kind == 1 && (string?)activity.Body["args"]!["activity"]!["details"] == "Game 920587237" && status.Message == "Discord shows Game 920587237.", "Discord gets the game: " + status.Message);
    await door.WriteAsync(DiscordStatus.Frame(3, new() { ["a"] = 1 })); Check((await Hear()).Kind == 4, "it answers when Discord asks if it's there"); await status.Tick(); Check(opened == 1, "and says it once"); await Ask("extras", new { discord = false }); await status.Tick(); Check(await door.ReadAsync(new byte[1]) == 0, "turning it off hangs up, so the status goes away");
}
    }
}
