using System.IO.Compression;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace Nova;

/// A shader and crosshair that belong to one game.
public sealed class GameLook { public string Name { get; set; } = ""; public Shader Shader { get; set; } = new(); public Crosshair Crosshair { get; set; } = new(); }

/// Everything on the Extras page. The same rules as in the Mac's Extras.swift, Fun.swift and Party.swift.
public sealed class Extras {
    public static readonly double[] Zooms = [1.5, 2, 3, 4];
    public bool Stats { get; set; } public bool Fps { get; set; } public bool Clicks { get; set; } public bool Keys { get; set; }
    /// Asks a website which city the server is in.
    public bool Place { get; set; }
    public string Corner { get; set; } = "topLeft";
    /// By the game's first place. `Normal` is what you had before a game's own look came on.
    public Dictionary<string, GameLook> Looks { get; set; } = []; public GameLook? Normal { get; set; }
    public double? Zoom { get; set; } public string? Season { get; set; }
    public List<string> Music { get; set; } = []; public double Volume { get; set; } = .5;
    public bool Discord { get; set; } public string DiscordApp { get; set; } = "";
    public string PartyRoom { get; set; } = ""; public bool PartyTell { get; set; }
    [JsonIgnore] public bool AnyStats => Stats || Fps || Clicks || Keys || Place;

    static GameLook? Good(GameLook? l) {
        if (l?.Shader == null || l.Crosshair == null) return null;
        if (!Shader.Looks.Contains(l.Shader.Look)) l.Shader.Look = "Off"; l.Shader.Strength = Math.Clamp(l.Shader.Strength, 0, 1); l.Crosshair = l.Crosshair.Checked(); l.Name ??= ""; return l;
    }
    public Extras Checked() {
        if (!Hud.Corners.Contains(Corner)) Corner = "topLeft"; if (Zoom is { } z && !Zooms.Contains(z)) Zoom = null; if (!Seasons.All.Contains(Season)) Season = null;
        Looks = (Looks ?? []).Where(l => RobloxLinks.ValidId(l.Key) == l.Key && Good(l.Value) != null).ToDictionary(); Normal = Good(Normal);
        Music = (Music ?? []).Where(m => m != null).Take(Songs.Most).ToList(); Volume = double.IsFinite(Volume) ? Math.Clamp(Volume, 0, 1) : .5;
        DiscordApp = Digits(DiscordApp); PartyRoom ??= ""; return this;
    }
    public static string Digits(string? text) => new([.. (text ?? "").Where(char.IsAsciiDigit).Take(20)]);
}

public static class PlayTime {
    public static string Text(double seconds) { var m = (int)(seconds / 60); return m < 1 ? "Under a minute" : m < 60 ? $"{m} min" : $"{m / 60} h {m % 60} min"; }
}

/// Counts how often something happened in the last second.
public sealed class Rate {
    readonly Queue<DateTime> all = []; readonly Lock gate = new();
    public void Add(DateTime at) { lock (gate) all.Enqueue(at); }
    public int Count(DateTime now) { lock (gate) { while (all.TryPeek(out var first) && now - first > TimeSpan.FromSeconds(1)) all.Dequeue(); return all.Count; } }
}

public static class Seasons {
    public const string Auto = "By date"; public static readonly string[] All = [Auto, "Snow", "Halloween", "Hearts", "Blossom"];
    /// What falls today, or nothing.
    public static string? On(string? pick, DateTime day) => pick != Auto ? pick : (day.Month, day.Day) switch { (12, _) or (1, <= 10) => "Snow", (10, >= 10) => "Halloween", (2, >= 7 and <= 14) => "Hearts", (4, _) => "Blossom", _ => null };
}

public static partial class ZoomRule {
    [GeneratedRegex(@"shoot|\bfps\b|sniper|\bguns?\b|battlegrounds|battle royale|arsenal", RegexOptions.IgnoreCase)] private static partial Regex Shooter();
    /// Zoom would be unfair in a shooter. Without a kind of game from Roblox, Nova can't tell, so then it says no.
    public static bool Allowed(RobloxPlace place) => !string.IsNullOrWhiteSpace(place.Genre) && !Shooter().IsMatch(place.Genre + " " + place.Name);
}

