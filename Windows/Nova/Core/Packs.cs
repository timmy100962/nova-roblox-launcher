using System.Diagnostics;
using System.IO.Compression;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Nova;

public sealed record ModFile(int Id, string Name, long Size, string Md5);
public sealed record ModPage(int Id, string Name, string Author, List<ModFile> Files) { public string Credit => $"{Name} by {Author} · gamebanana.com/mods/{Id}"; }
/// One thing you can turn on. A mod can hold many, like a pack with 50 skies.
public sealed record ModLook(string Name, List<(string Path, string File)> Files);
/// A mod that Nova keeps. It goes into your copy of Roblox when it's on.
public sealed record Pack(string Id, string Name, List<string> Files, string? Credit) {
    public bool OnlySky => Files.All(f => f.Contains("/sky/"));
    public bool Has(string part) => Files.Any(f => f.Contains(part));
    public string Kinds => string.Join(", ", new[] { ("sky", "/sky"), ("cursor", "ArrowCursor.png"), ("Shift Lock", "MouseLockedCursor.png"), ("sounds", "content/sounds/") }.Where(k => Has(k.Item2)).Select(k => k.Item1)) is { Length: > 0 } kinds ? kinds : $"{Files.Count} files";
}

/// Reads mod pages from GameBanana's public API. No account is needed.
public static class GameBanana {
    const int RobloxGame = 2879;
    public static int? ModId(string? text) {
        text = (text ?? "").Trim();
        if (!Uri.TryCreate(text.Contains("://") ? text : "https://" + text, UriKind.Absolute, out var link) || link.Scheme is not ("https" or "http") || link.Host is not ("gamebanana.com" or "www.gamebanana.com")) return null;
        var parts = link.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
        return parts is ["mods", ..] && parts.Skip(1).Select(p => int.TryParse(p, out var n) ? n : 0).FirstOrDefault(n => n > 0) is > 0 and var id ? id : null;
    }
    /// The page a pack came from, which stands at the end of its credit line.
    public static int? PageId(string? credit) => ModId(credit?.Split(" · ").Last());
    public static ModPage Page(string json, int id) {
        static string? Text(JsonElement e, string key) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        static long Number(JsonElement e, string key) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.Number && v.TryGetInt64(out var n) ? n : 0;
        static JsonElement Part(JsonElement e, string key) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(key, out var v) ? v : default;
        JsonElement page; try { page = JsonDocument.Parse(json).RootElement; } catch (JsonException) { page = default; }
        var name = Text(page, "_sName") ?? throw new NovaException("GameBanana doesn't show this mod. It may be private or deleted.");
        if (Number(Part(page, "_aGame"), "_idRow") != RobloxGame) throw new NovaException("This mod is for a different game, not Roblox.");
        if (Part(page, "_aContentRatings") is { ValueKind: JsonValueKind.Object } ratings && ratings.EnumerateObject().Any()) throw new NovaException("GameBanana marks this mod as not for everyone, so Nova won't install it.");
        var all = Part(page, "_aFiles") is { ValueKind: JsonValueKind.Array } list ? list.EnumerateArray().ToList() : [];
        var files = all.Where(f => Text(f, "_sAvResult") == "clean" && Text(f, "_sAnalysisResult") == "ok" && Number(f, "_idRow") is > 0 and < int.MaxValue && Number(f, "_nFilesize") > 0 && Text(f, "_sFile") != null)
            .Select(f => new ModFile((int)Number(f, "_idRow"), Text(f, "_sFile")!, Number(f, "_nFilesize"), Text(f, "_sMd5Checksum") ?? "")).ToList();
        if (files.Count == 0) throw new NovaException(all.Count == 0 ? "This mod has no file to download." : "GameBanana hasn't marked this mod's file as clean, so Nova won't download it.");
        return new(id, name, Text(Part(page, "_aSubmitter"), "_sName") ?? "someone", files);
    }
}

