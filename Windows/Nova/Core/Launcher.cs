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
}

/// Nova's settings and everything its pages can ask for.
public sealed partial class Launcher(string folder, IHost host) {
    // The chat server every copy of Nova uses. Its key is meant to be public: on its own it can't read anything.
    const string ChatServer = "https://wlguqldjjhqtaqmtxxwp.supabase.co", ChatKey = "sb_publishable_zdowBNkUjcV-hwVJaMXzug_BJCOf0o_";
    /// Other people's words show up on the chat page, so it can't ask for anything else.
    public static readonly HashSet<string> ChatActions = ["config", "saveClaim", "avatars", "readSession", "saveSession", "openInvite", "context"];
    static readonly Dictionary<string, string> Sites = new() {
        ["discord"] = "https://discord.gg/7xUmVG25HU", ["github"] = "https://github.com/timmy100962/nova-roblox-launcher", ["roblox"] = "https://www.roblox.com/download"
    };
    public NovaState State { get; } = NovaState.Load(folder);
    public event Action? Changed;
    string claim = "";
    [GeneratedRegex("^[A-Za-z0-9_-]{43}$")] private static partial Regex Session();

    public void Save() { State.Save(folder); Changed?.Invoke(); }
    public JsonObject Snapshot() {
        State.Daily.Turn(DateTime.Now);
        var all = JsonSerializer.SerializeToNode(State, NovaState.Json)!.AsObject();
        all["daily"]!["puzzles"] = new JsonArray([.. DailySet.Today(DateTime.Now).Select(p => (JsonNode)new JsonObject { ["title"] = p.Title, ["prompt"] = p.Prompt, ["hint"] = p.Hint })]);
        all["options"] = JsonSerializer.SerializeToNode(new { themes = Theme.BuiltIn, looks = Shader.Looks, styles = Home.Styles, speeds = Circle.Speeds.Keys, times = Circle.Times, mods = Mods.Choices, regions = Region.All }, NovaState.Json);
        all["live"] = host.Status();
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
            case "regionLookup": State.RegionLookup = Flag(m, "on") == true; break;
            case "join": case "saveServer": {
                var link = RobloxLinks.ServerUrl(Text(m, "place"), Text(m, "server")) ?? throw new NovaException("Invalid server information.");
                var spot = new Bookmark { Place = RobloxLinks.ValidId(Text(m, "place"))!, Server = Text(m, "server")!, Name = Short(Text(m, "name"), 70), Date = DateTime.UtcNow };
                bool Same(Bookmark b) => b.Place == spot.Place && b.Server == spot.Server;
                if (action == "saveServer") {
                    if (State.Saved.RemoveAll(Same) == 0) State.Saved.Insert(0, spot);
                    if (State.Saved.Count > 30) State.Saved.RemoveRange(30, State.Saved.Count - 30);
                    break;
                }
                if (!host.HasRoblox) throw new NovaException("Install Roblox first, then join.");
                Open(link);
                State.LastServer = spot; State.History.RemoveAll(Same); State.History.Insert(0, spot);
                if (State.History.Count > 12) State.History.RemoveRange(12, State.History.Count - 12);
                foreach (var game in State.Games.Where(g => g.Place == spot.Place)) game.Played = DateTime.UtcNow;
                break;
            }

            case "shader":
                if (m.ContainsKey("look")) State.Shader.Look = OneOf(Shader.Looks, Text(m, "look"));
                if (Number(m, "strength") is { } strength) State.Shader.Strength = Math.Clamp(strength, 0, 1);
                break;
            case "home":
                if (m.ContainsKey("style")) State.Home.Style = OneOf(Home.Styles, Text(m, "style"));
                if (m.ContainsKey("color")) State.Home.Color = Color(Text(m, "color"));
                if (m.ContainsKey("second")) State.Home.Second = Color(Text(m, "second"));
                break;
            case "mods":
                foreach (var (kind, names) in Mods.Choices) if (m.ContainsKey(kind)) State.Mods.Set(kind, OneOf([Mods.Original, .. names], Text(m, kind)));
                break;
            case "circle":
                if (m.ContainsKey("speed")) State.Circle.Speed = OneOf(Circle.Speeds.Keys, Text(m, "speed"));
                if (m.ContainsKey("minutes")) State.Circle.Minutes = Circle.Times.Contains((int)(Number(m, "minutes") ?? 0)) ? (int)Number(m, "minutes")! : throw new NovaException("Pick one of the choices.");
                break;
            case "hud":
                if (m.ContainsKey("corner")) State.Hud.Corner = OneOf(Hud.Corners, Text(m, "corner"));
                State.Hud.Enabled = Flag(m, "enabled") ?? State.Hud.Enabled; State.Hud.Open = Flag(m, "open") ?? State.Hud.Open;
                break;
            case "theme": {
                if (Text(m, "name") is { } name) { State.Theme = Theme.BuiltIn.FirstOrDefault(t => t.Name == name) ?? throw new NovaException("Unknown theme."); break; }
                var t = State.Theme;
                State.Theme = new() { Name = "My colors", Accent = Color(Text(m, "accent") ?? t.Accent), Second = Color(Text(m, "second") ?? t.Second), Background = Color(Text(m, "background") ?? t.Background), Surface = t.Surface };
                break;
            }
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
            case "config": return new JsonObject { ["base"] = ChatServer + "/functions/v1/nova-social", ["key"] = ChatKey, ["compact"] = Flag(m, "compact") == true, ["profile"] = "", ["claim"] = claim };
            case "saveClaim": claim = Short(Text(m, "claim"), 2000); return true;
            case "readSession": return new JsonObject { ["token"] = host.ReadSecret() };
            case "saveSession":
                var token = Text(m, "token") ?? "";
                if (token != "" && !Session().IsMatch(token)) throw new NovaException("Could not save the chat login.");
                host.WriteSecret(token); return true;
            case "openInvite": Open(RobloxLinks.Invite(Text(m, "url")) ?? throw new NovaException("Invalid Roblox invite.")); return true;
            case "context":
                return new JsonObject { ["invite"] = State.LastServer is { } last ? $"{RobloxLinks.WebUrl(last.Place)}&gameInstanceId={last.Server}"
                    : State.Games.Where(g => g.Played != null).MaxBy(g => g.Played) is { } recent ? RobloxLinks.PageUrl(recent.Place) : "" };

            default: return await host.Handle(action, m);
        }
        Save();
        return true;
    }
}
