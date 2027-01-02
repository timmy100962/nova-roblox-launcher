using System.Text.Json;
using System.Text.RegularExpressions;

namespace Nova;

public sealed class Game { public Guid Id { get; set; } = Guid.NewGuid(); public string Name { get; set; } = ""; public string Place { get; set; } = ""; public string? Link { get; set; } public bool Favorite { get; set; } public DateTime? Played { get; set; } /* Nova added it by itself, because you played it. */ public bool Seen { get; set; } }
public sealed class Bookmark { public string Place { get; set; } = ""; public string Server { get; set; } = ""; public string Name { get; set; } = ""; public DateTime Date { get; set; } }
public sealed class Note { public Guid Id { get; set; } = Guid.NewGuid(); public string Text { get; set; } = ""; public bool Done { get; set; } }
public sealed record Theme {
    public string Name { get; set; } = "Nova Violet"; public string Accent { get; set; } = "#9B7BFF"; public string Second { get; set; } = "#41DDE8";
    public string Background { get; set; } = "#10121E"; public string Surface { get; set; } = "#1B1E30";
    /// One of the fonts in Mods.Choices, or empty for the PC's own.
    public string Font { get; set; } = "";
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
/// How Nova's own window is arranged.
public sealed class Layout {
    public static readonly string[] Navs = ["Sidebar", "Top navigation", "Icon rail"];
    public string Nav { get; set; } = "Sidebar"; public bool List { get; set; } public bool Compact { get; set; } public bool Pictures { get; set; } = true;
}
public sealed class Circle {
    public static readonly Dictionary<string, double> Speeds = new() { ["Slow"] = 0.55, ["Normal"] = 0.35, ["Fast"] = 0.22 };
    /// 0 walks until you turn it off.
    public static readonly int[] Times = [1, 3, 5, 10, 15, 0];
    public string Speed { get; set; } = "Normal"; public int Minutes { get; set; } = 3;
}
public sealed class Hud {
    public static readonly string[] Corners = ["topLeft", "topRight", "bottomLeft", "bottomRight"];
    public bool Enabled { get; set; } = true; public string Corner { get; set; } = "topRight"; public bool Open { get; set; }
    /// Where you dragged it to, as a part of the game's width and height. Without them it sits in its corner.
    public double? X { get; set; } public double? Y { get; set; }
}

/// What goes into your own copy of Roblox.
public sealed record Mods {
    public const string Original = "Original", Own = "My file", Colored = "Colored arrow", Drawn = "My crosshair";
    public static readonly int[] Qualities = [-1, 0, 1, 2, 3], Smooths = [0, 2, 4, 8]; public static readonly string[] Targets = ["ouch.ogg", "oof.ogg"];
    /// The names match the files in Resources/Presets.
    public static readonly Dictionary<string, string[]> Choices = new() {
        ["sky"] = ["Deep Space", "Milky Way", "Spiral Galaxy", "Purple Nebula", "Ocean Nebula", "Ember Nebula", "Black Hole", "Ringed Planet", "Northern Lights", "Sunset", "Cotton Candy", "Clear Day"], // In the order the sky code numbers them.
        ["font"] = ["Lilita One", "Luckiest Guy", "Titan One", "Bangers", "Chewy", "Boogaloo", "Rubik Bubbles", "Comic Neue", "Patrick Hand", "Indie Flower", "Permanent Marker", "Pacifico", "Lobster", "Bungee", "Bebas Neue", "Anton", "Poppins", "Montserrat", "Roboto", "Open Sans", "Righteous", "Russo One", "Black Ops One", "Audiowide", "Michroma", "Monoton", "Rubik Glitch", "Press Start 2P", "VT323", "Silkscreen", "Jersey 10", "Creepster", "Nosifer", "Rubik Wet Paint", "Pirata One", "MedievalSharp", "UnifrakturCook",
            "Pixel Blocks", "Soft Arcade", "Terminal", "Dot Matrix", "Micro Dots", "Ring Dot", "Diamond Pixel", "Hex Pixel", "Soft Tile", "Scanline", "Stencil Cut", "Circuit Trace", "Cross Pixel", "Outline Tile", "Double Tile", "Slant Block", "Wide Block", "Narrow Block", "Bar Code", "Brick Pixel", "Star Pixel", "Neon Slash", "Corner Pixel", "Triangle Tile", "Octagon Pixel", "Split Horizontal", "Split Vertical", "Checker Tile", "Fine Grid", "Wire Matrix", "Signal Dot", "Double Slash", "Arrow Pixel", "Wave Tile", "Diamond Ring", "Half Tone", "Square Ring", "Step Pixel", "Line Matrix"],
        ["cursor"] = ["Violet Arrow", "Mint Arrow", "Amber Arrow", "Violet Pixel", "Mint Pixel", "Amber Pixel", "White Arrow", "Black Arrow", "Red Arrow", "Blue Arrow", "Pink Arrow", "Rainbow Arrow", "Galaxy Arrow", "Neon Arrow", "Hand", "Sword", "Dot", "Ring", "Star", "Heart"],
        ["sound"] = ["Brick Clatter", "Soft Pop", "Digital Blip", "Retro Hit"]
    };
    public string Font { get; set; } = Original; public string Cursor { get; set; } = Original; public string Sound { get; set; } = Original; public string Sky { get; set; } = Original;
    /// Whether the pointer clicks with its tip. Without it, Nova looks at the picture.
    public bool? Tip { get; set; }
    /// The arrow's color, and the crosshair that is used as a pointer.
    public string Arrow { get; set; } = "#9B7BFF"; public Crosshair? Aim { get; set; }
    /// Which of Roblox's sounds is replaced.
    public string Target { get; set; } = "ouch.ogg";
    public Crosshair? ShiftLock { get; set; } public bool Fps { get; set; }
    /// Roblox's own graphics settings, only in the copy. -1 and 0 leave them alone.
    public int Quality { get; set; } = -1; public int Smooth { get; set; }
    /// Other colors for emojis, smooth textures, and the sounds your character makes: which file gets which sound.
    public string Emoji { get; set; } = Original; public bool Plain { get; set; } public Dictionary<string, string> Sounds { get; set; } = [];
    /// The picture while Roblox starts.
    public Home Loading { get; set; } = new();
    /// The downloaded mods that are on.
    public List<string> Packs { get; set; } = [];
    /// Whether a file, without its ending, is this font. Fonts by other people also have their weight in the name.
    public static bool FontFile(string font, string file) => file.Split('-')[0] is var name && (name == font.Replace(" ", "") || name == "Nova" + font.Replace(" ", ""));
    public void Set(string kind, string name) { switch (kind) { case "font": Font = name; break; case "cursor": Cursor = name; break; case "sound": Sound = name; break; case "sky": Sky = name; break; } }
    (string Kind, string Name)[] Picked => [("font", Font), ("cursor", Cursor), ("sound", Sound), ("sky", Sky)];
    public bool Any => Picked.Any(m => m.Name != Original) || ShiftLock != null || Fps || Plain || Emoji != Original || Sounds.Count > 0 || Quality >= 0 || Smooth > 0 || Loading.Style != Original || Packs.Count > 0;
    public Mods Copy() => this with { Packs = [.. Packs], Sounds = new(Sounds), Loading = new() { Style = Loading.Style, Color = Loading.Color, Second = Loading.Second, Picture = Loading.Picture } };
    public bool Good() => Packs != null && Loading != null && Sounds != null && (Emoji == Original || EmojiFont.Styles.Contains(Emoji)) && Sounds.All(s => MoveSound.Spots.ContainsKey(s.Key) && (s.Value == Own || Choices["sound"].Contains(s.Value))) && Home.Styles.Contains(Loading.Style) && Qualities.Contains(Quality) && Smooths.Contains(Smooth) && Targets.Contains(Target) &&
        NovaState.Color(Arrow) != null && NovaState.Color(Loading.Color) != null && NovaState.Color(Loading.Second) != null && (Cursor != Drawn || Aim != null) &&
        Picked.All(m => m.Name == Original || m.Name == Own && m.Kind is "font" or "cursor" or "sound" || m.Name is Colored or Drawn && m.Kind == "cursor" || m.Kind == "font" && FontTip.All.Any(t => t.Name == m.Name) || Choices[m.Kind].Contains(m.Name));
}

public sealed partial class NovaState {
    public List<Game> Games { get; set; } = [new() { Name = "Adopt Me!", Place = "920587237", Favorite = true }, new() { Name = "Blox Fruits", Place = "2753915549", Favorite = true }, new() { Name = "Brookhaven RP", Place = "4924922222", Favorite = true }];
    /// Games in Roblox's log up to here are already in your list.
    public DateTime? PlayedUntil { get; set; }
    public Bookmark? LastServer { get; set; }
    public List<Bookmark> History { get; set; } = [];
    public List<Bookmark> Saved { get; set; } = [];
    public List<Note> Notes { get; set; } = [];
    public Theme Theme { get; set; } = new();
    public Layout Layout { get; set; } = new();
    /// What is behind Nova's own pages. "Original" is the theme.
    public Home Window { get; set; } = new();
    public Shader Shader { get; set; } = new();
    public Home Home { get; set; } = new();
    public Circle Circle { get; set; } = new();
    public Crosshair Crosshair { get; set; } = new();
    public Mods Mods { get; set; } = new();
    /// What your own font is called, or nothing when you have none.
    public string OwnFont { get; set; } = "";
    public Hud Hud { get; set; } = new();
    /// The chat button on the game. Until you drag it, it sits next to the HUD.
    public Hud Chat { get; set; } = new();
    public DailyProgress Daily { get; set; } = new();
    public bool RegionLookup { get; set; }
    /// The animation over Roblox when it opens.
    public string Opening { get; set; } = "Warp";
    public FakeVerify Verify { get; set; } = new();
    /// The Extras page, and seconds played by each game's first place.
    public Extras Extras { get; set; } = new(); public Dictionary<string, double> PlayTime { get; set; } = [];
    /// What you read in each chat, and whether new messages show a notification.
    public Dictionary<string, ChatMark>? ChatMarks { get; set; }
    public bool ChatNotices { get; set; } = true;
    /// People in Nova Chat see which public server you're in and can join you. `ShareTold` is whether Nova said so.
    public bool ShareGame { get; set; } = true; public bool ShareTold { get; set; }
    /// Looks for a newer Nova. `UpdateTold` is the version you got a notification about.
    public bool UpdateChecks { get; set; } = true; public string UpdateTold { get; set; } = "";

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
        OwnFont ??= ""; if (OwnFont == "" && Mods?.Font == Mods.Own) OwnFont = "Your font"; // Older versions didn't keep its name.
        if (Theme.Font == null || !Mods.Choices["font"].Contains(Theme.Font) && FontTip.All.All(t => t.Name != Theme.Font) && (Theme.Font != Mods.Own || OwnFont == "")) Theme.Font = ""; Layout ??= new(); if (!Layout.Navs.Contains(Layout.Nav)) Layout.Nav = "Sidebar";
        foreach (var h in new[] { Home ??= new(), Window ??= new() }) { if (!Home.Styles.Contains(h.Style)) h.Style = "Original"; h.Color = Color(h.Color) ?? "#10121E"; h.Second = Color(h.Second) ?? "#34245A"; }
        Circle ??= new(); if (!Circle.Speeds.ContainsKey(Circle.Speed ?? "") || !Circle.Times.Contains(Circle.Minutes)) Circle = new();
        foreach (var h in new[] { Hud ??= new(), Chat ??= new() }) { if (!Hud.Corners.Contains(h.Corner)) h.Corner = "topRight"; if (h is not { X: >= 0 and <= 1, Y: >= 0 and <= 1 }) h.X = h.Y = null; }
        if (Mods?.Good() != true) Mods = new(); Mods.ShiftLock = Mods.ShiftLock?.Checked(); Mods.Aim = Mods.Aim?.Checked(); Crosshair = (Crosshair ?? new()).Checked();
        Verify ??= new(); Verify.Name ??= ""; Verify.ShownName ??= ""; Verify.Robux ??= ""; Verify.ShownRobux ??= ""; Extras = (Extras ?? new()).Checked(); PlayTime = (PlayTime ?? []).Where(t => RobloxLinks.ValidId(t.Key) == t.Key && double.IsFinite(t.Value) && t.Value > 0).ToDictionary(); UpdateTold ??= "";
        if (!Nova.Opening.Styles.Contains(Opening)) Opening = "Warp"; if (ChatMarks?.Values.Any(m => m?.Id == null) == true) ChatMarks = null;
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