/// Your songs, in a list.
public static partial class Songs {
    public const int Most = 500; public static readonly string[] Endings = [".mp3", ".m4a", ".aac", ".wav", ".aif", ".aiff", ".flac", ".alac", ".ogg"];
    [GeneratedRegex(@"\d+")] private static partial Regex Number();
    /// Puts "2" before "10".
    static string Order(string file) => Number().Replace(Path.GetFileName(file).ToLowerInvariant(), m => m.Value.PadLeft(12, '0'));
    /// Adds files, and the songs inside of folders. Gives how many were new.
    public static int Add(List<string> list, IEnumerable<string> picked) {
        var found = picked.SelectMany(p => Directory.Exists(p) ? Directory.EnumerateFiles(p, "*", new EnumerationOptions { RecurseSubdirectories = true }) : [p]).Where(f => Endings.Contains(Path.GetExtension(f).ToLowerInvariant())).OrderBy(Order, StringComparer.Ordinal).ToList();
        var before = list.Count; foreach (var file in found) if (list.Count < Most && !list.Contains(file)) list.Add(file); return list.Count - before;
    }
}

/// Which city a server is in, from ipinfo.io.
public static class ServerPlace {
    /// Addresses at home or inside a company aren't on the internet.
    public static bool Open(string address) {
        if (address.Count(c => c == '.') != 3 || !IPAddress.TryParse(address, out var ip) || ip.GetAddressBytes() is not { Length: 4 } b) return false;
        return !(b[0] is 0 or 10 or 127 or >= 224 || b[0] == 172 && b[1] is >= 16 and <= 31 || b[0] == 192 && b[1] == 168 || b[0] == 169 && b[1] == 254 || b[0] == 100 && b[1] is >= 64 and <= 127);
    }
    // shortcut: only the countries where big games have servers. Others show their two letters, add them here when people see those.
    static readonly Dictionary<string, string> Countries = new() {
        ["US"] = "United States", ["CA"] = "Canada", ["MX"] = "Mexico", ["BR"] = "Brazil", ["AR"] = "Argentina", ["CL"] = "Chile", ["CO"] = "Colombia", ["PE"] = "Peru", ["GB"] = "United Kingdom", ["IE"] = "Ireland", ["DE"] = "Germany", ["FR"] = "France", ["NL"] = "Netherlands", ["BE"] = "Belgium",
        ["PL"] = "Poland", ["ES"] = "Spain", ["PT"] = "Portugal", ["IT"] = "Italy", ["SE"] = "Sweden", ["FI"] = "Finland", ["NO"] = "Norway", ["DK"] = "Denmark", ["CH"] = "Switzerland", ["AT"] = "Austria", ["TR"] = "Turkey", ["ZA"] = "South Africa", ["AE"] = "United Arab Emirates", ["SA"] = "Saudi Arabia", ["IL"] = "Israel",
        ["IN"] = "India", ["SG"] = "Singapore", ["HK"] = "Hong Kong", ["JP"] = "Japan", ["KR"] = "South Korea", ["TW"] = "Taiwan", ["TH"] = "Thailand", ["MY"] = "Malaysia", ["ID"] = "Indonesia", ["PH"] = "Philippines", ["VN"] = "Vietnam", ["AU"] = "Australia", ["NZ"] = "New Zealand"
    };
    public static string? Say(string? city, string? region, string? country) =>
        string.IsNullOrEmpty(country) ? null : string.Join(", ", new[] { city, country == "US" && region != city ? region : null, Countries.GetValueOrDefault(country, country) }.Where(p => !string.IsNullOrEmpty(p)));
}

/// Your look as a short text, the same on Mac and Windows. It only holds choices that come with Nova: no files, names, accounts or settings that need a permission.
public sealed record SetupCode {
    public sealed record Shade { public required string Shader { get; set; } public required double Strength { get; set; } }
    public sealed record Look { public required string Shape { get; set; } public required string Color { get; set; } public required double Size { get; set; } public required double Thickness { get; set; } public required bool Outline { get; set; } }
    public sealed record Cross { public required bool Enabled { get; set; } public required Look Look { get; set; } public required double Nudge { get; set; } }
    public Shade? Shader { get; set; } public Cross? Crosshair { get; set; } public Look? ShiftLock { get; set; }
    public string? Sky { get; set; } public string? Cursor { get; set; } public string? Emoji { get; set; } public bool? Plain { get; set; } public bool? Fps { get; set; } public string? Season { get; set; }

