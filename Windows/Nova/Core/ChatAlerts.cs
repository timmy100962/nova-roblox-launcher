using System.Net;
using System.Net.Http.Json;
using System.Text.Json.Nodes;

namespace Nova;

/// The newest message you read in a chat.
public sealed record ChatMark(string Id, string? At = null);
public sealed record ChatRoom(string Id, string Kind, string? Name, string? Last);
public sealed record ChatNews(string Room, string Title, string Place, string Text, string? Invite = null);

/// Counts the chat messages you haven't read, and shows a notification for a new one. The same rules as in the Mac's ChatAlerts.swift.
/// The chat page tells it what's new while it's open. Otherwise it asks the server itself.
public sealed class ChatAlerts(Launcher nova, IHost host) {
    static readonly HttpClient Client = new(new SocketsHttpHandler { UseCookies = false, AllowAutoRedirect = false, AutomaticDecompression = DecompressionMethods.All }) { Timeout = TimeSpan.FromSeconds(18), MaxResponseContentBufferSize = 4_000_000 };
    /// How it gets something from the chat server: an address, and a room when it wants that room's messages. Tests bring their own.
    public Func<string, string?, Task<JsonNode?>>? Load { get; set; }
    public Dictionary<string, int> Counts { get; private set; } = [];
    public int Total => Counts.Values.Sum();
    /// The newest message that was looked at in each room, so nothing is fetched or shown twice. Nothing until the first look.
    Dictionary<string, string>? known; DateTime told; int run; bool signedOut; Task work = Task.CompletedTask;

    /// How it tells the chat server something. Tests bring their own.
    public Func<string, object, Task>? Post { get; set; }
    (Joined Join, DateTime At)? shared; public TimeSpan ShareWait { get; set; } = TimeSpan.FromMinutes(1); DateTime shareFrom, shareRetry; bool sharing;
    /// Lets people in Nova Chat join the public server you're in. The first time it says so, and waits a minute, so you can turn it off before anyone sees it.
    /// The server forgets it after five minutes, so Nova says it again every two.
    public async Task Share() {
        if (sharing || signedOut) return;
        var now = nova.State.ShareGame && nova.Playing is { } p && !p.Join.Closed && p.Join.Place == p.Place.Root ? p : ((Joined Join, RobloxPlace Place)?)null;
        if (now == null && shared == null || now is { } same && shared is { } old && old.Join.Server == same.Join.Server && DateTime.UtcNow - old.At < TimeSpan.FromMinutes(2) || now != null && DateTime.UtcNow < shareRetry) return;
        if (now != null && Post == null && host.ReadSecret() == "") return;
        if (now != null && !nova.State.ShareTold) {
            nova.State.ShareTold = true; shareFrom = DateTime.UtcNow + ShareWait; nova.Save();
            host.Notice("People in Nova Chat can join you", "They see your game and get a Join button when you're in a public server. You can turn this off in Settings.", "settings");
        }
        if (now != null && DateTime.UtcNow < shareFrom) return;
        sharing = true;
        try { await Send("playing", now is { } n ? new { place = n.Join.Place, server = n.Join.Server, game = n.Place.Name } : new { }); shared = now is { } s ? (s.Join, DateTime.UtcNow) : null; }
        catch (Exception e) when (Offline(e)) { shareRetry = DateTime.UtcNow.AddMinutes(e is HttpRequestException { StatusCode: HttpStatusCode.NotFound } ? 60 : 1); if (now == null) shared = null; } // An older chat server doesn't have this yet.
        finally { sharing = false; }
    }
    /// Your private chats and groups, for a party.
    public IReadOnlyList<(string Id, string Title)> Parties { get; private set; } = [];
    void Keep(JsonNode sync) {
        var me = Text(sync["me"]?["id"]); var all = (sync["rooms"] as JsonArray ?? []).OfType<JsonObject>().Where(r => Text(r["id"]) != null && Text(r["status"]) != "pending")
            .Select(r => (Text(r["id"])!, Text(r["kind"]) == "dm" ? Text((r["people"] as JsonArray)?.FirstOrDefault(p => Text(p?["id"]) != me)?["display"]) ?? "Private chat" : Text(r["name"]) ?? "Group")).ToList();
        if (all.SequenceEqual(Parties)) return; Parties = all; nova.Tell();
    }
    public async Task FindParties() { var mine = run; try { if (await Get("sync", null) is { } sync && mine == run) Keep(sync); } catch (Exception e) when (Offline(e)) { } }
    /// A name that the chat doesn't allow would stop the whole message, so then it goes without.
    public async Task SendInvite(string room, string text, string link) {
        if (RobloxLinks.Invite(link) == null && RobloxLinks.PlaceId(link) == null || Post == null && host.ReadSecret() == "") throw new HttpRequestException("no login");
        try { await Send("message", new { room, text, invite = link }); } catch (HttpRequestException e) when (e.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity) { await Send("message", new { room, text = "Game invite", invite = link }); }
    }
    async Task Send(string path, object body) {
        if (Post != null) { await Post(path, body); return; }
        var token = host.ReadSecret(); if (token == "") return;
        using var ask = new HttpRequestMessage(HttpMethod.Post, $"{Launcher.ChatServer}/functions/v1/nova-social/api/{path}") { Content = JsonContent.Create(body, body.GetType()) }; ask.Headers.Add("apikey", Launcher.ChatKey); ask.Headers.Add("x-nova-session", token);
        using var reply = await Client.SendAsync(ask); reply.EnsureSuccessStatusCode();
    }