/// Finds out what a mod's files are for. Nothing from a mod is ever run.
public static partial class ModFiles {
    static readonly string[] Sides = ["bk", "dn", "ft", "lf", "rt", "up"], Pictures = ["png", "jpg", "jpeg"], Plain = ["mods", "modifications", "files", "roblox", "cursors", "content"];
    static readonly Dictionary<string, string> Loose = new() {
        ["arrowcursor.png"] = "content/textures/ArrowCursor.png", ["arrowfarcursor.png"] = "content/textures/ArrowFarCursor.png", ["ibeamcursor.png"] = "content/textures/IBeamCursor.png", ["mouselockedcursor.png"] = "content/textures/MouseLockedCursor.png",
        ["ouch.ogg"] = "content/sounds/ouch.ogg", ["oof.ogg"] = "content/sounds/oof.ogg", ["sun.jpg"] = "content/sky/sun.jpg", ["moon.jpg"] = "content/sky/moon.jpg"
    };
    [GeneratedRegex(@" ?\((\d+)\)$")] private static partial Regex Number();
    [GeneratedRegex(@"^(sky|indoor)512_[a-z]{2}\d$")] private static partial Regex Numbered();
    [GeneratedRegex(@"^(sky|indoor)512_(bk|dn|ft|lf|rt|up)$")] private static partial Regex Side();
    [GeneratedRegex(@"(^|[_-])(bk|dn|ft|lf|rt|up)$")] private static partial Regex LooseSide();
    [GeneratedRegex(@"\d+")] private static partial Regex Digits();

    /// Only pictures and sounds, and only where Roblox keeps them.
    public static bool Allowed(string path) {
        var parts = path.Split('/'); var ext = Extension(path);
        return parts.Length >= 3 && !parts.Any(p => p is "" or "." or ".." || p.IndexOfAny(['\\', ':']) >= 0) &&
            (path.StartsWith("content/textures/") && ext == "png" || path.StartsWith("content/sounds/") && ext is "ogg" or "mp3" || path.StartsWith("content/sky/") && ext == "jpg" || path.StartsWith("PlatformContent/pc/textures/") && ext is "tex" or "dds");
    }
    static string Extension(string path) => Path.GetExtension(path).TrimStart('.').ToLowerInvariant();
    public static bool IsArchive(string path) => Extension(path) is "zip" or "rar" or "7z" && !Path.GetFileName(path).StartsWith('.') && !path.Contains("__MACOSX");
    static bool IsFont(string path) => Extension(path) is "ttf" or "otf" && !Path.GetFileName(path).StartsWith('.') && !path.Contains("__MACOSX");
    /// The font in a download. The plain one, if there are bold or slanted ones too.
    public static (string Name, string File)? Font(List<(string Name, string File)> files) =>
        files.Where(f => IsFont(f.Name) && GoodFont(f.File)).OrderBy(f => !Path.GetFileName(f.Name).Contains("regular", StringComparison.OrdinalIgnoreCase)).ThenBy(f => Path.GetFileName(f.Name).Length).Select(f => ((string, string)?)f).FirstOrDefault();
    static bool GoodFont(string file) {
        using var s = File.OpenRead(file); var start = new byte[4]; s.ReadAtLeast(start, 4, false);
        return s.Length <= 12_000_000 && start is [0, 1, 0, 0] or [(byte)'O', (byte)'T', (byte)'T', (byte)'O'];
    }
    public static string Title(string path) { var t = Path.GetFileNameWithoutExtension(path).Replace('_', ' ').Trim(); return t == "" ? "Mod" : t.Length > 60 ? t[..60] : t; }
    /// 2 comes before 10.
    static string Order(string name) => Digits().Replace(name.ToLowerInvariant(), m => m.Value.PadLeft(9, '0'));

