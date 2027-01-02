using System.Globalization;
using System.Text.RegularExpressions;

namespace Nova;

/// A server you joined. Nobody else can get into a closed one, a private or reserved server, with a link.
/// shortcut: when you follow a friend, the log doesn't say whether their server is private, so it counts as public.
public sealed record Joined(string Place, string Server, DateTime Date, bool Closed);
/// A game's own page and name. Many games have more places than the one you start in.
/// `Genre` is what kind of game Roblox says it is.
public sealed record RobloxPlace(string Root, string Name, string? Genre = null);

/// Reads from Roblox's own log which games you join.
public sealed partial class RobloxGames(string folder) {
    readonly RobloxStage log = new(folder); bool closed;
    /// The server you're in, or the last one before Roblox was closed.
    public Joined? Now { get; private set; }
    /// The server's address on the internet.
    public string? Address { get; private set; }
    [GeneratedRegex(@"joinGamePost(\w+)|(initiateTeleportToReservedServer)|setStage: \(stage:(\w+)\)|! Joining game '([0-9a-fA-F-]{36})' place ([0-9]{1,19}) at|UDMUX Address = ([0-9]{1,3}(?:\.[0-9]{1,3}){3}),")] private static partial Regex Marks();
    /// The servers joined since the last time.
    public List<Joined> Read() {
        var file = log.File; log.Look(); if (file != log.File) { Now = null; Address = null; closed = false; } // Roblox was opened again.
        log.Read(); return Find(log.News);
    }
    /// Also what you played before Roblox was opened again. It opens itself, hidden, when you quit it, and then the newest log has no games in it.
    public List<Joined> All(DateTime since) {
        var found = Read();
        foreach (var file in RobloxStage.Logs(folder).Where(f => f.FullName != log.File && f.LastWriteTimeUtc > since))
            try { using var text = new StreamReader(new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)); found.AddRange(new RobloxGames(folder).Find(text.ReadToEnd())); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        return [.. found.OrderBy(j => j.Date)];
    }
    List<Joined> Find(string text) {
        var found = new List<Joined>();
        foreach (Match m in Marks().Matches(text)) {
            if (m.Groups[1].Success) closed = m.Groups[1].Value == "PrivateServer";
            else if (m.Groups[2].Success) closed = true;
            else if (m.Groups[3].Success) { if (m.Groups[3].Value != "UGCGame") { Now = null; Address = null; } }
            else if (m.Groups[6].Success) Address = m.Groups[6].Value;
            else if (RobloxLinks.ValidId(m.Groups[5].Value) is { } place) {
                var start = m.Index == 0 ? 0 : text.LastIndexOf('\n', m.Index - 1) + 1; var comma = text.IndexOf(',', start);
                var date = comma > start && DateTime.TryParse(text[start..comma], CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out var said) ? said : DateTime.UtcNow;
                var join = new Joined(place, m.Groups[4].Value, date, closed); closed = false;
                if (join.Server != Now?.Server) found.Add(join);
                Now = join;
            }
        }
        return found;
    }
}

/// Knows which game you're in, and keeps your played games up to date.
public sealed class GameWatch(Launcher nova, string logs, Func<string, Task<RobloxPlace>>? find = null, Func<string, Task<string?>>? where = null) {
    readonly RobloxGames games = new(logs); readonly List<Joined> waiting = []; readonly Dictionary<string, RobloxPlace> known = [];
    bool asking, started, reading; DateTime retry; DateTime? counted; double waitingTime; string? asked;
    /// Adds up the time in a game, and writes it down twice a minute and when you leave.
    public void Count(DateTime at, string? next) {
        if (nova.Playing is { } was && counted is { } last) {
            var passed = (at - last).TotalSeconds; if (passed is > 0 and < 15) waitingTime += passed; // A longer gap means that the PC slept.
            if (waitingTime >= 30 || next != was.Place.Root && waitingTime > 0) { nova.AddPlayTime(was.Place.Root, waitingTime); waitingTime = 0; }
        }
        counted = next == null ? null : at;
    }
    /// Asks where the server is, once for each server.
    async Task FindServer() {
        if (!nova.State.Extras.Place || nova.Playing == null || games.Address is not { } address) { nova.Where = null; asked = null; return; }
        if (address == asked) return;
        asked = address; nova.Where = null; string? found = null; try { found = await (where ?? Web.FindServer)(address); } catch (NovaException) { } if (asked == address) nova.Where = found;
    }
    /// The first time it also reads what you played while Nova was closed.
    public async Task Tick(bool open) {
        if (reading) return;
        if (open || !started) {
            var since = nova.State.PlayedUntil ?? default; List<Joined> joins;
            if (!started) nova.UseLook(null); // After a crash, a game's own look would still be on.
            if (started) joins = games.Read(); else { reading = true; joins = await Task.Run(() => games.All(since)); reading = false; started = true; }
            foreach (var join in joins.Where(j => j.Date > since)) { waiting.RemoveAll(w => w.Place == join.Place); waiting.Add(join); }
        }
        while (waiting.Count > 0 && known.TryGetValue(waiting[0].Place, out var place)) { var join = waiting[0]; waiting.RemoveAt(0); nova.Played(join, place); }
        var now = open ? games.Now : null; (Joined Join, RobloxPlace Place)? next = now != null && known.TryGetValue(now.Place, out var here) ? (now, here) : null; var before = nova.Playing;
        Count(DateTime.UtcNow, next?.Place.Root); if (before?.Place.Root != next?.Place.Root) nova.UseLook(next?.Place.Root);
        nova.Playing = next; if (next is { } joined && before?.Join.Server != joined.Join.Server) _ = nova.Party.Joined(joined, DateTime.UtcNow); _ = FindServer();
        if (asking || DateTime.UtcNow < retry || (waiting.FirstOrDefault() ?? now)?.Place is not { } unknown || known.ContainsKey(unknown)) return;
        asking = true;
        try { known[unknown] = await (find ?? Web.FindPlace)(unknown); } catch (NovaException) { retry = DateTime.UtcNow.AddSeconds(30); } finally { asking = false; }
        if (known.ContainsKey(unknown)) await Tick(open);
    }
}