    /// Someone else signed in, or nobody did.
    public void SignedIn(bool someone) { shared = null; shareRetry = default; run++; known = null; told = default; signedOut = !someone; Counts = []; Parties = []; if (!someone) { nova.State.ChatMarks = null; nova.State.Extras.PartyRoom = ""; nova.State.Extras.PartyTell = false; } nova.Save(); }
    /// shortcut: looks every 30 seconds, and less often when nobody is at the PC, because the free server allows 500,000 calls a month. Use Supabase Realtime when that gets too slow or too much.
    public async Task Tick(bool away) {
        if (signedOut || DateTime.UtcNow - told < TimeSpan.FromSeconds(away ? 180 : 29)) return;
        told = DateTime.UtcNow; var mine = run;
        try {
            var sync = await Get("sync", null);
            if (mine == run && sync != null) Keep(sync); if (mine == run && sync != null) await Take([.. new[] { sync["global"] }.Concat(sync["rooms"] as JsonArray ?? []).Select(Room).OfType<ChatRoom>()], sync["me"]?["id"]?.ToString() ?? "");
        } catch (Exception e) when (Offline(e)) { if (e is HttpRequestException { StatusCode: HttpStatusCode.Unauthorized } && mine == run) { signedOut = true; if (Counts.Count > 0) { Counts = []; nova.Save(); } } }
    }
    public static bool Offline(Exception e) => e is HttpRequestException or TaskCanceledException or System.Text.Json.JsonException or InvalidOperationException;
    async Task<JsonNode?> Get(string path, string? room) {
        if (Load != null) return await Load(path, room);
        var token = host.ReadSecret(); if (token == "") { signedOut = true; return null; }
        using var ask = new HttpRequestMessage(room == null ? HttpMethod.Get : HttpMethod.Post, $"{Launcher.ChatServer}/functions/v1/nova-social/api/{path}"); ask.Headers.Add("apikey", Launcher.ChatKey); ask.Headers.Add("x-nova-session", token);
        if (room != null) ask.Content = JsonContent.Create(new { room });
        using var reply = await Client.SendAsync(ask); reply.EnsureSuccessStatusCode(); return JsonNode.Parse(await reply.Content.ReadAsStringAsync());
    }
    static string? Text(JsonNode? n) => n is JsonValue v && v.TryGetValue<string>(out var s) && s != "" ? s : null;
    public static ChatRoom? Room(JsonNode? n) => n is JsonObject o && Text(o["id"]) is { } id ? new(id, Text(o["kind"]) ?? "dm", Text(o["name"]), Text(o["last"])) : null;

