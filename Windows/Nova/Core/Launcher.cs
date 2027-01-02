using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Nova;

/// What only Windows can do. Tests pretend to be it.
public interface IHost {
    bool HasRoblox { get; }
    bool Open(string link);
    /// The chat login, encrypted for this Windows account.
    string ReadSecret();
    void WriteSecret(string value);
    Task<JsonNode?> Handle(string action, JsonObject message);
    JsonObject Status();
    /// Where the Roblox you installed is.
    string? RobloxFolder { get; }
    /// How wide or high a PNG or JPG is, whichever is more, and its RGBA pixels as a square.
    int PictureSide(byte[] picture);
    byte[] PictureSquare(byte[] picture, int side);
    /// Keeps a copy of your own font.
    void KeepFont(string file);
    /// Shows a notification for a new chat message.
    void Notify(ChatNews news) { }
    /// Shows any other notification. Clicking it opens one of Nova's pages.
    void Notice(string title, string text, string page) { }
    /// Puts text on the clipboard.
    void Copy(string text) { }
    /// Whether you can see the chat on this page: the big window's, or the one on the game.
    bool Looking(string page) => true;
}

/// Nova's settings and everything its pages can ask for.
public sealed partial class Launcher(string folder, IHost host) {
    // The chat server every copy of Nova uses. Its key is meant to be public: on its own it can't read anything.
    internal const string ChatServer = "https://wlguqldjjhqtaqmtxxwp.supabase.co", ChatKey = "sb_publishable_zdowBNkUjcV-hwVJaMXzug_BJCOf0o_";
    /// Other people's words show up on the chat page, so it can't ask for anything else.
    public static readonly HashSet<string> ChatActions = ["config", "saveClaim", "avatars", "readSession", "saveSession", "openInvite", "context", "rooms", "joinServer", "share"];
    static readonly Dictionary<string, string> Sites = new() {
        ["discord"] = "https://discord.gg/7xUmVG25HU", ["release"] = "https://github.com/timmy100962/nova-roblox-launcher/releases/latest", ["github"] = "https://github.com/timmy100962/nova-roblox-launcher", ["roblox"] = "https://www.roblox.com/download",
        ["gamebanana"] = "https://gamebanana.com/games/2879", ["fonts"] = "https://fonts.google.com/", ["art"] = "https://opengameart.org/", ["kenney"] = "https://kenney.nl/assets", ["freesound"] = "https://freesound.org/", ["links"] = "https://create.roblox.com/docs/production/promotion/deeplinks"
    };
    public NovaState State { get; } = NovaState.Load(folder);
    public Shop Shop { get; } = new(folder, host);
    public event Action? Changed;
    string claim = "";
    /// New chat messages, and the chat that the chat page opens with.
    public ChatAlerts Alerts => alerts ??= new(this, host); ChatAlerts? alerts;
    public string ChatRoom { get; set; } = "";
    public Updates Updates => updates ??= new(this, host); Updates? updates;
    [GeneratedRegex("^[A-Za-z0-9_-]{43}$")] private static partial Regex Session();

