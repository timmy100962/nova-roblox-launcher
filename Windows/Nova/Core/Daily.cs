namespace Nova;

public sealed class DailyProgress {
    public DateTime Day { get; set; } public List<int> Completed { get; set; } = []; public int Streak { get; set; } public DateTime? Last { get; set; }
    public void Turn(DateTime now) {
        if (Day.Date == now.Date) return;
        Day = now.Date; Completed.Clear();
        if (Last is { } last && last.Date != now.Date && last.Date != now.Date.AddDays(-1)) Streak = 0;
    }
    public void Finish(int index, DateTime now) {
        Turn(now);
        if (index is < 0 or > 2 || Completed.Contains(index)) return;
        Completed.Add(index);
        if (Completed.Count < 3) return;
        Streak = Last?.Date == now.Date.AddDays(-1) ? Streak + 1 : 1; Last = now.Date;
    }
}

public sealed record Puzzle(string Title, string Prompt, string Hint, string Answer);

/// The same puzzles as the Mac app's, on the same days.
public static class DailySet {
    static readonly (string Word, string Riddle, string Answer, string Hint)[] Sets = [
        ("COMET", "I have a face and two hands, but no arms or legs. What am I?", "clock", "You might hang me on a wall."),
        ("PLANET", "I get wetter as I dry you. What am I?", "towel", "You use me after a shower."),
        ("GARDEN", "I have keys but open no locks. I have a space but no room. What am I?", "keyboard", "You type on me."),
        ("ROCKET", "I have a neck but no head, and wear a cap. What am I?", "bottle", "I hold a drink."),
        ("PEBBLE", "I follow you in sunlight and disappear in darkness. What am I?", "shadow", "I copy your outline."),
        ("CLOUD", "The more you take away from me, the bigger I get. What am I?", "hole", "Dig in the ground."),
        ("ORBIT", "I have a spine and many pages, but no bones. What am I?", "book", "You read me."),
        ("FLOWER", "I can fill a room but take up no space. What am I?", "light", "A lamp makes me."),
        ("FOREST", "I have a bed but never sleep, and a mouth but never eat. What am I?", "river", "Water flows through me."),
        ("CIRCLE", "I am full of holes but can still hold water. What am I?", "sponge", "You can use me to clean."),
        ("CASTLE", "I have one eye but cannot see. What am I?", "needle", "Thread goes through me."),
        ("ISLAND", "I go up but never come back down. What am I?", "age", "Everyone gains it over time.")];
    static int Mod(int a, int n) => (a % n + n) % n;
    static string Scramble(string word, int seed) {
        var shift = Mod(seed, word.Length - 1) + 1;
        var rotated = word[shift..] + word[..shift]; var reversed = string.Concat(rotated.Reverse());
        return reversed == word ? rotated : reversed;
    }
    public static Puzzle[] Today(DateTime now) {
        var days = (now.Date - new DateTime(2024, 1, 1)).Days; var set = Sets[Mod(days, Sets.Length)]; var n = 10 + Mod(days, 81);
        return [new("Word scramble", Scramble(set.Word, days), "The answer uses every letter.", set.Word), new("Riddle", set.Riddle, set.Hint, set.Answer),
            new("Number pattern", $"{n}, {n + 3}, {n + 6}, ?", "Add 3 each time.", $"{n + 9}")];
    }
}
