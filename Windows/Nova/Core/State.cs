using System.Text.Json;
using System.Text.RegularExpressions;

namespace Nova;

public sealed class Game { public Guid Id { get; set; } = Guid.NewGuid(); public string Name { get; set; } = ""; public string Place { get; set; } = ""; public string? Link { get; set; } public bool Favorite { get; set; } public DateTime? Played { get; set; } }
public sealed class Bookmark { public string Place { get; set; } = ""; public string Server { get; set; } = ""; public string Name { get; set; } = ""; public DateTime Date { get; set; } }
public sealed class Note { public Guid Id { get; set; } = Guid.NewGuid(); public string Text { get; set; } = ""; public bool Done { get; set; } }
public sealed class Theme {
    public string Name { get; set; } = "Nova Violet"; public string Accent { get; set; } = "#9B7BFF"; public string Second { get; set; } = "#41DDE8";
    public string Background { get; set; } = "#10121E"; public string Surface { get; set; } = "#1B1E30";
    public static readonly Theme[] BuiltIn = [new(),
        new() { Name = "Aqua Circuit", Accent = "#28E1C0", Second = "#58A8FF", Background = "#0B1920", Surface = "#162B35" },
        new() { Name = "Solar Ember", Accent = "#FF8A48", Second = "#FFD36A", Background = "#201414", Surface = "#302024" },
        new() { Name = "Arctic Signal", Accent = "#80B9FF", Second = "#C7E6FF", Background = "#101928", Surface = "#1A2B40" }];
}
public sealed class Shader {
    /// In the order the shader code numbers them.
    public static readonly string[] Looks = ["Off", "Deep Shadows", "Everything Glass", "Cinematic", "Golden Hour", "Moonlight", "Vivid"];
    public string Look { get; set; } = "Off"; public double Strength { get; set; } = 1;
}
public sealed class Home {
    public static readonly string[] Styles = ["Original", "Solid color", "Gradient", "Image"];
    public string Style { get; set; } = "Original"; public string Color { get; set; } = "#10121E"; public string Second { get; set; } = "#34245A";
    /// Changes with every new picture, so Nova knows to load it again.
    public int Picture { get; set; }
}
public sealed class Circle {
    public static readonly Dictionary<string, double> Speeds = new() { ["Slow"] = 0.55, ["Normal"] = 0.35, ["Fast"] = 0.22 };
    public static readonly int[] Times = [1, 3, 5, 10, 15];
    public string Speed { get; set; } = "Normal"; public int Minutes { get; set; } = 3;
}
public sealed class Hud {
    public static readonly string[] Corners = ["topLeft", "topRight", "bottomLeft", "bottomRight"];
    public bool Enabled { get; set; } = true; public string Corner { get; set; } = "topRight"; public bool Open { get; set; }
}

/// What goes into your own copy of Roblox.
public sealed class Mods {
    public const string Original = "Original", Own = "My file";
    /// The names match the files in Resources/Presets.
    public static readonly Dictionary<string, string[]> Choices = new() {
        ["font"] = ["Pixel Blocks", "Soft Arcade", "Terminal", "Dot Matrix", "Micro Dots", "Ring Dot", "Diamond Pixel", "Hex Pixel", "Soft Tile", "Scanline", "Stencil Cut", "Circuit Trace", "Cross Pixel", "Outline Tile", "Double Tile", "Slant Block", "Wide Block", "Narrow Block", "Bar Code", "Brick Pixel", "Star Pixel", "Neon Slash", "Corner Pixel", "Triangle Tile", "Octagon Pixel", "Split Horizontal", "Split Vertical", "Checker Tile", "Fine Grid", "Wire Matrix", "Signal Dot", "Double Slash", "Arrow Pixel", "Wave Tile", "Diamond Ring", "Half Tone", "Square Ring", "Step Pixel", "Line Matrix"],
        ["cursor"] = ["Violet Arrow", "Mint Arrow", "Amber Arrow", "Violet Pixel", "Mint Pixel", "Amber Pixel"],
        ["sound"] = ["Brick Clatter", "Soft Pop", "Digital Blip", "Retro Hit"],
        ["texture"] = ["Violet", "Mint", "Amber"]
    };
    public string Font { get; set; } = Original; public string Cursor { get; set; } = Original; public string Sound { get; set; } = Original; public string Texture { get; set; } = Original;
    public void Set(string kind, string name) { switch (kind) { case "font": Font = name; break; case "cursor": Cursor = name; break; case "sound": Sound = name; break; case "texture": Texture = name; break; } }
    public bool Good() => new[] { ("font", Font), ("cursor", Cursor), ("sound", Sound), ("texture", Texture) }.All(m => m.Item2 == Original || m.Item2 == Own && m.Item1 != "texture" || Choices[m.Item1].Contains(m.Item2));
}