    const string Start = "NOVA1-";
    static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase, DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull };
    /// The Mac's names, in the order of Windows' own lists.
    static readonly string[] Skies = ["stars", "milkyWay", "galaxy", "purple", "ocean", "ember", "blackHole", "planet", "aurora", "sunset", "candy", "clear"];
    static string CursorId(string name) => char.ToLowerInvariant(name[0]) + name[1..].Replace(" ", "");
    static Look From(Crosshair c) => new() { Shape = c.Shape, Color = c.Color, Size = c.Size, Thickness = c.Thickness, Outline = c.Outline };
    static Crosshair To(Look l, bool on = false, double nudge = 0) => new Crosshair { Enabled = on, Shape = l.Shape, Color = l.Color, Size = l.Size, Thickness = l.Thickness, Outline = l.Outline, Nudge = nudge }.Checked();

    public static SetupCode Of(NovaState s) => new() {
        Shader = new() { Shader = s.Shader.Look, Strength = s.Shader.Strength }, Crosshair = new() { Enabled = s.Crosshair.Enabled, Look = From(s.Crosshair), Nudge = s.Crosshair.Nudge }, ShiftLock = s.Mods.ShiftLock is { } lockLook ? From(lockLook) : null,
        Sky = Array.IndexOf(Mods.Choices["sky"], s.Mods.Sky) is >= 0 and var sky ? Skies[sky] : null, Cursor = Mods.Choices["cursor"].Contains(s.Mods.Cursor) ? CursorId(s.Mods.Cursor) : null,
        Emoji = s.Mods.Emoji == Mods.Original ? null : s.Mods.Emoji, Plain = s.Mods.Plain ? true : null, Fps = s.Mods.Fps ? true : null, Season = s.Extras.Season
    };
    [JsonIgnore] public string Text {
        get {
            var small = new MemoryStream(); using (var zip = new DeflateStream(small, CompressionLevel.SmallestSize, true)) JsonSerializer.Serialize(zip, this, Json);
            return Start + Convert.ToBase64String(small.ToArray()).Replace('+', '-').Replace('/', '_').TrimEnd('=');
        }
    }
    /// Null when it isn't a code from Nova. Numbers outside of what the sliders allow are pulled back.
    public static SetupCode? Read(string? text) {
        text = text?.Trim() ?? ""; if (!text.StartsWith(Start) || text.Length >= 4000) return null;
        try {
            var code = text[Start.Length..].Replace('-', '+').Replace('_', '/'); code += new string('=', (4 - code.Length % 4) % 4);
            using var zip = new DeflateStream(new MemoryStream(Convert.FromBase64String(code)), CompressionMode.Decompress);
            var all = new byte[16384]; var size = zip.ReadAtLeast(all, all.Length, false); if (size == 0 || size == all.Length) return null; // A made-up code can't fill the memory.
            var s = JsonSerializer.Deserialize<SetupCode>(all.AsSpan(0, size), Json); if (s == null) return null;
            if (s.Shader is { } shade) { if (!Nova.Shader.Looks.Contains(shade.Shader)) return null; shade.Strength = Math.Clamp(shade.Strength, 0, 1); }
            if (s.Emoji != null && !EmojiFont.Styles.Contains(s.Emoji) || s.Season != null && !Seasons.All.Contains(s.Season)) return null;
            if (new[] { s.Crosshair?.Look, s.ShiftLock }.Any(l => l != null && !Nova.Crosshair.Shapes.Contains(l.Shape))) return null;
            if (!Skies.Contains(s.Sky)) s.Sky = null; if (Mods.Choices["cursor"].All(c => CursorId(c) != s.Cursor)) s.Cursor = null; return s;
        } catch (Exception e) when (e is FormatException or InvalidDataException or JsonException) { return null; }
    }
    public void Use(NovaState s) {
        s.Shader = Shader is { } shade ? new() { Look = shade.Shader, Strength = shade.Strength } : new(); s.Crosshair = Crosshair is { } c ? To(c.Look, c.Enabled, c.Nudge) : s.Crosshair with { Enabled = false };
        var mods = s.Mods; mods.ShiftLock = ShiftLock is { } l ? To(l) : null; mods.Sky = Sky == null ? Mods.Original : Mods.Choices["sky"][Array.IndexOf(Skies, Sky)];
        if (Mods.Choices["cursor"].FirstOrDefault(n => CursorId(n) == Cursor) is { } cursor) (mods.Cursor, mods.Tip) = (cursor, null); mods.Emoji = Emoji ?? Mods.Original; mods.Plain = Plain == true; mods.Fps = Fps == true; s.Extras.Season = Season;
    }
    [JsonIgnore] public string Summary {
        get {
            var all = new List<string>();
            if (Shader is { } s && s.Shader != "Off") all.Add(s.Shader + " shader"); if (Crosshair?.Enabled == true) all.Add(Crosshair.Look.Shape + " crosshair"); if (ShiftLock != null) all.Add("Shift Lock crosshair");
            if (Sky != null) all.Add(Mods.Choices["sky"][Array.IndexOf(Skies, Sky)] + " sky"); if (Cursor != null) all.Add(Mods.Choices["cursor"].First(n => CursorId(n) == Cursor) + " cursor"); if (Emoji != null) all.Add(Emoji + " emojis");
            if (Plain == true) all.Add("Plain textures"); if (Fps == true) all.Add("FPS mode"); if (Season != null) all.Add(Season == Seasons.Auto ? "Season by date" : Season + " season");
            return all.Count == 0 ? "Everything off" : string.Join(", ", all);
        }
    }
}

