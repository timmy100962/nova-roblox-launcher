using System.Text.RegularExpressions;

namespace Nova;

/// Shown to the person as it is.
public sealed class NovaException(string message) : Exception(message);

/// Every link Nova opens is checked or built here. The rules match the Mac app's.
public static partial class RobloxLinks {
    public static string? ValidId(string? value) {
        var s = value?.Trim() ?? "";
        return s.Length is >= 1 and <= 19 && s.All(char.IsAsciiDigit) && ulong.TryParse(s, out var n) && n > 0 ? n.ToString() : null;
    }
    public static bool ValidServer(string? value) => value?.Length == 36 && Guid.TryParseExact(value, "D", out _);
    static Uri? Allowed(string? raw, params string[] hosts) =>
        raw is { Length: < 4096 } && Uri.TryCreate(raw.Trim(), UriKind.Absolute, out var u) && u.Scheme == "https" && hosts.Contains(u.Host) && u.UserInfo == "" && u.IsDefaultPort ? u : null;
    static string? Query(Uri u, string name) => u.Query.TrimStart('?').Split('&').Select(p => p.Split('=', 2))
        .Where(p => p.Length == 2 && string.Equals(p[0], name, StringComparison.OrdinalIgnoreCase)).Select(p => Uri.UnescapeDataString(p[1])).FirstOrDefault();
    public static string? PlaceId(string? raw) {
        if (ValidId(raw) is { } id) return id;
        if (Allowed(raw, "roblox.com", "www.roblox.com") is not { } u) return null;
        var parts = u.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 2 || !parts[0].Equals("games", StringComparison.OrdinalIgnoreCase)) return null;
        return ValidId(parts[1].Equals("start", StringComparison.OrdinalIgnoreCase) ? Query(u, "placeId") : parts[1]);
    }
    public static string? PrivateUrl(string? raw) {
        if (Allowed(raw, "roblox.com", "www.roblox.com") is not { } u) return null;
        var share = u.AbsolutePath.Equals("/share", StringComparison.OrdinalIgnoreCase) && string.Equals(Query(u, "type"), "Server", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(Query(u, "code"));
        var game = PlaceId(raw) != null && !(string.IsNullOrEmpty(Query(u, "privateServerLinkCode")) && string.IsNullOrEmpty(Query(u, "linkCode")));
        return share || game ? u.AbsoluteUri : null;
    }
    public static string? ServerUrl(string? place, string? server) =>
        ValidId(place) is { } id && ValidServer(server) ? $"roblox://experiences/start?placeId={id}&gameInstanceId={server}" : null;
    public static string GameUrl(string place) => $"roblox://placeId={place}";
    public static string WebUrl(string place) => $"https://www.roblox.com/games/start?placeId={place}";
    public static string PageUrl(string place) => $"https://www.roblox.com/games/{place}";

    [GeneratedRegex("^[A-Za-z0-9_-]{1,100}$")] private static partial Regex Code();
    /// An invite from someone in chat, rebuilt from the parts Nova knows.
    public static string? Invite(string? raw) {
        if (raw is not { Length: <= 500 } || Allowed(raw, "www.roblox.com") is not { Fragment: "" } u) return null;
        if (u.AbsolutePath == "/share")
            return Query(u, "type") == "Server" && Query(u, "code") is { } share && Code().IsMatch(share) ? $"https://www.roblox.com/share?code={share}&type=Server" : null;
        if (!u.AbsolutePath.StartsWith("/games/") || PlaceId(raw) is not { } place) return null;
        var link = WebUrl(place);
        if (Query(u, "gameInstanceId") is { } server) { if (!ValidServer(server)) return null; link += "&gameInstanceId=" + server; }
        if (Query(u, "privateServerLinkCode") is { } code) { if (!Code().IsMatch(code)) return null; link += "&privateServerLinkCode=" + code; }
        return link;
    }
}
