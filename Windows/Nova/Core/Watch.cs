using System.Globalization;
using System.Text.RegularExpressions;

namespace Nova;

/// A server you joined. Nobody else can get into a closed one, a private or reserved server, with a link.
/// shortcut: when you follow a friend, the log doesn't say whether their server is private, so it counts as public.
public sealed record Joined(string Place, string Server, DateTime Date, bool Closed);
/// A game's own page and name. Many games have more places than the one you start in.
public sealed record RobloxPlace(string Root, string Name);

/// Reads from Roblox's own log which games you join.
public sealed partial class RobloxGames(string folder) {
    readonly RobloxStage log = new(folder); bool closed;
    /// The server you're in, or the last one before Roblox was closed.
    public Joined? Now { get; private set; }
    [GeneratedRegex(@"joinGamePost(\w+)|(initiateTeleportToReservedServer)|setStage: \(stage:(\w+)\)|! Joining game '([0-9a-fA-F-]{36})' place ([0-9]{1,19}) at")] private static partial Regex Marks();
    /// The servers joined since the last time.
    public List<Joined> Read() {
        var file = log.File; log.Look(); if (file != log.File) { Now = null; closed = false; } // Roblox was opened again.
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
            else if (m.Groups[3].Success) { if (m.Groups[3].Value != "UGCGame") Now = null; }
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
public sealed class GameWatch(Launcher nova, string logs, Func<string, Task<RobloxPlace>>? find = null) {
    readonly RobloxGames games = new(logs); readonly List<Joined> waiting = []; readonly Dictionary<string, RobloxPlace> known = [];
    bool asking, started, reading; DateTime retry;
    /// The first time it also reads what you played while Nova was closed.
    public async Task Tick(bool open) {
        if (reading) return;
        if (open || !started) {
            var since = nova.State.PlayedUntil ?? default; List<Joined> joins;
            if (started) joins = games.Read(); else { reading = true; joins = await Task.Run(() => games.All(since)); reading = false; started = true; }
            foreach (var join in joins.Where(j => j.Date > since)) { waiting.RemoveAll(w => w.Place == join.Place); waiting.Add(join); }
        }
        while (waiting.Count > 0 && known.TryGetValue(waiting[0].Place, out var place)) { var join = waiting[0]; waiting.RemoveAt(0); nova.Played(join, place); }
        var now = open ? games.Now : null; nova.Playing = now != null && known.TryGetValue(now.Place, out var here) ? (now, here) : null;
        if (asking || DateTime.UtcNow < retry || (waiting.FirstOrDefault() ?? now)?.Place is not { } unknown || known.ContainsKey(unknown)) return;
        asking = true;
        try { known[unknown] = await (find ?? Web.FindPlace)(unknown); } catch (NovaException) { retry = DateTime.UtcNow.AddSeconds(30); } finally { asking = false; }
        if (known.ContainsKey(unknown)) await Tick(open);
    }
}
