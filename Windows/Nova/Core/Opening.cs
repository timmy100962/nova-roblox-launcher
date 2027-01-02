namespace Nova;

/// The animation over Roblox when it opens. The names are the ones in Resources/Opening/opening.js.
public static class Opening {
    public const string Off = "Off"; public static readonly string[] Styles = [Off, "Warp", "Portal", "Blocks", "Neon"];
    /// Where its page is, in the colors of your theme.
    public static string Page(NovaState s, bool loop) => $"opening.html?style={s.Opening}&a={Uri.EscapeDataString(s.Theme.Accent)}&b={Uri.EscapeDataString(s.Theme.Second)}&back={Uri.EscapeDataString(s.Theme.Background)}" + (loop ? "&loop=1" : "");
}
