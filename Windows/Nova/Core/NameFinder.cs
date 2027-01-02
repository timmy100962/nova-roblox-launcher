namespace Nova;

/// A pretend blue check next to your name in Roblox. It's a picture on your own screen: nobody else in the game sees it.
public sealed class FakeVerify { public bool On { get; set; } public string Name { get; set; } = "";
    /// What covers your name, and what covers your real Robux.
    public string ShownName { get; set; } = ""; public string Robux { get; set; } = ""; public string ShownRobux { get; set; } = "";
    static bool Long(string text) => text.Count(char.IsLetterOrDigit) >= 3;
    public (string Real, string Shown)[] Swaps() => [.. new[] { (Name, ShownName), (Robux, ShownRobux) }.Where(s => Long(s.Item1) && s.Item2.Trim() != "")];
    [System.Text.Json.Serialization.JsonIgnore] public bool Any => On || Swaps().Length > 0;
}

/// Finds a name in a line of text that was read from a picture. The same rules as in the Mac's FakeVerify.swift.
public static class NameFinder {
    /// Letters that reading often mixes up count as the same one.
    static char? Plain(char c) => c switch { 'i' or 'l' or '1' or '|' or 'I' or 'L' => 'l', 'o' or 'O' or '0' => 'o', _ => char.IsLetterOrDigit(c) ? char.ToLowerInvariant(c) : null };
    static bool Part(char c) => c == '_' || Plain(c) != null;
    /// Where the name is in the line, or nothing. It has to be the whole name: "Sam" isn't in "Samuel".
    public static (int From, int To)? Find(string name, string line) {
        var want = name.Select(Plain).OfType<char>().ToArray(); var have = line.Select((c, i) => (At: i, Letter: Plain(c))).Where(x => x.Letter != null).ToArray(); if (want.Length < 3) return null;
        for (var start = 0; start + want.Length <= have.Length; start++) {
            if (!want.Select((c, i) => have[start + i].Letter == c).All(same => same)) continue;
            int from = have[start].At, to = have[start + want.Length - 1].At + 1;
            // 1,234 isn't in 51,234,000.
            if (from > 1 && line[from - 1] is ',' or '.' && from > 1 && char.IsDigit(line[from - 2]) && char.IsDigit(line[from])) continue;
            if (to + 1 < line.Length && line[to] is ',' or '.' && to + 1 < line.Length && char.IsDigit(line[to + 1]) && char.IsDigit(line[to - 1])) continue;
            if ((from == 0 || !Part(line[from - 1])) && (to == line.Length || !Part(line[to]))) return (from, to);
        }
        return null;
    }
}
