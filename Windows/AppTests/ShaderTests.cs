using System.Drawing.Imaging;

namespace Nova.AppTests;

/// The Mac app's shader checks (Tests/Integration/main.swift), on Direct3D.
static class ShaderTests {
    const int Wide = 320, High = 180;
    static uint Rgb(int r, int g, int b) => 0xFF000000 | (uint)(r << 16 | g << 8 | b);
    static int[] Parts(uint p) => [(int)(p >> 16 & 255), (int)(p >> 8 & 255), (int)(p & 255)];
    static void Fill(uint[] to, Rectangle box, uint color) { box.Intersect(new(0, 0, Wide, High)); for (var y = box.Top; y < box.Bottom; y++) for (var x = box.Left; x < box.Right; x++) to[y * Wide + x] = color; }
    static double Moved(uint[] a, uint[] b, Rectangle? area = null) {
        var box = area ?? new(0, 0, Wide, High); double sum = 0;
        for (var y = box.Top; y < box.Bottom; y++) for (var x = box.Left; x < box.Right; x++) sum += Parts(a[y * Wide + x]).Zip(Parts(b[y * Wide + x]), (p, q) => Math.Abs(p - q)).Sum();
        return sum / (box.Width * box.Height * 3);
    }
    static readonly Rectangle Menu = new(20, 120, 90, 40), Open = new(180, 30, 120, 90), Panel = new(200, 90, 100, 70), Path = new(130, 15, 180, 60);
    static void Letters(uint[] to) { for (var x = Menu.Left; x < Menu.Right; x += 6) for (var y = Menu.Top; y < Menu.Bottom; y += 12) Fill(to, new(x, y, 3, 8), Rgb(255, 255, 255)); }
    static uint[] World(int step, bool text = true, bool shop = false, int? person = null) {
        var to = new uint[Wide * High];
        for (var x = 0; x < 30; x++) for (var y = 0; y < 10; y++) { var shade = 40 + (x * 37 + y * 91) % 150; Fill(to, new(x * 20 - step * 3 % 260, y * 20, 20, 20), Rgb(shade, 200 - shade, 90)); }
        if (text) Letters(to);
        if (person is { } at) Fill(to, new(at, 20, 24, 50), Rgb(20, 20, 20));
        if (shop) { Fill(to, Panel, Rgb(34, 38, 60)); Fill(to, new(212, 105, 30, 30), Rgb(230, 140, 40)); Fill(to, new(252, 136, 38, 14), Rgb(60, 170, 90)); }
        return to;
    }
    public static void Run(Gpu gpu, Action<bool, string> check, string looks) {
        uint[] Game(uint[] picture, string look, Gpu.Watch? watch = null, double strength = 1) {
            using var source = gpu.Load(picture, Wide, High); using var target = gpu.Make(Wide, High);
            gpu.DrawGame(source, target.Target, look, strength, 1, watch); return gpu.Read(target);
        }
        // The same picture as on the Mac, against what the Mac made of it.
        using (var scene = new Bitmap(System.IO.Path.Combine(AppContext.BaseDirectory, "scene.png"))) {
            var plain = HomeArt.Pixels(scene); using var source = gpu.Load(plain, scene.Width, scene.Height);
            foreach (var look in Shader.Looks) {
                using var target = gpu.Make(scene.Width, scene.Height); gpu.DrawGame(source, target.Target, look, 1, 1, null); var mine = gpu.Read(target);
                using var stream = typeof(Gpu).Assembly.GetManifestResourceNames().Where(n => n.EndsWith(look.ToLowerInvariant().Replace(' ', '-') + ".jpg")).Select(n => typeof(Gpu).Assembly.GetManifestResourceStream(n)!).Single();
                using var mac = new Bitmap(stream); var wanted = HomeArt.Pixels(mac);
                var apart = mine.Zip(wanted, (a, b) => Parts(a).Zip(Parts(b), (p, q) => Math.Abs(p - q)).Average()).Average(); var changed = mine.Zip(plain, (a, b) => Parts(a).Zip(Parts(b), (p, q) => Math.Abs(p - q)).Average()).Average();
                check(apart < 2.5 && (look == "Off" ? changed < 0.5 : changed > 4), $"{look} looks like it does on the Mac: {apart:F2} apart, {changed:F2} changed");
                Save(mine, scene.Width, scene.Height, System.IO.Path.Combine(looks, look + ".png"));
            }
        }
        foreach (var look in Shader.Looks.Skip(1)) {
            check(Moved(World(0), Game(World(0), look, strength: 0)) < 1, look + " fades to nothing");
            check((Game(new uint[Wide * High], look)[0]) == 0, look + " keeps the window's rounded corners clear");
            uint[] shown = [];
            using (var watch = gpu.NewWatch(Wide, High, 1)) {
                for (var step = 0; step < 90; step++) shown = Game(World(step), look, watch);
                check(Moved(World(89), shown, Menu) < 2, $"{look} leaves menu text alone: {Moved(World(89), shown, Menu):F2}");
                check(Moved(World(89), shown, Open) > 4, $"{look} still changes the game: {Moved(World(89), shown, Open):F2}");
                for (var step = 90; step < 150; step++) shown = Game(World(step, false), look, watch);
                check(Moved(World(149, false), shown, Menu) > 3, look + " comes back when a menu closes");
            }
            using (var watch = gpu.NewWatch(Wide, High, 1)) {
                for (var i = 0; i < 5; i++) shown = Game(World(0), look, watch);
                check(Moved(World(0), shown) < 1, $"{look} waits until the game moves: {Moved(World(0), shown):F2}");
                for (var step = 0; step < 90; step++) shown = Game(World(step, shop: true), look, watch);
                check(Moved(World(89, shop: true), shown, Panel) < 2, $"{look} leaves a whole panel alone: {Moved(World(89, shop: true), shown, Panel):F2}");
            }
            using (var watch = gpu.NewWatch(Wide, High, 1)) {
                for (var step = 0; step < 60; step++) shown = Game(World(step), look, watch);
                var full = Moved(World(59), Game(World(59), look), Path);
                for (var i = 0; i < 10; i++) shown = Game(World(59), look, watch);
                for (var i = 0; i < 40; i++) shown = Game(World(59, person: 120 + i * 5), look, watch);
                for (var i = 0; i < 10; i++) shown = Game(World(59), look, watch);
                check(Moved(World(59), shown, Path) > full * 0.8, $"{look} stays on where someone walked: {Moved(World(59), shown, Path):F2} of {full:F2}");
                for (var step = 60; step < 65; step++) shown = Game(World(step), look, watch);
                for (var i = 0; i < 20; i++) shown = Game(World(64), look, watch);
                check(Moved(World(64), shown, Path) > full * 0.7, $"{look} stays on after a quick look around: {Moved(World(64), shown, Path):F2} of {full:F2}");
                for (var i = 0; i < 8; i++) shown = Game(World(64, shop: true), look, watch);
                check(Moved(World(64, shop: true), shown, Panel) < 2, $"{look} leaves a popup alone while you stand still: {Moved(World(64, shop: true), shown, Panel):F2}");
            }
        }
        // The Roblox home page: a flat color with text, a see-through card, a picture and a darker strip on the left.
        var blue = Enumerable.Repeat(Rgb(10, 60, 140), Wide * High).ToArray(); var photo = new Rectangle(203, 43, 84, 74);
        uint[] Home(uint[] picture, uint[] behind) {
            using var source = gpu.Load(picture, Wide, High); using var target = gpu.Make(Wide, High); using var art = gpu.Load(behind, Wide, High);
            var page = gpu.FindPage(source); check(page != null, "the page is found"); gpu.DrawHome(source, target.Target, page!, art, 1); return gpu.Read(target);
        }
        foreach (var (name, back, lifted, strip) in new[] { ("red", Rgb(65, 10, 6), Rgb(87, 36, 32), Rgb(49, 4, 2)), ("dark", Rgb(18, 18, 21), Rgb(39, 39, 42), Rgb(10, 10, 12)) }) {
            var before = Enumerable.Repeat(back, Wide * High).ToArray(); Fill(before, new(0, 0, 14, High), strip); Fill(before, new(20, 20, 60, 60), lifted); Letters(before);
            for (var x = 0; x < 9; x++) for (var y = 0; y < 8; y++) Fill(before, new(200 + x * 10, 40 + y * 10, 10, 10), Rgb(120 + x * 14, 60 + y * 20, 200 - x * 9));
            var after = Home(before, blue); int[] At(int x, int y) => Parts(after[y * Wide + x]); bool Near(int[] p, int by) => p.Zip([10, 60, 140], (a, b) => Math.Abs(a - b)).Max() <= by;
            check(Near(At(150, 150), 2), $"the {name} page gets the new background: {string.Join(',', At(150, 150))}");
            check(At(50, 50).Zip(At(150, 150), (a, b) => a > b + 8 && a < b + 30).All(x => x), $"cards on the {name} page stay a little lighter: {string.Join(',', At(50, 50))}");
            check(Near(At(6, 90), 24), $"the strip beside the {name} page gets it too: {string.Join(',', At(6, 90))}");
            check(Moved(before, after, photo) < 1, $"pictures on the {name} page stay the same");
            check(At(21, 124).Min() > 245, $"text on the {name} page stays white: {string.Join(',', At(21, 124))}");
        }
    }
    static void Save(uint[] pixels, int width, int height, string file) {
        using var b = new Bitmap(width, height, PixelFormat.Format32bppArgb); var d = b.LockBits(new(0, 0, width, height), ImageLockMode.WriteOnly, b.PixelFormat);
        System.Runtime.InteropServices.Marshal.Copy(Array.ConvertAll(pixels, p => (int)p), 0, d.Scan0, pixels.Length); b.UnlockBits(d); b.Save(file);
    }
}
