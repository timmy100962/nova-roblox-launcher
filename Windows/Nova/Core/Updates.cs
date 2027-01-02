using System.Text.Json.Nodes;

namespace Nova;

/// Looks on GitHub whether there's a newer Nova, and tells you once for each version. It never installs anything by itself.
public sealed class Updates(Launcher nova, IHost host) {
    public const string Page = "https://api.github.com/repos/timmy100962/nova-roblox-launcher/releases/latest";
    public const string Command = "irm https://raw.githubusercontent.com/timmy100962/nova-roblox-launcher/main/install.ps1 | iex";
    static readonly HttpClient Client = Make();
    static HttpClient Make() { var c = new HttpClient(new SocketsHttpHandler { UseCookies = false }) { Timeout = TimeSpan.FromSeconds(18), MaxResponseContentBufferSize = 2_000_000 }; c.DefaultRequestHeaders.Add("User-Agent", "Nova-Launcher"); return c; }
    /// How it asks for the newest version, like "v3.11". Tests bring their own.
    public Func<Task<string?>> Ask { get; set; } = async () => JsonNode.Parse(await Client.GetStringAsync(Page))?["tag_name"]?.ToString();
    /// The newer version, or nothing when you have the newest.
    public string Newest { get; private set; } = "";
    DateTime next; bool asking;

    /// "3.10" is newer than "3.9", and "3.10" is the same as "3.10.0".
    public static bool Newer(string? found, string? mine) {
        static int[]? Parts(string? s) { var p = (s ?? "").Trim().TrimStart('v', 'V').Split('.'); return p.Length is >= 1 and <= 4 && p.All(x => x.Length is >= 1 and <= 6 && x.All(char.IsAsciiDigit)) ? [.. p.Select(int.Parse), .. new int[4 - p.Length]] : null; }
        if (Parts(found) is not { } a || Parts(mine) is not { } b) return false;
        for (var i = 0; i < 4; i++) if (a[i] != b[i]) return a[i] > b[i];
        return false;
    }
    /// Asks when Nova opens and then every six hours.
    public async Task Tick() {
        if (!nova.State.UpdateChecks) { next = default; if (Newest != "") { Newest = ""; nova.Save(); } return; }
        if (asking || DateTime.UtcNow < next) return;
        asking = true;
        try {
            var found = (await Ask())?.Trim().TrimStart('v', 'V'); next = DateTime.UtcNow.AddHours(6);
            var newer = Newer(found, host.Status()["version"]?.ToString()) ? found! : ""; if (newer == Newest) return;
            Newest = newer; if (newer != "" && nova.State.UpdateTold != newer) { nova.State.UpdateTold = newer; host.Notice($"Nova {newer} is here", "Open Nova to see how to update. Your settings are kept.", "home"); }
            nova.Save();
        } catch (Exception e) when (e is HttpRequestException or TaskCanceledException or System.Text.Json.JsonException or InvalidOperationException) { next = DateTime.UtcNow.AddMinutes(30); }
        finally { asking = false; }
    }
}