    public void Save() { State.Save(folder); Changed?.Invoke(); }
    public JsonObject Snapshot() {
        State.Daily.Turn(DateTime.Now);
        var all = JsonSerializer.SerializeToNode(State, NovaState.Json)!.AsObject();
        all["daily"]!["puzzles"] = new JsonArray([.. DailySet.Today(DateTime.Now).Select(p => (JsonNode)new JsonObject { ["title"] = p.Title, ["prompt"] = p.Prompt, ["hint"] = p.Hint })]);
        all["options"] = JsonSerializer.SerializeToNode(new { themes = Theme.BuiltIn, looks = Shader.Looks, styles = Home.Styles, navs = Layout.Navs, speeds = Circle.Speeds.Keys, times = Circle.Times, mods = Mods.Choices, openings = Opening.Styles, shapes = Crosshair.Shapes, regions = Region.All, fontTips = FontTip.All, emojis = EmojiFont.Styles, moves = MoveSound.Spots, zooms = Extras.Zooms, seasons = Seasons.All }, NovaState.Json);
        all["packs"] = JsonSerializer.SerializeToNode(Shop.Packs.Select(p => new { p.Id, p.Name, p.Kinds, p.Credit, page = GameBanana.PageId(p.Credit), on = State.Mods.Packs.Contains(p.Id) }), NovaState.Json);
        all["shop"] = JsonSerializer.SerializeToNode(new { Shop.Message, Shop.Busy, choices = Shop.Choices.Select(c => new { c.Name, c.Detail }) }, NovaState.Json);
        all["fonts"] = JsonSerializer.SerializeToNode(Shop.Fonts);
        all["playing"] = Playing is { } now ? new JsonObject { ["name"] = now.Place.Name, ["place"] = now.Place.Root } : null;
        all["extras"] = ExtrasShown(); all["unread"] = Alerts.Total; all.Remove("chatMarks"); all["openingPage"] = Opening.Page(State, true);
        all["live"] = host.Status(); all["update"] = Updates.Newest;
        return all;
    }

    static string? Text(JsonObject m, string key) => m[key] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;
    static bool? Flag(JsonObject m, string key) => m[key] is JsonValue v && v.TryGetValue<bool>(out var b) ? b : null;
    static double? Number(JsonObject m, string key) => m[key] is JsonValue v && v.GetValueKind() == JsonValueKind.Number ? v.Deserialize<double>() : null;
    static string OneOf(IEnumerable<string> options, string? value) => value != null && options.Contains(value) ? value : throw new NovaException("Pick one of the choices.");
    static string Place(JsonObject m) => RobloxLinks.PlaceId(Text(m, "place")) ?? throw new NovaException("Enter a place ID or a Roblox game link.");
    static string Color(string? value) => NovaState.Color(value) ?? throw new NovaException("Enter a color like #9B7BFF.");
    static string Short(string? text, int most) { var s = (text ?? "").Trim(); return s.Length > most ? s[..most] : s; }
    Game Find(JsonObject m) => State.Games.FirstOrDefault(g => g.Id.ToString() == Text(m, "id")) ?? throw new NovaException("That game is no longer in your library.");
    void Open(string link) { if (!host.Open(link)) throw new NovaException("Could not open Roblox."); }

    /// Turns a mod on, and off what it would clash with.
    void Use(Pack pack) {
        var mods = State.Mods; mods.Packs.RemoveAll(id => id == pack.Id || pack.OnlySky && Shop.Packs.Any(p => p.Id == id && p.OnlySky)); mods.Packs.Add(pack.Id);
        if (pack.Has("/sky512_")) mods.Sky = Mods.Original; if (pack.Has("/ArrowCursor.png")) mods.Cursor = Mods.Original; if (pack.Has("/MouseLockedCursor.png")) mods.ShiftLock = null;
    }
    /// Your own font and the ones from DaFont can be picked once they are here.
    string[] Mine(string kind) => kind != "font" ? [] : State.OwnFont != "" ? [Mods.Own, .. Shop.Fonts] : Shop.Fonts;
    /// Gets the fonts from DaFont that aren't here yet, without touching your picks. What doesn't work is tried again the next time Nova opens.
    public async Task GetFonts() {
        foreach (var tip in FontTip.All.Where(t => FontTip.Kept(folder, t.Name) == null)) {
            try { await Task.Run(() => Shop.Fetch(tip)); } catch (Exception e) when (e is NovaException or IOException or HttpRequestException or OperationCanceledException or InvalidDataException or UnauthorizedAccessException) { continue; }
            Changed?.Invoke();
        }
    }
    public JsonNode Got(Pack? pack) { if (pack != null) Use(pack); if (Shop.Font is { } font) { host.KeepFont(font.File); State.OwnFont = ModFiles.Title(font.Name); State.Mods.Font = Mods.Own; } Save(); return pack != null; }