/// Brings a Nova chat into your game: it sends an invite there, and everyone in it gets a notification that lets them join.
public sealed class Party(Launcher nova) {
    public string Message { get; private set; } = ""; public bool Busy { get; private set; }
    readonly Dictionary<string, DateTime> told = [];
    public async Task Call() {
        var room = nova.State.Extras.PartyRoom;
        if (room == "") throw new NovaException("Pick a chat first."); if (nova.Playing == null) throw new NovaException("Join a game first. Then your party can join you.");
        var (link, game) = nova.Invite(); await Send($"Party! Join me in {game}", link, room);
    }
    /// Tells the chat which game you started, at most once in 20 minutes for each game.
    public async Task Joined((Joined Join, RobloxPlace Place) now, DateTime at) {
        var x = nova.State.Extras;
        if (!x.PartyTell || x.PartyRoom == "" || at - now.Join.Date >= TimeSpan.FromMinutes(2) || told.TryGetValue(now.Place.Root, out var last) && at - last <= TimeSpan.FromMinutes(20)) return; // Not for a game you were already in when Nova opened.
        told[now.Place.Root] = at; var (link, game) = Launcher.Invite(now); await Send($"I'm playing {game}", link, x.PartyRoom);
    }
    async Task Send(string text, string link, string room) {
        if (Busy) return;
        Busy = true;
        try { await nova.Alerts.SendInvite(room, text, link); Message = "Sent. They can join with one press."; }
        catch (Exception e) when (ChatAlerts.Offline(e)) { Message = "The invite wasn't sent. Check that you're signed in to Social, then try again."; }
        finally { Busy = false; }
        nova.Tell();
    }
}

public sealed partial class Launcher {
    public Party Party => party ??= new(this); Party? party;
    /// The city of the server you're in.
    public string? Where { get => where; set { if (where == value) return; where = value; Changed?.Invoke(); } } string? where;
    public void Tell() => Changed?.Invoke();

    /// A link into your game, and its name. Roblox only lets people start in a game's first place.
    public static (string Link, string Game) Invite((Joined Join, RobloxPlace Place) here) => (RobloxLinks.WebUrl(here.Place.Root) + (here.Join.Closed || here.Join.Place != here.Place.Root ? "" : "&gameInstanceId=" + here.Join.Server), here.Place.Name);
    /// The server you're in, or else the game you played last.
    public (string Link, string Game) Invite() => Playing is { } here ? Invite(here) : State.Games.Where(g => g.Played != null).MaxBy(g => g.Played) is { } recent ? (RobloxLinks.PageUrl(recent.Place), recent.Name) : ("", "");