public sealed partial class NovaState {
    public List<Game> Games { get; set; } = [new() { Name = "Adopt Me!", Place = "920587237", Favorite = true }, new() { Name = "Blox Fruits", Place = "2753915549", Favorite = true }, new() { Name = "Brookhaven RP", Place = "4924922222", Favorite = true }];
    public Bookmark? LastServer { get; set; }
    public List<Bookmark> History { get; set; } = [];
    public List<Bookmark> Saved { get; set; } = [];
    public List<Note> Notes { get; set; } = [];
    public Theme Theme { get; set; } = new();
    public Shader Shader { get; set; } = new();
    public Home Home { get; set; } = new();
    public Circle Circle { get; set; } = new();
    public Mods Mods { get; set; } = new();
    public Hud Hud { get; set; } = new();
    public DailyProgress Daily { get; set; } = new();
    public bool RegionLookup { get; set; }

    [GeneratedRegex("^#?[0-9A-Fa-f]{6}$")] private static partial Regex Hex();
    public static string? Color(string? value) => value != null && Hex().IsMatch(value.Trim()) ? "#" + value.Trim().TrimStart('#').ToUpperInvariant() : null;
    static bool Good(Bookmark? b) => b != null && RobloxLinks.ServerUrl(b.Place, b.Server) != null;
    /// Someone may have edited the file, so nothing in it is trusted.
    NovaState Checked() {
        Games = (Games ?? []).Where(g => g != null && RobloxLinks.ValidId(g.Place) == g.Place && (g.Link == null || RobloxLinks.PrivateUrl(g.Link) != null)).ToList();
        History = (History ?? []).Where(Good).ToList(); Saved = (Saved ?? []).Where(Good).ToList(); if (!Good(LastServer)) LastServer = null;
        Notes = (Notes ?? []).Where(n => n?.Text != null).ToList();
        var plain = new Theme(); Theme ??= plain;
        Theme.Accent = Color(Theme.Accent) ?? plain.Accent; Theme.Second = Color(Theme.Second) ?? plain.Second; Theme.Background = Color(Theme.Background) ?? plain.Background; Theme.Surface = Color(Theme.Surface) ?? plain.Surface;
        Shader ??= new(); if (!Shader.Looks.Contains(Shader.Look)) Shader.Look = "Off"; Shader.Strength = Math.Clamp(Shader.Strength, 0, 1);
        Home ??= new(); if (!Home.Styles.Contains(Home.Style)) Home.Style = "Original"; Home.Color = Color(Home.Color) ?? "#10121E"; Home.Second = Color(Home.Second) ?? "#34245A";
        Circle ??= new(); if (!Circle.Speeds.ContainsKey(Circle.Speed ?? "") || !Circle.Times.Contains(Circle.Minutes)) Circle = new();
        Hud ??= new(); if (!Hud.Corners.Contains(Hud.Corner)) Hud.Corner = "topRight";
        if (Mods?.Good() != true) Mods = new();
        Daily ??= new(); Daily.Completed ??= [];
        return this;
    }
    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web) { WriteIndented = true };
    public static NovaState Load(string folder) {
        Directory.CreateDirectory(folder);
        var file = Path.Combine(folder, "state.json");
        if (!File.Exists(file)) return new();
        try { return (JsonSerializer.Deserialize<NovaState>(File.ReadAllText(file), Json) ?? throw new JsonException()).Checked(); }
        catch (JsonException) { File.Copy(file, Path.Combine(folder, $"state-unreadable-{Guid.NewGuid():N}.json")); return new(); }
    }
    /// Written next to the old file first, so a crash can't leave half a file.
    public void Save(string folder) {
        var file = Path.Combine(folder, "state.json");
        File.WriteAllText(file + ".new", JsonSerializer.Serialize(this, Json));
        File.Move(file + ".new", file, true);
    }
}
