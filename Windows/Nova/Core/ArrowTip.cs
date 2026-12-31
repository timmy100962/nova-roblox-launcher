namespace Nova;

/// Finds where an arrow clicks, in the RGBA pixels of a 64 pixel cursor.
public static class ArrowTip {
    /// The tip from the top left, and how long the arrow is. Null if the picture already points with its middle, like a crosshair or a Roblox cursor does.
    public static (float X, float Y, int Long)? Find(byte[] rgba, bool sure = false) {
        bool Solid(int x, int y) => rgba[(y * 64 + x) * 4 + 3] > 100;
        var spots = (from y in Enumerable.Range(0, 64) from x in Enumerable.Range(0, 64) where Solid(x, y) select (X: x, Y: y)).ToList();
        if (spots.Count == 0) return null;
        int top = spots[0].Y, bottom = spots[^1].Y, left = spots.Min(s => s.X), right = spots.Max(s => s.X);
        if (top is >= 26 and <= 38 && left >= 20) return null; // Made for Roblox: it starts at the middle.
        if (!sure && spots.Count(s => Solid(63 - s.X, s.Y)) > spots.Count * 0.88) return null; // The same on both sides: a dot, ring or star.
        return ((float)spots.Where(s => s.Y <= top + 1).Average(s => s.X) + 0.5f, top, Math.Max(right - left, bottom - top) + 1);
    }
}
