using System.Diagnostics;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Security.Cryptography.X509Certificates;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Win32;

namespace Nova;

/// Builds a separate copy of Roblox with your own font, pointer, sound and pictures. It never writes to the Roblox you installed.
sealed class ModBuilder(string folder) {
    const string Exe = RobloxApp.Name + ".exe";
    /// `Mods` is what was picked when it was built.
    sealed record Copy(string Folder, string Version, string? Mods = null);
    readonly string root = Path.Combine(folder, "Roblox"); DateTime looked; string? ready; string message = "", holds = ""; bool failed;
    string Current => Path.Combine(root, "current.json");
    public bool Busy { get; private set; }

    /// The folder of the Roblox you installed.
    public static string? Installed() {
        using var key = Registry.ClassesRoot.OpenSubKey(@"roblox\shell\open\command");
        var command = key?.GetValue(null) as string ?? "";
        if (command.StartsWith('"') && Path.GetDirectoryName(command.Split('"')[1]) is { } used && Path.GetFileName(used).StartsWith("version-") && File.Exists(Path.Combine(used, Exe))) return used;
        var versions = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Roblox", "Versions");
        return Directory.Exists(versions) ? Directory.GetDirectories(versions, "version-*").Where(d => File.Exists(Path.Combine(d, Exe))).MaxBy(d => File.GetLastWriteTimeUtc(Path.Combine(d, Exe))) : null;
    }
    /// The copy's program, or null when there is no copy or Roblox was updated since.
    public string? Ready {
        get {
            if (Busy) return null;
            if (DateTime.UtcNow - looked < TimeSpan.FromSeconds(5)) return ready;
            looked = DateTime.UtcNow; ready = null; holds = "";
            try {
                if (!File.Exists(Current) || JsonSerializer.Deserialize<Copy>(File.ReadAllText(Current)) is not { } copy || !Guid.TryParse(copy.Folder, out _)) return null;
                var exe = Path.Combine(root, copy.Folder, Exe);
                if (!File.Exists(exe)) return null;
                if (Installed() is { } now && Path.GetFileName(now) != copy.Version) message = "Roblox was updated, so this copy is too old. Build it again. Until then Nova opens your normal Roblox.";
                else (ready, holds) = (exe, copy.Mods ?? "");
            } catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
            return ready;
        }
    }
    /// `fresh` says that everything you picked is in the copy.
    public JsonObject Status(Mods now) => new() { ["ready"] = Ready != null, ["built"] = File.Exists(Current), ["busy"] = Busy, ["message"] = message, ["failed"] = failed, ["fresh"] = Ready != null && holds == JsonSerializer.Serialize(now) };
    /// Opens the copy, with a Roblox link or without one.
    public bool Open(string? link) {
        if (Ready is not { } exe) return false;
        Process.Start(new ProcessStartInfo(exe, link == null ? [] : [link]) { WorkingDirectory = Path.GetDirectoryName(exe) })?.Dispose(); return true;
    }
    /// `packs` gives the files of the downloaded mods that are on.
    public async Task Build(Mods mods, Func<IEnumerable<(string Path, byte[] Data)>> packs, bool open) {
        if (Busy) return;
        Busy = true; failed = false; message = "Building your copy. This can take a minute…";
        try { await Task.Run(() => Make(mods, packs)); message = "Your copy is ready. Play and Join in Nova open it now."; }
        catch (Exception e) { failed = true; message = "The copy was not built. " + e.Message; }
        finally { Busy = false; looked = default; }
        if (open && !failed) message = RobloxFinder.Running().Count > 0 ? "Your copy is ready. Close Roblox, then press Launch Roblox." : Open(null) ? "Your copy is ready and Roblox is opening." : message;
    }
    public void Remove() {
        if (Busy) return;
        File.Delete(Current); Clean(null); looked = default; failed = false; message = "The copy is deleted. Nova opens your normal Roblox.";
    }