    /// Where a mod's file goes in Roblox. People pack them in many ways: with Roblox's own folders, with half of them, or just loose files.
    /// `Look` tells files of different looks in one download apart.
    public static (string Look, string Path)? Place(string relative) {
        var parts = relative.Split('/', StringSplitOptions.RemoveEmptyEntries); var low = parts.Select(p => p.ToLowerInvariant()).ToArray();
        if (parts.Length == 0 || low.Contains("..") || low.Contains("__macosx") || parts[^1].StartsWith('.')) return null;
        string Key(int count) => string.Join('/', parts.Take(count)); string After(int count) => string.Join('/', parts.Skip(count));
        string stem = Path.GetFileNameWithoutExtension(low[^1]), ext = Extension(low[^1]), copy = "";
        if (Number().Match(stem) is { Success: true } number) { copy = number.Groups[1].Value; stem = stem[..number.Index]; }
        if (Numbered().IsMatch(stem)) { copy = stem[^1..]; stem = stem[..^1]; } // Some makers number whole sets this way.
        var more = copy == "" ? "" : " " + copy; int i; (string Look, string Path) found;
        if (Side().IsMatch(stem) && (ext is "tex" or "dds" || Pictures.Contains(ext))) {
            // The folders around it, up to the first one Roblox knows, say which look it is.
            i = Array.FindIndex(low, 0, low.Length - 1, p => p is "platformcontent" or "textures" or "sky"); found = (Key(i < 0 ? parts.Length - 1 : i) + more, $"PlatformContent/pc/textures/sky/{stem}.tex");
        } else if ((i = Array.IndexOf(low, "platformcontent")) >= 0 && low.Length > i + 3 && low[i + 1] == "pc" && low[i + 2] == "textures") found = (Key(i), "PlatformContent/pc/textures/" + After(i + 3));
        else if ((i = Array.LastIndexOf(low, "content")) >= 0 && low.Length > i + 2 && low[i + 1] is "textures" or "sounds" or "sky") found = (Key(i), $"content/{low[i + 1]}/" + After(i + 2));
        else if ((i = Array.IndexOf(low, "textures")) >= 0 && low.Length > i + 1) found = (Key(i), "content/textures/" + After(i + 1));
        // Skies are also passed around as six loose files, like bk.tex or mysky_bk.tex.
        else if (LooseSide().Match(stem) is { Success: true } side && (ext is "tex" or "dds" || side.Index == 0 && stem.Length == 2 && Pictures.Contains(ext))) return (Key(parts.Length - 1) + "/" + stem[..side.Index] + copy, $"PlatformContent/pc/textures/sky/sky512_{stem[^2..]}.tex");
        else if (Loose.TryGetValue($"{stem}.{ext}", out var known)) found = (Key(parts.Length - 1) + more, known);
        else return null;
        return Allowed(found.Path) ? found : null;
    }
    static int SkySides(IEnumerable<string> paths) => paths.Count(p => p.Contains("/sky512_"));
    /// `files` are the mod's own names and where they are on this PC. `open` unpacks an archive that was inside.
    public static List<ModLook> Looks(List<(string Name, string File)> files, string title, Func<string, List<(string, string)>>? open) {
        var groups = new Dictionary<string, Dictionary<string, string>>(); var loose = new HashSet<string>();
        foreach (var (name, file) in files) {
            if (Place(name) is not { } place) continue;
            if (!groups.TryGetValue(place.Look, out var group)) groups[place.Look] = group = [];
            if (place.Path.Contains("/sky512_") && !name.Contains("sky512_", StringComparison.OrdinalIgnoreCase)) loose.Add(place.Look);
            group.TryAdd(place.Path, file);
        }
        foreach (var key in loose.Where(k => SkySides(groups[k].Keys) < 6)) groups.Remove(key); // With a side missing, it probably isn't a sky.
        var looks = groups.OrderBy(g => Order(g.Key), StringComparer.Ordinal).Select(g => {
            // Roblox reads the cursors in the newer folder. Older mods only have the old one.
            foreach (var name in new[] { "ArrowCursor.png", "ArrowFarCursor.png", "IBeamCursor.png" }) if (g.Value.TryGetValue("content/textures/" + name, out var old)) g.Value.TryAdd("content/textures/Cursors/KeyboardMouse/" + name, old);
            var from = g.Key.Split('/', StringSplitOptions.RemoveEmptyEntries).LastOrDefault(p => !Plain.Contains(p.ToLowerInvariant()));
            return new ModLook(groups.Count == 1 || from == null ? title : Title(from + ".x"), [.. g.Value.OrderBy(f => f.Key, StringComparer.Ordinal).Select(f => (f.Key, f.Value))]);
        }).ToList();
        if (looks.Any(l => SkySides(l.Files.Select(f => f.Path)) == 6)) looks.RemoveAll(l => SkySides(l.Files.Select(f => f.Path)) is > 0 and < 6); // A few loose sides next to a whole sky are leftovers.
        if (looks.Count == 1) looks[0] = looks[0] with { Name = title };
        if (open != null) foreach (var (name, file) in files.Where(f => IsArchive(f.Name)).OrderBy(f => Order(f.Name), StringComparer.Ordinal).Take(100))
            try { looks.AddRange(Looks(open(file), Title(name), null)); } catch (NovaException) { } // One broken file shouldn't hide the others.
        return looks;
    }
    /// Opens a zip itself, and a rar or 7z with the tar that comes with Windows. Only files a mod can use are unpacked from a zip.
    public static List<(string, string)> Unpack(string archive, string into) {
        const long most = 1_500_000_000; var damaged = "This download could not be opened. It may be damaged or have a password.";
        void Room(long bytes) { if (bytes > most) throw new NovaException("This mod is too big when unpacked."); if (new DriveInfo(Path.GetPathRoot(Path.GetFullPath(into))!).AvailableFreeSpace < bytes + 1_000_000_000) throw new NovaException("This PC doesn't have enough free space for this mod."); }
        Directory.CreateDirectory(into); var files = new List<(string, string)>(); var start = new byte[2]; using (var s = File.OpenRead(archive)) s.ReadAtLeast(start, 2, false);
        if (start is [(byte)'P', (byte)'K']) {
            try {
                using var zip = ZipFile.OpenRead(archive); if (zip.Entries.Count > 5000) throw new NovaException("This mod is too big when unpacked.");
                var wanted = zip.Entries.Select(e => (Entry: e, Name: e.FullName.Replace('\\', '/'))).Where(e => Place(e.Name) != null || IsArchive(e.Name) || IsFont(e.Name)).ToList(); Room(wanted.Sum(e => e.Entry.Length));
                foreach (var (entry, name) in wanted) { var to = Path.Combine(into, files.Count + "." + Extension(name)); using (var from = entry.Open()) using (var file = File.Create(to)) Copy(from, file, 512_000_000); files.Add((name, to)); } // Numbered, so a name can't point anywhere else.
            } catch (InvalidDataException) { throw new NovaException(damaged); }
            return files;
        }
        try {
            var sizes = Tar("-tvf", archive).Split('\n').Select(l => l.Split(' ', StringSplitOptions.RemoveEmptyEntries)).Where(f => f.Length > 8).Select(f => long.TryParse(f[4], out var n) ? n : 0).ToList();
            if (sizes.Count > 5000) throw new NovaException("This mod is too big when unpacked."); Room(sizes.Sum());
            Tar("-xf", archive, "-C", into);
        } catch (InvalidOperationException) { throw new NovaException(damaged + " You can also unpack it yourself, make a .zip of it and pick that with Open a file."); }
        foreach (var file in new DirectoryInfo(into).GetFiles("*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint })) files.Add((Path.GetRelativePath(into, file.FullName).Replace('\\', '/'), file.FullName));
        return files;
    }
    static string Tar(params string[] arguments) {
        using var tar = Process.Start(new ProcessStartInfo(OperatingSystem.IsWindows() ? Path.Combine(Environment.SystemDirectory, "tar.exe") : "/usr/bin/tar", arguments) { RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true })!;
        var error = tar.StandardError.ReadToEndAsync(); var text = tar.StandardOutput.ReadToEnd(); tar.WaitForExit();
        return tar.ExitCode == 0 ? text : throw new InvalidOperationException(error.Result);
    }
    internal static void Copy(Stream from, Stream to, long most, Action<long>? told = null) {
        var part = new byte[1 << 17]; long done = 0;
        for (int n; (n = from.Read(part)) > 0; told?.Invoke(done)) { if ((done += n) > most) throw new NovaException("This mod is too big."); to.Write(part, 0, n); }
    }
}

/// Fonts that many players use, but that nobody may hand out inside an app. Each copy of Nova gets them from DaFont, where their makers put them.
public sealed record FontTip(string Id, string Name, string Author, string Detail) {
    public static readonly FontTip[] All = [
        new("starborn", "Starborn", "Hawtpixel", "Bubbly, with stars"), new("minecraftia", "Minecraftia", "Andrew Tyler", "Like Minecraft"), new("bubblegum", "BubbleGum", "Big Typephoon", "Fat cartoon letters"),
        new("sundori", "Sundori", "Achmad Yani", "Retro. No numbers"), new("sundries_script", "Sundries Script", "Angin Studio", "Old-school script"), new("daydream", "Daydream", "NendesKombet", "Handwritten. No numbers"),
        new("advero", "Advero", "Rantautype Studio", "Futuristic blocks")
    ];
    /// Where this font is, or null when it isn't here yet.
    public static string? Kept(string folder, string name) => All.FirstOrDefault(t => t.Name == name) is { } tip && Path.Combine(folder, "Fonts", tip.Id) is var file && File.Exists(file) ? file : null;
}

/// Gets mods from GameBanana, or from a file you have, and keeps them.
public sealed class Shop {
    public sealed record Choice(string Name, string Detail, Func<Pack?> Take);
    readonly string folder, packs, work; readonly IHost host; int number;
    readonly HttpClient client = new(new SocketsHttpHandler { UseCookies = false, ConnectTimeout = TimeSpan.FromSeconds(20) }) { Timeout = TimeSpan.FromSeconds(60), DefaultRequestHeaders = { UserAgent = { new ProductInfoHeaderValue("NovaLauncher", "1.0") } } };
    public List<Pack> Packs { get; private set; } = []; public List<Choice> Choices { get; private set; } = [];
    public string Message { get; private set; } = ""; public bool Busy { get; private set; }
    /// The font that the last step found, when it was a font and not a mod.
    public (string Name, string File)? Font { get; private set; }
    /// The fonts from DaFont that are here.
    public string[] Fonts => [.. FontTip.All.Select(t => t.Name).Where(n => FontTip.Kept(folder, n) != null)];
    /// Downloads a font's zip. Tests pretend to be the site.
    public Action<FontTip, string> FromDaFont { get; set; }

    public Shop(string folder, IHost host) {
        this.folder = folder; packs = Path.Combine(folder, "Packs"); work = Path.Combine(folder, "Downloads"); this.host = host;
        FromDaFont = (tip, to) => { using var reply = Ask("https://dl.dafont.com/dl/?f=" + tip.Id, site: "dafont.com", name: "DaFont"); using var file = File.Create(to); ModFiles.Copy(reply.Content.ReadAsStream(), file, 20_000_000); };
        try { if (Directory.Exists(work)) Directory.Delete(work, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        if (Directory.Exists(packs)) foreach (var each in Directory.GetDirectories(packs))
            try { if (JsonSerializer.Deserialize<Pack>(File.ReadAllText(Path.Combine(each, "pack.json"))) is { Name: not null, Files.Count: > 0 } pack && pack.Id == Path.GetFileName(each) && Guid.TryParse(pack.Id, out _) && pack.Files.All(ModFiles.Allowed)) Packs.Add(pack); }
            catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { }
        Sort();
    }
    void Sort() => Packs = [.. Packs.OrderBy(p => p.Name, StringComparer.OrdinalIgnoreCase)];
    string Within(string id) => Guid.TryParse(id, out var good) ? Path.Combine(packs, good.ToString()) : throw new NovaException("Unknown mod.");
    public void Remove(string id) { Directory.Delete(Within(id), true); Packs.RemoveAll(p => p.Id == id); }

    /// Runs one step. When only one thing can be picked, it's picked. The result is the mod that was installed, or null when you have to choose first.
    async Task<Pack?> Run(Func<Pack?> step) {
        if (Busy) throw new NovaException("Wait until the last mod is done.");
        Busy = true; Font = null;
        try { var pack = await Task.Run(step); Message = pack != null ? $"{pack.Name} is on. One step left: press Build and open Roblox." : Font is { } font ? $"{ModFiles.Title(font.Name)} is in your fonts now and picked for Roblox. One step left: press Build and open Roblox." : Choices.Count > 0 ? "Pick what you want." : ""; return pack; }
        catch (Exception e) { Message = e is NovaException ? e.Message : e is HttpRequestException or OperationCanceledException or IOException ? "The download didn't work. Check your internet connection and try again." : "This mod could not be read."; return null; }
        finally { Busy = false; }
    }
    public Task<Pack?> Find(string? link) => Run(() => {
        Choices = []; var id = GameBanana.ModId(link) ?? throw new NovaException("Paste the link of a mod page, like gamebanana.com/mods/566572.");
        Message = "Looking at the mod…"; if (Directory.Exists(work)) Directory.Delete(work, true);
        using var reply = Ask($"https://gamebanana.com/apiv11/Mod/{id}/ProfilePage"); var page = GameBanana.Page(new StreamReader(reply.Content.ReadAsStream()).ReadToEnd(), id);
        return Offer([.. page.Files.Select(f => new Choice(f.Name, Size(f.Size), () => Get(page, f)))]);
    });
    public Task<Pack?> Get(FontTip tip) => Run(() => {
        Choices = []; Message = $"Getting {tip.Name}…"; Fetch(tip); Font = (tip.Name, FontTip.Kept(folder, tip.Name)!); return null;
    });
    /// Gets a font from DaFont and keeps it. It has a folder of its own, so a mod can download at the same time.
    public void Fetch(FontTip tip) {
        var fonts = Path.Combine(folder, "Fonts"); var place = Directory.CreateDirectory(Path.Combine(fonts, Guid.NewGuid().ToString())).FullName;
        try {
            var zip = Path.Combine(place, "font.zip"); FromDaFont(tip, zip);
            var found = ModFiles.Font(ModFiles.Unpack(zip, Path.Combine(place, "in"))) ?? throw new NovaException("There is no font in this download.");
            File.Move(found.File, Path.Combine(fonts, tip.Id), true);
        } finally { Directory.Delete(place, true); }
    }
    public Task<Pack?> Pick(int index) => Run(() => (Choices.ElementAtOrDefault(index) ?? throw new NovaException("Pick one of the choices.")).Take());
    public Task<Pack?> Open(string file) => Run(() => { Choices = []; if (new FileInfo(file).Length > 600_000_000) throw new NovaException("That file is too large."); return ModFiles.IsArchive(file) ? Unpack(file, ModFiles.Title(file), null) : Take([(file, file)]); });
    Pack? Take(List<(string, string)> files) { Font = ModFiles.Font(files) ?? throw new NovaException("Nova found no sky, cursor, texture, sound or font for Roblox in this file."); return null; }
    static string Size(long bytes) => bytes < 1_000_000 ? $"{Math.Max(1, bytes / 1000)} KB" : $"{bytes / 1_000_000} MB";
    Pack? Offer(List<Choice> found) { if (found.Count == 1) return found[0].Take(); Choices = found; return null; }

    /// Only the site itself may answer.
    HttpResponseMessage Ask(string url, long? from = null, long? to = null, string site = "gamebanana.com", string name = "GameBanana") {
        using var ask = new HttpRequestMessage(HttpMethod.Get, url); if (from != null) ask.Headers.Range = new(from, to);
        var reply = client.Send(ask, HttpCompletionOption.ResponseHeadersRead);
        try {
            if (reply.RequestMessage?.RequestUri is not { Scheme: "https" } end || end.Host != site && !end.Host.EndsWith("." + site)) throw new NovaException("The download came from a different site, so Nova stopped it.");
            if ((int)reply.StatusCode != (from == null ? 200 : 206)) throw new NovaException((int)reply.StatusCode == 404 ? $"{name} can't find this file." : $"{name} didn't answer ({(int)reply.StatusCode}). Try again in a minute.");
            return reply;
        } catch { reply.Dispose(); throw; }
    }
    string Temporary(string name) { Directory.CreateDirectory(work); return Path.Combine(work, $"{++number}{name}"); }
    void Save(Stream from, string to, long size) { using var file = File.Create(to); ModFiles.Copy(from, file, size + 1_000_000, done => Message = $"Downloading… {Math.Min(100, done * 100 / Math.Max(1, size))}%"); }
    Pack? Get(ModPage page, ModFile file) {
        var url = $"https://gamebanana.com/dl/{file.Id}"; Message = "Downloading…";
        if (file.Size > 600_000_000 && !file.Name.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) throw new NovaException("This download is too large.");
        // From a big collection, only the part you pick is downloaded.
        if (file.Size > 20_000_000 && file.Name.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) try {
            List<(string Name, long Size)> inner; using (var zip = new ZipArchive(new Remote(this, url, file.Size))) inner = [.. zip.Entries.Where(e => ModFiles.IsArchive(e.FullName) && e.CompressedLength < 150_000_000).Select(e => (e.FullName, e.Length))];
            if (inner.Count > 1) return Offer([.. inner.Take(500).Select(part => new Choice(ModFiles.Title(part.Name), Size(part.Size), () => {
                Message = "Downloading…"; var to = Temporary(Path.GetExtension(part.Name)); using var zip = new ZipArchive(new Remote(this, url, file.Size));
                using (var from = zip.GetEntry(part.Name)!.Open()) Save(from, to, part.Size); return Unpack(to, ModFiles.Title(part.Name), page.Credit);
            }))]);
        } catch (Exception e) when (e is InvalidDataException or NovaException) { } // Then the whole file is needed.
        if (file.Size > 600_000_000) throw new NovaException("This download is too large.");
        var target = Temporary(Path.GetExtension(file.Name)); using (var reply = Ask(url)) Save(reply.Content.ReadAsStream(), target, file.Size);
        using (var saved = File.OpenRead(target)) if (!Convert.ToHexString(MD5.HashData(saved)).Equals(file.Md5, StringComparison.OrdinalIgnoreCase)) throw new NovaException("The download is damaged. Try again.");
        return Unpack(target, page.Name, page.Credit);
    }
    Pack? Unpack(string archive, string title, string? credit) {
        Message = "Unpacking…"; var files = ModFiles.Unpack(archive, Temporary("")); var looks = ModFiles.Looks(files, title, inner => ModFiles.Unpack(inner, Temporary("")));
        if (looks.Count == 0) return Take(files);
        return Offer([.. looks.Select(l => new Choice(l.Name, $"{l.Files.Count} files", () => Install(l, credit)))]);
    }
    /// Files that your Roblox doesn't have are left out, because Roblox would never read them.
    Pack Install(ModLook look, string? credit) {
        Message = "Getting it ready…"; var roblox = host.RobloxFolder ?? throw new NovaException("Install Roblox first.");
        var files = look.Files.Where(f => File.Exists(Path.Combine(roblox, f.Path))).ToList();
        if (files.Count == 0) throw new NovaException("This mod changes files that Roblox on Windows doesn't have.");
        if (files.Count > 250 || files.Sum(f => new FileInfo(f.File).Length) > 200_000_000) throw new NovaException("This mod is too big.");
        // Sides of different sizes would not fit together. shortcut: ready-made textures keep their own size, decode them if a mod mixes sizes.
        var side = files.Where(f => f.Path.Contains("/sky512_")).Select(f => File.ReadAllBytes(f.File)).Select(d => Dds.Is(d) ? Dds.Width(d) : Picture(d) ? host.PictureSide(d) : 0).DefaultIfEmpty().Max();
        var id = Guid.NewGuid().ToString(); var kept = new List<string>();
        try {
            foreach (var (path, file) in files) {
                var data = File.ReadAllBytes(file); var good = Path.GetExtension(path).ToLowerInvariant() switch {
                    ".png" => data.AsSpan().StartsWith((byte[])[0x89, 0x50, 0x4E, 0x47]) ? data : null, ".jpg" => data.AsSpan().StartsWith((byte[])[0xFF, 0xD8, 0xFF]) ? data : null, ".ogg" => data.AsSpan().StartsWith("OggS"u8) ? data : null,
                    ".mp3" => data.AsSpan().StartsWith("ID3"u8) || data is [0xFF, >= 0xE0, ..] ? data : null,
                    _ => Dds.Is(data) ? data : Picture(data) ? Texture(data, path.Contains("/sky512_") ? side : host.PictureSide(data)) : null // Many sky mods hold plain pictures, so those become the format of Roblox's own sky.
                };
                if (good == null) continue;
                var to = Path.Combine(packs, id, "files", path); Directory.CreateDirectory(Path.GetDirectoryName(to)!); File.WriteAllBytes(to, good); kept.Add(path);
            }
            if (kept.Count == 0) throw new NovaException("The files in this mod are damaged or not the kind Roblox uses.");
            var pack = new Pack(id, look.Name, kept, credit); File.WriteAllText(Path.Combine(packs, id, "pack.json"), JsonSerializer.Serialize(pack));
            Packs.Add(pack); Sort(); return pack;
        } catch { if (Directory.Exists(Path.Combine(packs, id))) Directory.Delete(Path.Combine(packs, id), true); throw; }
    }
    static bool Picture(byte[] d) => d.AsSpan().StartsWith((byte[])[0x89, 0x50, 0x4E, 0x47]) || d.AsSpan().StartsWith((byte[])[0xFF, 0xD8, 0xFF]);
    byte[] Texture(byte[] picture, int wanted) { var size = 4; while (size < Math.Min(2048, wanted)) size *= 2; return Dds.Make(host.PictureSquare(picture, size), size); }
    /// The files of the mods that are on, in order.
    public IEnumerable<(string Path, byte[] Data)> Files(IEnumerable<string> ids) {
        foreach (var id in ids) foreach (var path in (Packs.FirstOrDefault(p => p.Id == id) ?? throw new NovaException("A mod that is on is missing. Turn it off and get it again.")).Files) yield return (path, File.ReadAllBytes(Path.Combine(Within(id), "files", path)));
    }
    /// A file on GameBanana that is only downloaded where it's read.
    sealed class Remote(Shop shop, string url, long length) : Stream {
        const int Block = 1 << 20; long start = -1; byte[] block = [];
        public override int Read(byte[] buffer, int offset, int count) => Read(buffer.AsSpan(offset, count));
        public override int Read(Span<byte> to) {
            if (Position >= length) return 0;
            if (Position / Block * Block != start) {
                start = Position / Block * Block; using var reply = shop.Ask(url, start, Math.Min(length, start + Block) - 1); var all = new MemoryStream(); ModFiles.Copy(reply.Content.ReadAsStream(), all, Block);
                block = all.ToArray(); if (block.Length != Math.Min(length, start + Block) - start) { start = -1; throw new IOException("Part of the download is missing."); }
            }
            var n = Math.Min(to.Length, block.Length - (int)(Position - start)); block.AsSpan((int)(Position - start), n).CopyTo(to); Position += n; return n;
        }
        public override long Position { get; set; } public override long Length => length; public override bool CanRead => true; public override bool CanSeek => true; public override bool CanWrite => false;
        public override long Seek(long offset, SeekOrigin origin) => Position = offset + (origin == SeekOrigin.Begin ? 0 : origin == SeekOrigin.Current ? Position : length);
        public override void Flush() { } public override void SetLength(long value) => throw new NotSupportedException(); public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
    }
}
