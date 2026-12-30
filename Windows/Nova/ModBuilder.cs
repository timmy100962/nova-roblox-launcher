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
    const string Exe = RobloxFinder.Name + ".exe";
    sealed record Copy(string Folder, string Version);
    readonly string root = Path.Combine(folder, "Roblox"); DateTime looked; string? ready; string message = "";
    string Current => Path.Combine(root, "current.json");
    public bool Busy { get; private set; }

    /// The folder of the Roblox you installed.
    static string? Installed() {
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
            looked = DateTime.UtcNow; ready = null;
            try {
                if (!File.Exists(Current) || JsonSerializer.Deserialize<Copy>(File.ReadAllText(Current)) is not { } copy || !Guid.TryParse(copy.Folder, out _)) return null;
                var exe = Path.Combine(root, copy.Folder, Exe);
                if (!File.Exists(exe)) return null;
                if (Installed() is { } now && Path.GetFileName(now) != copy.Version) message = "Roblox was updated, so this copy is too old. Build it again. Until then Nova opens your normal Roblox.";
                else ready = exe;
            } catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
            return ready;
        }
    }
    public JsonObject Status() => new() { ["ready"] = Ready != null, ["built"] = File.Exists(Current), ["busy"] = Busy, ["message"] = message };
    /// Opens the copy, with a Roblox link or without one.
    public bool Open(string? link) {
        if (Ready is not { } exe) return false;
        Process.Start(new ProcessStartInfo(exe, link == null ? [] : [link]) { WorkingDirectory = Path.GetDirectoryName(exe) })?.Dispose(); return true;
    }
    public async Task Build(Mods mods) {
        if (Busy) return;
        Busy = true; message = "Building your copy. This can take a minute…";
        try { await Task.Run(() => Make(mods)); message = "Your copy is ready. Play and Join in Nova open it now."; }
        catch (Exception e) { message = "The copy was not built. " + e.Message; }
        finally { Busy = false; looked = default; }
    }
    public void Remove() {
        if (Busy) return;
        File.Delete(Current); Clean(null); looked = default; message = "The copy is deleted. Nova opens your normal Roblox.";
    }

    void Make(Mods mods) {
        if (new[] { mods.Font, mods.Cursor, mods.Sound, mods.Texture }.All(m => m == Mods.Original)) throw new NovaException("Pick a font, pointer, sound or texture first.");
        var source = Installed() ?? throw new NovaException("Install Roblox first, and open it once.");
        CheckSigned(Path.Combine(source, Exe));
        var files = new DirectoryInfo(source).GetFiles("*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint });
        Directory.CreateDirectory(root); var size = files.Sum(f => f.Length) + 500_000_000;
        if (new DriveInfo(Path.GetPathRoot(root)!).AvailableFreeSpace < size) throw new NovaException($"You need about {size / 1_000_000} MB of free space.");
        var id = Guid.NewGuid().ToString(); var copy = Path.Combine(root, id);
        try {
            foreach (var f in files) { var to = Path.Combine(copy, Path.GetRelativePath(source, f.FullName)); Directory.CreateDirectory(Path.GetDirectoryName(to)!); f.CopyTo(to).IsReadOnly = false; }
            // Only pictures, sounds and fonts change, so Roblox's own signature on the program has to stay valid.
            Change(copy, mods); CheckSigned(Path.Combine(copy, Exe));
            File.WriteAllText(Current + ".new", JsonSerializer.Serialize(new Copy(id, Path.GetFileName(source)))); File.Move(Current + ".new", Current, true);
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
    void Change(string copy, Mods mods) {
        bool Put(string path, byte[] data) { var file = Path.Combine(copy, "content", path); if (!File.Exists(file)) return false; File.WriteAllBytes(file, data); return true; }
        if (mods.Texture != Mods.Original) {
            var done = false;
            foreach (var (file, target) in new[] { ("LoadingBKG", @"textures\ui\LoadingBKG.png"), ("GuiImagePlaceholder", @"textures\ui\GuiImagePlaceholder.png"), ("Grid128", @"textures\grid2.png"), ("Grid256", @"textures\grid4.png"), ("Grid512", @"textures\grid16.png") }) done |= Put(target, Preset($"Textures/{mods.Texture}/{file}.png"));
            if (!done) throw new NovaException("This Roblox version keeps its textures somewhere else.");
        }
        if (mods.Cursor != Mods.Original) {
            var image = Pointer(mods.Cursor == Mods.Own ? File.ReadAllBytes(Own("cursor")) : Preset($"Cursors/{mods.Cursor.Replace(" ", "")}.png")); var done = false;
            foreach (var target in new[] { @"textures\ArrowCursor.png", @"textures\ArrowFarCursor.png", @"textures\Cursors\KeyboardMouse\ArrowCursor.png", @"textures\Cursors\KeyboardMouse\ArrowFarCursor.png" }) done |= Put(target, image);
            if (!done) throw new NovaException("This Roblox version keeps its pointer somewhere else.");
        }
        if (mods.Sound != Mods.Original && !Put(@"sounds\ouch.ogg", mods.Sound == Mods.Own ? File.ReadAllBytes(Own("sound")) : Preset($"Sounds/{mods.Sound.Replace(" ", "")}.ogg"))) throw new NovaException("This Roblox version has no death sound to change.");
        if (mods.Font != Mods.Original) {
            var data = mods.Font == Mods.Own ? File.ReadAllBytes(Own("font")) : Preset($"Fonts/Nova{mods.Font.Replace(" ", "")}.ttf"); var name = data[0] == 'O' ? "NovaCustomFont.otf" : "NovaCustomFont.ttf";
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
    static byte[] Preset(string name) {
        using var stream = typeof(ModBuilder).Assembly.GetManifestResourceStream("presets/" + name) ?? throw new NovaException("A preset is missing: " + name);
        var all = new byte[stream.Length]; stream.ReadExactly(all); return all;
    }
    static byte[] Pointer(byte[] png) {
        using var image = Image.FromStream(new MemoryStream(png)); using var small = new Bitmap(64, 64, PixelFormat.Format32bppArgb); using var g = Graphics.FromImage(small);
        var scale = Math.Min(64f / image.Width, 64f / image.Height); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(image, 0, 0, image.Width * scale, image.Height * scale);
        var result = new MemoryStream(); small.Save(result, ImageFormat.Png); return result.ToArray();
    }

    string Own(string kind) => Path.Combine(folder, "mod-" + kind);
    public static string Filter(string kind) => kind switch { "font" => "Fonts|*.ttf;*.otf", "cursor" => "PNG pictures|*.png", "sound" => "OGG sounds|*.ogg", _ => throw new NovaException("Unknown request.") };
    /// Checks a file you picked and keeps a copy of it.
    public void Keep(string kind, string file) {
        if (new FileInfo(file).Length > (kind == "font" ? 12_000_000 : kind == "sound" ? 8_000_000 : 2_000_000)) throw new NovaException("That file is too large.");
        var data = File.ReadAllBytes(file); bool Starts(params byte[] with) => data.AsSpan().StartsWith(with);
        var good = kind switch { "font" => Starts(0, 1, 0, 0) || Starts("OTTO"u8.ToArray()), "sound" => Starts("OggS"u8.ToArray()), _ => Starts(0x89, 0x50, 0x4E, 0x47) };
        if (good && kind == "cursor") try { using var image = Image.FromStream(new MemoryStream(data)); good = image.Width <= 1024 && image.Height <= 1024; } catch (ArgumentException) { good = false; }
        if (!good) throw new NovaException(kind switch { "font" => "Choose a valid TTF or OTF font.", "sound" => "Choose a valid OGG sound.", _ => "Choose a PNG picture up to 1024 pixels." });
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
