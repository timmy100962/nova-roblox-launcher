namespace Nova;

/// Which programs are Roblox. The one from roblox.com always is. The others only count while their window is called Roblox:
/// Microsoft's store version runs inside one of Windows' own windows, and some launchers give Roblox the name of another game.
public static class RobloxApp {
    public const string Name = "RobloxPlayerBeta";
    public static readonly string[] Others = ["Windows10Universal", "ApplicationFrameHost", "eurotrucks2"];
    public static bool Is(string program, Func<string> title) => program == Name || Others.Contains(program, StringComparer.OrdinalIgnoreCase) && title().Trim() == "Roblox";
}

/// What the HUD page says when the HUD isn't there.
public static class HudReason {
    public static string Say(bool on, string problem, bool showing, bool running, bool small) =>
        !on ? "" : problem != "" ? "The HUD couldn't start, and Nova keeps trying. " + problem
        : showing ? "The HUD is on top of Roblox now." : !running ? "Nova doesn't see Roblox yet. Open Roblox and the HUD shows up."
        : small ? "Roblox's window is too small for the HUD. Make it bigger." : "Roblox is open. The HUD shows when you click in Roblox's window.";
}
