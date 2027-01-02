using System.Net;
using System.Text.Json;

namespace Nova;

public static class Region {
    public static readonly string[] All = ["US East", "US Central", "US West", "Europe", "Asia", "Oceania", "South America"];
    public static string? Classify(string country, string city) {
        var town = city.ToLowerInvariant(); bool In(params string[] names) => names.Any(town.Contains);
        return country.ToUpperInvariant() switch {
            "US" => In("ashburn", "virginia", "atlanta", "miami", "new york", "newark", "washington", "columbus") ? "US East"
                : In("los angeles", "san jose", "seattle", "phoenix", "denver", "las vegas", "boardman") ? "US West"
                : In("dallas", "chicago", "kansas", "houston") ? "US Central" : null,
            "DE" or "GB" or "UK" or "NL" or "FR" or "PL" or "IE" or "ES" or "IT" or "SE" or "FI" or "NO" or "DK" => "Europe",
            "JP" or "SG" or "HK" or "KR" or "IN" or "TW" or "TH" or "MY" or "ID" or "PH" or "VN" or "CN" => "Asia",
            "AU" or "NZ" => "Oceania", "BR" or "CL" or "AR" or "CO" or "PE" or "MX" => "South America", _ => null
        };
    }
}

public sealed record PublicServer(string Id, int MaxPlayers, int Playing, double? Ping, string? Location = null);
public sealed record ServerPage(List<PublicServer> Data, string? NextPageCursor);

/// Public lists from Roblox, and from RoValra for regions. No cookies or accounts are ever sent.
public static class Web {
    static readonly HttpClient Client = new(new SocketsHttpHandler { UseCookies = false, AutomaticDecompression = DecompressionMethods.All }) { Timeout = TimeSpan.FromSeconds(18), MaxResponseContentBufferSize = 10_000_000 };
    static async Task<T> Get<T>(string url) {
        try {
            using var reply = await Client.GetAsync(url);
            if (reply.StatusCode == HttpStatusCode.TooManyRequests) throw new NovaException("Too many requests. Wait a moment and try again.");
            if (reply.StatusCode == HttpStatusCode.Forbidden) throw new NovaException("The server lookup service denied access (403). Try the public list or try again later.");
            if (!reply.IsSuccessStatusCode) throw new NovaException($"Server lookup failed ({(int)reply.StatusCode}). Try again later.");
            return JsonSerializer.Deserialize<T>(await reply.Content.ReadAsStringAsync(), NovaState.Json) ?? throw new NovaException("The reply was empty. Try again later.");
        } catch (Exception e) when (e is HttpRequestException or TaskCanceledException) { throw new NovaException("Could not connect. Check your internet connection and try again."); }
        catch (JsonException) { throw new NovaException("The reply could not be read. Try again later."); }
    }
    public static async Task<ServerPage> Servers(string place, string? cursor) {
        var page = await Get<ServerPage>($"https://games.roblox.com/v1/games/{place}/servers/Public?sortOrder=Asc&limit=50" + (string.IsNullOrEmpty(cursor) ? "" : "&cursor=" + Uri.EscapeDataString(cursor)));
        return page with { Data = (page.Data ?? []).Where(s => RobloxLinks.ValidServer(s.Id)).ToList() };
    }
    sealed record Place(string? City, string? Country);
    sealed record Center(Place? Location, bool? Inactive);
    sealed record RegionServer(string? Server_id, int Playing, int Max_players);
    sealed record RegionReply(List<RegionServer>? Servers);
    public static async Task<List<PublicServer>> Regional(string place, string region) {
        var towns = (await Get<List<Center>>("https://apis.rovalra.com/v1/datacenters/list"))
            .Where(c => c.Inactive != true && c.Location is { City.Length: > 0, Country.Length: > 0 } && Region.Classify(c.Location.Country, c.Location.City) == region).Select(c => c.Location!).Distinct().Take(4);
        foreach (var town in towns) {
            var reply = await Get<RegionReply>($"https://apis.rovalra.com/v1/servers/region?place_id={place}&country={Uri.EscapeDataString(town.Country!)}&city={Uri.EscapeDataString(town.City!)}&cursor=0");
            var found = (reply.Servers ?? []).Where(s => RobloxLinks.ValidServer(s.Server_id)).DistinctBy(s => s.Server_id).Select(s => new PublicServer(s.Server_id!, s.Max_players, s.Playing, null, $"{town.City}, {town.Country}")).ToList();
            if (found.Count > 0) return found;
        }
        return [];
    }
    sealed record Universe(long? UniverseId);
    sealed record Details(string? Name, long RootPlaceId, string? Genre = null, string? Genre_l1 = null, string? Genre_l2 = null);
    sealed record Found(List<Details>? Data);
    /// Which game a place belongs to. Throws when Roblox doesn't answer, so Nova can try again later.
    public static async Task<RobloxPlace> FindPlace(string id) =>
        (await Get<Universe>($"https://apis.roblox.com/universes/v1/places/{id}/universe")).UniverseId is { } universe
        && (await Get<Found>($"https://games.roblox.com/v1/games?universeIds={universe}")).Data?.FirstOrDefault() is { Name: { } name } game
            ? new(game.RootPlaceId.ToString(), name.Length > 70 ? name[..70] : name, string.Join(' ', new[] { game.Genre, game.Genre_l1, game.Genre_l2 }.Where(g => !string.IsNullOrWhiteSpace(g)))) : new(id, "Place " + id);
    sealed record Spot(string? City, string? Region, string? Country);
    public static async Task<string?> FindServer(string address) { if (!ServerPlace.Open(address)) return null; var spot = await Get<Spot>($"https://ipinfo.io/{address}/json"); return ServerPlace.Say(spot.City, spot.Region, spot.Country); }
    sealed record Picture(long TargetId, string? State, string? ImageUrl);
    sealed record Pictures(List<Picture>? Data);
    static readonly Dictionary<string, (string Link, DateTime Found)> Known = []; // Roblox's picture links expire.
    /// Links to Roblox's own pictures: a person's face or a game's icon.
    public static async Task<Dictionary<string, string>> Images(IEnumerable<string> ids, bool people) {
        var wanted = ids.Where(id => RobloxLinks.ValidId(id) == id).Distinct().Take(100).ToList(); var kind = people ? "u" : "g";
        foreach (var old in Known.Where(k => DateTime.UtcNow - k.Value.Found > TimeSpan.FromHours(1)).Select(k => k.Key).ToList()) Known.Remove(old);
        foreach (var some in wanted.Where(id => !Known.ContainsKey(kind + id)).Chunk(50)) {
            var list = string.Join(',', some);
            var url = people ? $"https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds={list}&size=150x150&format=Png&isCircular=false"
                : $"https://thumbnails.roblox.com/v1/places/gameicons?placeIds={list}&returnPolicy=PlaceHolder&size=256x256&format=Png&isCircular=false";
            try {
                foreach (var p in (await Get<Pictures>(url)).Data ?? [])
                    if (p.State == "Completed" && Uri.TryCreate(p.ImageUrl, UriKind.Absolute, out var link) && link is { Scheme: "https", Host: "tr.rbxcdn.com" }) Known[kind + p.TargetId] = (link.AbsoluteUri, DateTime.UtcNow);
            } catch (NovaException) { } // Nova shows letters instead.
        }
        return wanted.Where(id => Known.ContainsKey(kind + id)).ToDictionary(id => id, id => Known[kind + id].Link);
    }
}