    /// The game you're in.
    public (Joined Join, RobloxPlace Place)? Playing { get => playing; set { if (playing == value) return; playing = value; Changed?.Invoke(); } }
    (Joined Join, RobloxPlace Place)? playing;
    void Remember(Bookmark spot) {
        State.LastServer = spot; State.History.RemoveAll(b => b.Place == spot.Place && b.Server == spot.Server); State.History.Insert(0, spot);
        if (State.History.Count > 12) State.History.RemoveRange(12, State.History.Count - 12);
    }
    /// Puts a game on top of your played games.
    public void Played(Joined join, RobloxPlace place) {
        if (!(State.PlayedUntil > join.Date)) State.PlayedUntil = join.Date;
        if (State.Games.Find(g => g.Place == place.Root || g.Place == join.Place) is { } game) { if (!(game.Played > join.Date)) game.Played = join.Date; }
        else {
            State.Games.Add(new() { Name = place.Name, Place = place.Root, Played = join.Date, Seen = true });
            // The oldest ones that Nova added by itself make room.
            foreach (var old in State.Games.Where(g => g.Seen && !g.Favorite).OrderByDescending(g => g.Played).Skip(40).ToList()) State.Games.Remove(old);
        }
        if (!join.Closed && join.Place == place.Root) Remember(new() { Place = join.Place, Server = join.Server, Name = place.Name, Date = join.Date });
        Save();
    }