    /// What the chat page sees. `seen` is the chat on the screen.
    public Task Told(IReadOnlyList<ChatRoom> rooms, string me, (string Room, ChatMark Mark)? seen) { told = DateTime.UtcNow; return Take(rooms, me, seen); }
    /// One at a time, so two looks can't count the same message.
    public Task Take(IReadOnlyList<ChatRoom> rooms, string me, (string Room, ChatMark Mark)? seen = null) { var mine = run; return work = After(work); async Task After(Task before) { await before; if (mine == run) await Count(rooms, me, seen, mine); } }
    async Task Count(IReadOnlyList<ChatRoom> rooms, string me, (string Room, ChatMark Mark)? seen, int mine) {
        var lasts = rooms.Where(r => r.Last != null).DistinctBy(r => r.Id).ToDictionary(r => r.Id, r => r.Last!);
        // The first time, whatever is there counts as read.
        var marks = nova.State.ChatMarks is { } old ? new Dictionary<string, ChatMark>(old) : lasts.ToDictionary(l => l.Key, l => new ChatMark(l.Value));
        var now = Counts.Where(c => lasts.ContainsKey(c.Key)).ToDictionary(); var first = known == null; var looked = new Dictionary<string, string>(known ?? []);
        if (seen is { Mark.Id: not "" } s) { lasts[s.Room] = s.Mark.Id; marks[s.Room] = s.Mark; looked[s.Room] = s.Mark.Id; }
        foreach (var room in rooms) {
            if (!lasts.TryGetValue(room.Id, out var last)) continue;
            if (marks.GetValueOrDefault(room.Id)?.Id == last) { now.Remove(room.Id); looked[room.Id] = last; continue; }
            if (looked.GetValueOrDefault(room.Id) == last) continue;
            JsonNode? found; try { found = await Get("messages", room.Id); } catch (Exception e) when (Offline(e)) { continue; } // It tries again next time.
            if (mine != run) return;
            if (found?["messages"] is not JsonArray messages) continue;
            looked[room.Id] = last;
            var all = messages.OfType<JsonObject>().Select(m => (Id: Text(m["id"]) ?? "", Sender: Text(m["sender"]), Body: Text(m["body"]) ?? "", At: Text(m["created"]) ?? "")).ToList(); string? Link(string id) => RobloxLinks.Invite(Text(messages.FirstOrDefault(m => Text(m?["id"]) == id)?["invite"]));
            var fresh = New(all, marks.GetValueOrDefault(room.Id)).Where(m => m.Sender != me).ToList();
            if (fresh.Count == 0) { now.Remove(room.Id); if (all.Count > 0) marks[room.Id] = new(all[^1].Id, all[^1].At); continue; }
            now[room.Id] = fresh.Count; var newest = fresh[^1];
            if (first || newest.Id != all[^1].Id || !nova.State.ChatNotices) continue;
            var name = Text((found["people"] as JsonArray)?.FirstOrDefault(p => Text(p?["id"]) == newest.Sender)?["display"]) ?? "Nova Chat";
            host.Notify(new(room.Id, name, room.Kind == "dm" ? "" : room.Name ?? "", newest.Body, Link(newest.Id)));
        }
        known = looked; var same = now.Count == Counts.Count && now.All(c => Counts.GetValueOrDefault(c.Key) == c.Value) && nova.State.ChatMarks is { } before && before.Count == marks.Count && marks.All(m => before.GetValueOrDefault(m.Key) == m.Value);
        if (same) return;
        Counts = now; nova.State.ChatMarks = marks; nova.Save();
    }
    /// The messages that came after the one you read last. When that one was deleted, its time tells. Without a time, everything counts as read.
    static IEnumerable<(string Id, string? Sender, string Body, string At)> New(List<(string Id, string? Sender, string Body, string At)> all, ChatMark? mark) =>
        mark == null ? all : all.FindLastIndex(m => m.Id == mark.Id) is >= 0 and var i ? all.Skip(i + 1) : mark.At is { } at ? all.Where(m => string.CompareOrdinal(m.At, at) > 0) : [];
}