    void Make(Mods mods, Func<IEnumerable<(string, byte[])>> packs) {
        if (!mods.Any) throw new NovaException("Choose a mod first, like a sky below.");
        var source = Installed() ?? throw new NovaException("Install Roblox first, and open it once.");
        CheckSigned(Path.Combine(source, Exe));
        var files = new DirectoryInfo(source).GetFiles("*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint });
        Directory.CreateDirectory(root); var size = files.Sum(f => f.Length) + 500_000_000;
        if (new DriveInfo(Path.GetPathRoot(root)!).AvailableFreeSpace < size) throw new NovaException($"You need about {size / 1_000_000} MB of free space.");
        var id = Guid.NewGuid().ToString(); var copy = Path.Combine(root, id);
        try {
            foreach (var f in files) { var to = Path.Combine(copy, Path.GetRelativePath(source, f.FullName)); Directory.CreateDirectory(Path.GetDirectoryName(to)!); f.CopyTo(to).IsReadOnly = false; }
            // Only pictures, sounds, fonts and settings change, so Roblox's own signature on the program has to stay valid.
            Change(copy, mods, packs()); CheckSigned(Path.Combine(copy, Exe));
            File.WriteAllText(Current + ".new", JsonSerializer.Serialize(new Copy(id, Path.GetFileName(source), JsonSerializer.Serialize(mods)))); File.Move(Current + ".new", Current, true);
        } catch { if (Directory.Exists(copy)) Directory.Delete(copy, true); throw; }
        Clean(id);
    }
    /// Deletes Nova's other copies. One that is open can't be renamed, so it stays whole until next time.
    void Clean(string? keep) {
        if (!Directory.Exists(root)) return;
        foreach (var old in Directory.GetDirectories(root)) {
            var name = Path.GetFileName(old);
            if (name == keep || !Guid.TryParse(name.Replace(".old", ""), out _)) continue;
            try { var gone = name.EndsWith(".old") ? old : old + ".old"; if (gone != old) Directory.Move(old, gone); Directory.Delete(gone, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }
    static readonly string[] Arrows = ["ArrowCursor.png", "ArrowFarCursor.png"], Sides = ["ft", "lf", "bk", "rt", "up", "dn"];
    /// Everything here is on Roblox's public list of settings that players may change. Roblox ignores every other one.
    static readonly Dictionary<string, JsonNode> Fast = new() {
        ["DFFlagTextureQualityOverrideEnabled"] = true, ["DFIntTextureQualityOverride"] = 0, ["DFIntDebugFRMQualityLevelOverride"] = 1, ["FIntDebugForceMSAASamples"] = 1, ["FIntFRMMaxGrassDistance"] = 0, ["FIntFRMMinGrassDistance"] = 0,
        ["DFIntCSGLevelOfDetailSwitchingDistance"] = 0, ["DFIntCSGLevelOfDetailSwitchingDistanceL12"] = 0, ["DFIntCSGLevelOfDetailSwitchingDistanceL23"] = 0, ["DFIntCSGLevelOfDetailSwitchingDistanceL34"] = 0
    };
    internal void Change(string copy, Mods mods, IEnumerable<(string Path, byte[] Data)> packs) {
        bool Put(string path, byte[] data) { var file = Path.Combine(copy, path); if (!File.Exists(file)) return false; File.WriteAllBytes(file, data); return true; }
        bool PutAll(IEnumerable<string> paths, byte[] data) => paths.Count(p => Put(p, data)) > 0;
        // Many cursor mods have the tip in the corner, but Roblox clicks with the middle of the picture.
        foreach (var (path, data) in packs) if (ModFiles.Allowed(path)) Put(path, Arrows.Contains(Path.GetFileName(path)) ? Pointer(data, null) : data);
        if (mods.Sky != Mods.Original) {
            var done = false; foreach (var side in Sides) done |= Put($"PlatformContent/pc/textures/sky/sky512_{side}.tex", SkySide(mods.Sky, side));
            if (!done) throw new NovaException("This Roblox version keeps its sky somewhere else.");
        }
        if (mods.Loading.Style != Mods.Original) {
            using var art = HomeArt.Draw(mods.Loading, folder, "loading-picture"); var png = new MemoryStream(); art.Save(png, ImageFormat.Png);
            if (!Put("content/textures/ui/LoadingBKG.png", png.ToArray())) throw new NovaException("This Roblox version keeps its loading picture somewhere else.");
        }
        if (mods.Cursor != Mods.Original && !PutAll(Arrows.SelectMany(a => new[] { "content/textures/" + a, "content/textures/Cursors/KeyboardMouse/" + a }), Cursor(mods)!)) throw new NovaException("This Roblox version keeps its pointer somewhere else.");
        if (mods.ShiftLock is { } look && !Put("content/textures/MouseLockedCursor.png", look.Png())) throw new NovaException("This Roblox version keeps its Shift Lock picture somewhere else.");
        var flags = new Dictionary<string, JsonNode>();
        if (mods.Quality >= 0) { flags["DFFlagTextureQualityOverrideEnabled"] = true; flags["DFIntTextureQualityOverride"] = mods.Quality; }
        if (mods.Smooth > 0) flags["FIntDebugForceMSAASamples"] = mods.Smooth;
        if (mods.Fps) foreach (var (name, value) in Fast) flags[name] = value;
        if (mods.Fps || mods.Plain) {
            // Roblox may drop a texture in an update, so missing ones are fine.
            foreach (var name in new[] { "studs", "plastic/diffuse", "plastic/normal", "plastic/normaldetail" }.Concat(Enumerable.Range(1, 25).Select(i => $"water/normal_{i:00}"))) {
                var path = $"PlatformContent/pc/textures/{name}.dds"; var file = Path.Combine(copy, path);
                if (File.Exists(file) && Dds.Flat(File.ReadAllBytes(file)) is { } plain) Put(path, plain);
            }
        }
        if (flags.Count > 0) {
            var file = Path.Combine(copy, "ClientSettings", "ClientAppSettings.json"); Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            var all = (File.Exists(file) ? JsonNode.Parse(File.ReadAllText(file)) as JsonObject : null) ?? []; foreach (var (name, value) in flags) all[name] = value.DeepClone();
            File.WriteAllText(file, all.ToJsonString());
        }
        if (mods.Sound != Mods.Original && !Put("content/sounds/" + mods.Target, mods.Sound == Mods.Own ? File.ReadAllBytes(Own("sound")) : Preset($"Sounds/{mods.Sound.Replace(" ", "")}.ogg"))) throw new NovaException("This Roblox version doesn't have that sound to change.");
        if (mods.Emoji != Mods.Original) {
            const string path = "content/fonts/TwemojiMozilla.ttf"; var file = Path.Combine(copy, path);
            if (!File.Exists(file) || EmojiFont.Recolor(File.ReadAllBytes(file), mods.Emoji) is not { } colored) throw new NovaException("This Roblox version keeps its emojis somewhere else."); Put(path, colored);
        }
        foreach (var (spot, sound) in mods.Sounds) {
            var data = sound == Mods.Own ? File.ReadAllBytes(Own("move-" + spot)) : Preset($"Sounds/{sound.Replace(" ", "")}.ogg"); if (!MoveSound.Spots.ContainsKey(spot) || !MoveSound.Fits(data)) throw new NovaException("Choose the movement sounds again.");
            if (!Put("content/sounds/" + spot, data)) throw new NovaException($"This Roblox version keeps the sound for {MoveSound.Spots[spot]} somewhere else.");
        }
        if (mods.Font != Mods.Original) {
            var data = mods.Font == Mods.Own ? File.ReadAllBytes(Own("font")) : FontTip.Kept(folder, mods.Font) is { } kept ? File.ReadAllBytes(kept) : Font(mods.Font); var name = data[0] == 'O' ? "NovaCustomFont.otf" : "NovaCustomFont.ttf";
            var fonts = Path.Combine(copy, "content", "fonts"); var families = Path.Combine(fonts, "families");
            if (!Directory.Exists(families)) throw new NovaException("This Roblox version has no local fonts to change.");
            File.WriteAllBytes(Path.Combine(fonts, name), data);
            foreach (var file in Directory.GetFiles(families, "*.json")) {
                if (JsonNode.Parse(File.ReadAllText(file)) is not JsonObject family || family["faces"] is not JsonArray faces) continue;
                foreach (var face in faces.OfType<JsonObject>()) face["assetId"] = "rbxasset://fonts/" + name;
                File.WriteAllText(file, family.ToJsonString());
            }
        }
    }
    internal static byte[] Preset(string name) {
        using var stream = typeof(ModBuilder).Assembly.GetManifestResourceStream("presets/" + name) ?? throw new NovaException("A preset is missing: " + name);
        var all = new byte[stream.Length]; stream.ReadExactly(all); return all;
    }
    internal static byte[] Font(string name) => Preset(typeof(ModBuilder).Assembly.GetManifestResourceNames().Where(n => n.StartsWith("presets/Fonts/")).Select(n => n["presets/".Length..]).FirstOrDefault(n => Mods.FontFile(name, Path.GetFileNameWithoutExtension(n))) ?? "Fonts/" + name);
    /// One side of a sky, twice as wide as Roblox's own. A little grain hides color steps.
    static byte[] SkySide(string sky, string side) {
        var pixels = Square(Preset($"Skies/{sky.ToLowerInvariant().Replace(' ', '-')}-{side}.jpg"), 2048); var grain = new Random(1);
        for (var i = 0; i < pixels.Length; i++) if (i % 4 != 3) pixels[i] = (byte)Math.Clamp(pixels[i] + (i % 4 == 1 ? grain.Next(-1, 2) : grain.Next(-3, 4)), 0, 255);
        return Dds.Make(pixels, 2048);
    }

    /// The pointer you picked, the way Roblox gets it. Null when it's Roblox's own.
    public byte[]? Cursor(Mods mods) => mods.Cursor switch {
        Mods.Original => null, Mods.Own => Pointer(File.ReadAllBytes(Own("cursor")), mods.Tip), Mods.Colored => Pointer(Arrow(mods.Arrow), true), Mods.Drawn => (mods.Aim ?? new()).Png(),
        var name => Pointer(Preset($"Cursors/{name.Replace(" ", "")}.png"), mods.Tip)
    };
    static byte[] Arrow(string color) {
        using var picture = new Bitmap(64, 64, PixelFormat.Format32bppArgb); using var g = Graphics.FromImage(picture); g.SmoothingMode = SmoothingMode.AntiAlias;
        Point[] shape = [new(7, 7), new(12, 54), new(24, 41), new(34, 59), new(42, 54), new(32, 37), new(53, 34)];
        using var fill = new SolidBrush(ColorTranslator.FromHtml(color)); using var line = new Pen(Color.White, 3) { LineJoin = LineJoin.Round }; g.FillPolygon(fill, shape); g.DrawPolygon(line, shape); return Png(picture);
    }
    static byte[] Png(Bitmap picture) { var result = new MemoryStream(); picture.Save(result, ImageFormat.Png); return result.ToArray(); }
    /// A 64 pixel cursor. Roblox points with the middle of the picture, so an arrow's tip has to go there. Without `tip`, Nova looks at the picture.
    static byte[] Pointer(byte[] png, bool? tip) {
        using var image = Load(png); using var small = new Bitmap(64, 64, PixelFormat.Format32bppArgb); using var g = Graphics.FromImage(small);
        var scale = Math.Min(64f / image.Width, 64f / image.Height); float w = image.Width * scale, h = image.Height * scale;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.DrawImage(image, (64 - w) / 2, (64 - h) / 2, w, h);
        if (tip == false || ArrowTip.Find(Pixels(small), tip == true) is not { } found) return Png(small);
        using var moved = new Bitmap(64, 64, PixelFormat.Format32bppArgb); using var m = Graphics.FromImage(moved); var half = 32f / found.Long;
        m.InterpolationMode = InterpolationMode.HighQualityBicubic; m.PixelOffsetMode = PixelOffsetMode.HighQuality; m.DrawImage(small, 32 - found.X * half, 32 - found.Y * half, 64 * half, 64 * half); return Png(moved);
    }
    static Image Load(byte[] picture) { try { return Image.FromStream(new MemoryStream(picture)); } catch (ArgumentException) { throw new NovaException("A picture in this mod is damaged."); } }
    /// RGBA, row by row.
    static byte[] Pixels(Bitmap picture) {
        var data = picture.LockBits(new(Point.Empty, picture.Size), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try { var all = new byte[picture.Width * picture.Height * 4]; Marshal.Copy(data.Scan0, all, 0, all.Length); for (var i = 0; i < all.Length; i += 4) (all[i], all[i + 2]) = (all[i + 2], all[i]); return all; } finally { picture.UnlockBits(data); }
    }
    public static int Side(byte[] picture) { using var image = Load(picture); return Math.Max(image.Width, image.Height); }
    public static byte[] Square(byte[] picture, int side) {
        using var image = Load(picture); using var square = new Bitmap(side, side, PixelFormat.Format32bppArgb); using var g = Graphics.FromImage(square); using var edges = new ImageAttributes(); edges.SetWrapMode(WrapMode.TileFlipXY);
        g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.DrawImage(image, new(0, 0, side, side), 0, 0, image.Width, image.Height, GraphicsUnit.Pixel, edges); return Pixels(square);
    }

    public string Own(string kind) => Path.Combine(folder, "mod-" + kind);
    public static string Filter(string kind) => kind switch { "font" => "Fonts|*.ttf;*.otf;*.zip;*.rar;*.7z", "cursor" => "PNG pictures|*.png", "sound" => "OGG sounds|*.ogg", "move" => "MP3 and OGG sounds|*.mp3;*.ogg", "mod" => "Mods and fonts|*.zip;*.rar;*.7z;*.ttf;*.otf", _ => throw new NovaException("Unknown request.") };
    public void KeepMove(string spot, string file) { if (new FileInfo(file).Length > 2_000_000 || File.ReadAllBytes(file) is var data && !MoveSound.Fits(data)) throw new NovaException("Pick an MP3 or OGG file up to 2 MB."); File.Copy(file, Own("move-" + spot), true); }
    /// Checks a file you picked and keeps a copy of it.
    public void Keep(string kind, string file) {
        if (new FileInfo(file).Length > (kind == "sound" ? 8_000_000 : 2_000_000)) throw new NovaException("That file is too large.");
        var data = File.ReadAllBytes(file); bool Starts(params byte[] with) => data.AsSpan().StartsWith(with);
        var good = kind == "sound" ? Starts("OggS"u8.ToArray()) : Starts(0x89, 0x50, 0x4E, 0x47);
        if (good && kind == "cursor") try { using var image = Image.FromStream(new MemoryStream(data)); good = image.Width <= 1024 && image.Height <= 1024; } catch (ArgumentException) { good = false; }
        if (!good) throw new NovaException(kind == "sound" ? "Choose a valid OGG sound." : "Choose a PNG picture up to 1024 pixels.");
        File.WriteAllBytes(Own(kind), data);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct TrustFile { public int Size; public string Path; public nint Handle, Subject; }
    [StructLayout(LayoutKind.Sequential)] struct Trust { public int Size; public nint Policy, Client; public uint Ui, Revocation, Kind; public nint File; public uint Action; public nint State, Url; public uint Flags, Context; public nint Settings; }
    [DllImport("wintrust.dll")] static extern int WinVerifyTrust(nint window, in Guid action, in Trust data);
    /// Refuses a Roblox that Roblox didn't sign, or that someone changed.
    static void CheckSigned(string exe) {
        var file = new TrustFile { Size = Marshal.SizeOf<TrustFile>(), Path = exe }; var pointer = Marshal.AllocHGlobal(file.Size); Marshal.StructureToPtr(file, pointer, false); int result;
        try { result = WinVerifyTrust(-1, new Guid("00AAC56B-CD44-11D0-8CC2-00C04FC295EE"), new Trust { Size = Marshal.SizeOf<Trust>(), Ui = 2, Kind = 1, File = pointer }); }
        finally { Marshal.DestroyStructure<TrustFile>(pointer); Marshal.FreeHGlobal(pointer); }
#pragma warning disable SYSLIB0057 // .NET has no other way to read who signed a program.
        if (result != 0 || !X509Certificate.CreateFromSignedFile(exe).Subject.Contains("Roblox Corporation")) throw new NovaException("Nova only copies a Roblox that is signed by Roblox. Install it again from roblox.com.");
#pragma warning restore SYSLIB0057
    }
}