    GameLook? before;
    GameLook LookNow(string name = "") => new() { Name = name, Shader = new() { Look = State.Shader.Look, Strength = State.Shader.Strength }, Crosshair = State.Crosshair with { } };
    void Apply(GameLook l) { State.Shader = new() { Look = l.Shader.Look, Strength = l.Shader.Strength }; State.Crosshair = l.Crosshair with { }; }
    /// Turns on a game's own look, and your normal one when you leave it.
    public void UseLook(string? root) {
        var x = State.Extras; var normal = x.Normal ?? LookNow(); before = root == null ? null : normal; var changed = x.Normal != null;
        if (changed) { Apply(normal); x.Normal = null; }
        if (root != null && x.Looks.TryGetValue(root, out var look)) { x.Normal = normal; Apply(look); changed = true; }
        if (changed) Save();
    }
    void SaveLook() {
        var place = Playing?.Place ?? throw new NovaException("Join a game first."); var x = State.Extras;
        if (x.Looks.Count >= 200 && !x.Looks.ContainsKey(place.Root)) throw new NovaException("Remove a look first."); x.Looks[place.Root] = LookNow(place.Name); x.Normal ??= before ?? LookNow();
    }
    public void AddPlayTime(string root, double seconds) { State.PlayTime[root] = State.PlayTime.GetValueOrDefault(root) + seconds; Save(); }

    JsonObject ExtrasShown() {
        var x = State.Extras; var all = JsonSerializer.SerializeToNode(x, NovaState.Json)!.AsObject(); all["songs"] = x.Music.Count; all.Remove("music"); all.Remove("normal");
        all["falling"] = Seasons.On(x.Season, DateTime.Now); all["where"] = Where; all["party"] = Party.Message; all["partyBusy"] = Party.Busy;
        all["rooms"] = new JsonArray([.. Alerts.Parties.Select(r => (JsonNode)new JsonObject { ["value"] = r.Id, ["name"] = r.Title })]); return all;
    }
    /// The Extras page. Gives false when it's for someone else.
    async Task<(bool Mine, JsonNode? Answer)> Extra(string action, JsonObject m) {
        var x = State.Extras;
        switch (action) {
            case "extras":
                x.Stats = Flag(m, "stats") ?? x.Stats; x.Fps = Flag(m, "fps") ?? x.Fps; x.Clicks = Flag(m, "clicks") ?? x.Clicks; x.Keys = Flag(m, "keys") ?? x.Keys; x.Place = Flag(m, "place") ?? x.Place; if (!x.Place) where = null;
                if (m.ContainsKey("corner")) x.Corner = OneOf(Hud.Corners, Text(m, "corner")); if (Number(m, "volume") is { } volume) x.Volume = Math.Clamp(volume, 0, 1);
                if (Number(m, "zoom") is { } zoom) x.Zoom = zoom == 0 ? null : Extras.Zooms.Contains(zoom) ? zoom : throw new NovaException("Pick one of the choices.");
                if (Text(m, "season") is { } season) x.Season = season == "" ? null : OneOf(Seasons.All, season);
                x.Discord = Flag(m, "discord") ?? x.Discord; if (Text(m, "discordApp") is { } app) x.DiscordApp = Extras.Digits(app);
                if (Text(m, "partyRoom") is { } room) x.PartyRoom = room == "" ? "" : OneOf(Alerts.Parties.Select(r => r.Id), room); x.PartyTell = (Flag(m, "partyTell") ?? x.PartyTell) && x.PartyRoom != "";
                break;
            case "saveLook": SaveLook(); break;
            case "removeLook": x.Looks.Remove(Text(m, "root") ?? ""); break;
            case "setupCopy": host.Copy(SetupCode.Of(State).Text); return (true, true);
            case "setupRead": return (true, (SetupCode.Read(Text(m, "text")) ?? throw new NovaException("That isn't a Nova setup code.")).Summary);
            case "setupUse": (SetupCode.Read(Text(m, "text")) ?? throw new NovaException("That isn't a Nova setup code.")).Use(State); break;
            case "partyRooms": await Alerts.FindParties(); return (true, true);
            case "partyCall": await Party.Call(); return (true, true);
            case "musicClear": x.Music.Clear(); break;
            case "moveSound": {
                var spot = OneOf(MoveSound.Spots.Keys, Text(m, "spot")); var name = OneOf([Mods.Original, .. Mods.Choices["sound"]], Text(m, "name"));
                if (name == Mods.Original) State.Mods.Sounds.Remove(spot); else State.Mods.Sounds[spot] = name; break;
            }
            default: return (false, null);
        }
        Save(); return (true, true);
    }
}