    public async Task<JsonNode?> Handle(JsonObject m) {
        var action = Text(m, "action") ?? "";
        switch (action) {
            case "state": return Snapshot();
            case "icons": case "avatars":
                return JsonSerializer.SerializeToNode(await Web.Images((m["ids"] as JsonArray ?? []).OfType<JsonValue>().Select(v => v.TryGetValue<string>(out var s) ? s : ""), action == "avatars"));

            case "play": {
                var game = Find(m);
                Open(game.Link ?? (host.HasRoblox ? RobloxLinks.GameUrl(game.Place) : RobloxLinks.WebUrl(game.Place)));
                game.Played = DateTime.UtcNow; break;
            }
            case "openPage": Open(RobloxLinks.PageUrl(Find(m).Place)); return true;
            case "open": Open(Sites.GetValueOrDefault(Text(m, "what") ?? "") ?? throw new NovaException("Unknown page.")); return true;
            case "favorite": { var game = Find(m); game.Favorite = !game.Favorite; break; }
            case "deleteGame": State.Games.Remove(Find(m)); break;
            case "saveGame": {
                var place = Place(m); var editing = Text(m, "id") != null ? Find(m) : null; var link = Text(m, "link")?.Trim();
                if (State.Games.Any(g => g.Place == place && g != editing)) throw new NovaException("This game is already in your library.");
                if (link is "") link = null;
                if (link != null) link = RobloxLinks.PrivateUrl(link) ?? throw new NovaException("Use a valid Roblox private-server link.");
                var game = editing ?? new Game { Favorite = true };
                (game.Name, game.Place, game.Link) = (Short(Text(m, "name"), 70) is { Length: > 0 } name ? name : "Place " + place, place, link);
                if (editing == null) State.Games.Insert(0, game);
                break;
            }

            case "servers": { var place = Place(m); var page = await Web.Servers(place, Text(m, "cursor")); return JsonSerializer.SerializeToNode(new { place, servers = page.Data, cursor = page.NextPageCursor }, NovaState.Json); }
            case "regional":
                if (!State.RegionLookup) throw new NovaException("Turn on region lookup first.");
                { var place = Place(m); return JsonSerializer.SerializeToNode(new { place, servers = await Web.Regional(place, OneOf(Region.All, Text(m, "region"))) }, NovaState.Json); }
            case "verify": State.Verify.On = Flag(m, "on") ?? State.Verify.On; if (Text(m, "name") is { } shownName) State.Verify.Name = Short(shownName, 30); if (Text(m, "shownName") is { } cover) State.Verify.ShownName = Short(cover, 30);
                if (Text(m, "robux") is { } robux) State.Verify.Robux = Short(robux, 20); if (Text(m, "shownRobux") is { } more) State.Verify.ShownRobux = Short(more, 20); break;
            case "opening": State.Opening = OneOf(Opening.Styles, Text(m, "style")); break;
            case "chatNotices": State.ChatNotices = Flag(m, "on") == true; break;
            case "share": State.ShareGame = Flag(m, "on") == true; Save(); await Alerts.Share(); return true;
            case "copyUpdate": host.Copy(Updates.Command); return true;
            case "updateChecks": State.UpdateChecks = Flag(m, "on") == true; Save(); await Updates.Tick(); return true;
            case "regionLookup": State.RegionLookup = Flag(m, "on") == true; break;
            case "join": case "joinServer": case "saveServer": {
                var link = RobloxLinks.ServerUrl(Text(m, "place"), Text(m, "server")) ?? throw new NovaException("Invalid server information.");
                var spot = new Bookmark { Place = RobloxLinks.ValidId(Text(m, "place"))!, Server = Text(m, "server")!, Name = Short(Text(m, "name") ?? Text(m, "game"), 70), Date = DateTime.UtcNow };
                bool Same(Bookmark b) => b.Place == spot.Place && b.Server == spot.Server;
                if (action == "saveServer") {
                    if (State.Saved.RemoveAll(Same) == 0) State.Saved.Insert(0, spot);
                    if (State.Saved.Count > 30) State.Saved.RemoveRange(30, State.Saved.Count - 30);
                    break;
                }
                if (!host.HasRoblox) throw new NovaException("Install Roblox first, then join.");
                Open(link);
                Remember(spot);
                foreach (var game in State.Games.Where(g => g.Place == spot.Place)) game.Played = DateTime.UtcNow;
                break;
            }

            case "shader":
                if (m.ContainsKey("look")) State.Shader.Look = OneOf(Shader.Looks, Text(m, "look"));
                if (Number(m, "strength") is { } strength) State.Shader.Strength = Math.Clamp(strength, 0, 1);
                break;
            case "home": case "window": case "loading": {
                var home = action == "home" ? State.Home : action == "window" ? State.Window : State.Mods.Loading;
                if (m.ContainsKey("style")) home.Style = OneOf(Home.Styles, Text(m, "style"));
                if (m.ContainsKey("color")) home.Color = Color(Text(m, "color"));
                if (m.ContainsKey("second")) home.Second = Color(Text(m, "second"));
                break;
            }
            case "mods":
                foreach (var (kind, names) in Mods.Choices) if (m.ContainsKey(kind)) State.Mods.Set(kind, OneOf(kind == "cursor" ? [Mods.Original, Mods.Colored, Mods.Drawn, .. names] : [Mods.Original, .. Mine(kind), .. names], Text(m, kind)));
                if (Text(m, "sky") is { } sky && sky != Mods.Original) State.Mods.Packs.RemoveAll(id => Shop.Packs.Any(p => p.Id == id && p.Has("/sky512_") && p.OnlySky)); // One sky at a time.
                if (m.ContainsKey("cursor")) { State.Mods.Tip = null; State.Mods.Aim = State.Mods.Cursor == Mods.Drawn ? State.Crosshair with { } : null; }
                if (m.ContainsKey("sound")) State.Mods.Target = State.Mods.Sound == "Brick Clatter" ? "oof.ogg" : "ouch.ogg"; // The brick is meant for the old death sound.
                if (m.ContainsKey("target")) State.Mods.Target = OneOf(Mods.Targets, Text(m, "target"));
                if (m.ContainsKey("arrow")) (State.Mods.Arrow, State.Mods.Cursor, State.Mods.Tip) = (Color(Text(m, "arrow")), Mods.Colored, null);
                if (m.ContainsKey("quality")) State.Mods.Quality = Mods.Qualities.Contains((int)(Number(m, "quality") ?? -9)) ? (int)Number(m, "quality")! : throw new NovaException("Pick one of the choices.");
                if (m.ContainsKey("smooth")) State.Mods.Smooth = Mods.Smooths.Contains((int)(Number(m, "smooth") ?? -9)) ? (int)Number(m, "smooth")! : throw new NovaException("Pick one of the choices.");
                State.Mods.Tip = Flag(m, "tip") ?? State.Mods.Tip; State.Mods.Fps = Flag(m, "fps") ?? State.Mods.Fps; State.Mods.Plain = Flag(m, "plain") ?? State.Mods.Plain; if (m.ContainsKey("emoji")) State.Mods.Emoji = OneOf([Mods.Original, .. EmojiFont.Styles], Text(m, "emoji"));
                if (Flag(m, "shiftLock") is { } locked) State.Mods.ShiftLock = locked ? State.Crosshair with { } : null;
                break;
            case "crosshair": {
                var c = State.Crosshair; if (m.ContainsKey("shape")) OneOf(Crosshair.Shapes, Text(m, "shape"));
                State.Crosshair = new Crosshair { Enabled = Flag(m, "enabled") ?? c.Enabled, Shape = Text(m, "shape") ?? c.Shape, Color = m.ContainsKey("color") ? Color(Text(m, "color")) : c.Color, Size = Number(m, "size") ?? c.Size, Thickness = Number(m, "thickness") ?? c.Thickness, Outline = Flag(m, "outline") ?? c.Outline, Nudge = Number(m, "nudge") ?? c.Nudge }.Checked();
                break;
            }
            case "modFind": return Got(await Shop.Find(Text(m, "link")));
            case "fontGet": { var tip = FontTip.All.FirstOrDefault(t => t.Id == Text(m, "id")) ?? throw new NovaException("Unknown font."); await Shop.Get(tip); if (Shop.Font != null) State.Mods.Font = tip.Name; break; }
            case "modPick": return Got(await Shop.Pick((int)(Number(m, "index") ?? -1)));
            case "pack": {
                var pack = Shop.Packs.FirstOrDefault(p => p.Id == Text(m, "id")) ?? throw new NovaException("That mod is no longer there.");
                if (Flag(m, "on") == true) { Use(pack); break; }
                State.Mods.Packs.Remove(pack.Id); if (Flag(m, "delete") == true) Shop.Remove(pack.Id);
                break;
            }
            case "circle":
                if (m.ContainsKey("speed")) State.Circle.Speed = OneOf(Circle.Speeds.Keys, Text(m, "speed"));
                if (m.ContainsKey("minutes")) State.Circle.Minutes = Circle.Times.Contains((int)(Number(m, "minutes") ?? 0)) ? (int)Number(m, "minutes")! : throw new NovaException("Pick one of the choices.");
                break;
            case "hud": case "chat": {
                var hud = action == "hud" ? State.Hud : State.Chat;
                if (m.ContainsKey("corner")) { hud.Corner = OneOf(Hud.Corners, Text(m, "corner")); hud.X = hud.Y = null; }
                if (Flag(m, "reset") == true) hud.X = hud.Y = null;
                hud.Enabled = Flag(m, "enabled") ?? hud.Enabled; hud.Open = Flag(m, "open") ?? hud.Open;
                break;
            }
            case "theme": {
                if (Text(m, "name") is { } name) { State.Theme = (Theme.BuiltIn.FirstOrDefault(t => t.Name == name) ?? throw new NovaException("Unknown theme.")) with { Font = State.Theme.Font }; break; }
                if (Text(m, "font") is { } font) { State.Theme.Font = OneOf(["", .. Mine("font"), .. Mods.Choices["font"]], font); break; }
                var t = State.Theme;
                State.Theme = new() { Name = "My colors", Accent = Color(Text(m, "accent") ?? t.Accent), Second = Color(Text(m, "second") ?? t.Second), Background = Color(Text(m, "background") ?? t.Background), Surface = Color(Text(m, "surface") ?? t.Surface), Font = t.Font };
                break;
            }
            case "layout": {
                var l = State.Layout; if (m.ContainsKey("nav")) l.Nav = OneOf(Layout.Navs, Text(m, "nav"));
                l.List = Flag(m, "list") ?? l.List; l.Compact = Flag(m, "compactCards") ?? l.Compact; l.Pictures = Flag(m, "pictures") ?? l.Pictures; break;
            }
            case "resetLook": State.Theme = new(); State.Layout = new(); State.Window = new(); break;
            case "note": {
                if (Text(m, "id") is not { } id) {
                    if (Short(Text(m, "text"), 300) is not { Length: > 0 } text) return true;
                    if (State.Notes.Count >= 100) throw new NovaException("Delete some notes first.");
                    State.Notes.Insert(0, new() { Text = text }); break;
                }
                var note = State.Notes.FirstOrDefault(n => n.Id.ToString() == id);
                if (note == null) break;
                if (Flag(m, "delete") == true) State.Notes.Remove(note); else note.Done = Flag(m, "done") ?? note.Done;
                break;
            }
            case "daily": {
                var now = DateTime.Now; var index = (int)(Number(m, "index") ?? -1); var puzzles = DailySet.Today(now);
                if (index is < 0 or > 2 || !string.Equals(puzzles[index].Answer, Text(m, "guess")?.Trim(), StringComparison.OrdinalIgnoreCase)) return false;
                State.Daily.Finish(index, now); break;
            }

            // The chat page.
            case "config": {
                var compact = Flag(m, "compact") == true; var first = compact ? "" : ChatRoom; if (!compact) ChatRoom = "";
                return new JsonObject { ["base"] = ChatServer + "/functions/v1/nova-social", ["key"] = ChatKey, ["compact"] = compact, ["profile"] = first, ["claim"] = claim, ["share"] = State.ShareGame, ["read"] = new JsonObject((State.ChatMarks ?? []).Select(r => KeyValuePair.Create(r.Key, (JsonNode?)r.Value.Id))) };
            }
            case "rooms": {
                // A chat behind another app's window isn't read yet.
                var seen = m["seen"] is JsonObject s && Text(s, "room") is { } room && Text(s, "id") is { } last && host.Looking(Text(m, "from") ?? "") ? (room, new ChatMark(last, Text(s, "at"))) : ((string, ChatMark)?)null;
                if (Text(m, "me") is { } me) await Alerts.Told([.. (m["rooms"] as JsonArray ?? []).Take(200).Select(ChatAlerts.Room).OfType<ChatRoom>()], me, seen);
                return true;
            }
            case "saveClaim": claim = Short(Text(m, "claim"), 2000); return true;
            case "readSession": return new JsonObject { ["token"] = host.ReadSecret() };
            case "saveSession":
                var token = Text(m, "token") ?? "";
                if (token != "" && !Session().IsMatch(token)) throw new NovaException("Could not save the chat login.");
                host.WriteSecret(token); Alerts.SignedIn(token != ""); return true;
            case "openInvite": Open(RobloxLinks.Invite(Text(m, "url")) ?? throw new NovaException("Invalid Roblox invite.")); return true;
            case "context":
                var (invite, inGame) = Invite(); return new JsonObject { ["invite"] = invite, ["game"] = inGame };

            default: { var (mine, answer) = await Extra(action, m); return mine ? answer : await host.Handle(action, m); }
        }
        Save();
        return true;
    }
}
