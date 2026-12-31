using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace Nova;

/// The picture that goes behind Roblox's home page.
static class HomeArt {
    const int Width = 1920, Height = 1200;
    public static string File(string folder, string name = "roblox-background") => Path.Combine(folder, name);
    /// Keeps a copy, so the original can be moved or deleted.
    public static void Keep(string picked, string to) {
        if (new FileInfo(picked).Length > 20_000_000) throw new NovaException("That picture is too large. Pick one under 20 MB.");
        try {
            using var image = Image.FromFile(picked);
            if (image.Width > 8192 || image.Height > 8192) throw new NovaException("That picture is too large. Pick one under 8192 pixels.");
        } catch (Exception e) when (e is OutOfMemoryException or ArgumentException or FileNotFoundException) { throw new NovaException("This picture could not be opened."); }
        System.IO.File.Copy(picked, to, true);
    }
    public static Bitmap Draw(Home home, string folder, string name = "roblox-background") {
        var canvas = new Bitmap(Width, Height, PixelFormat.Format32bppRgb); using var g = Graphics.FromImage(canvas);
        Color first = ColorTranslator.FromHtml(home.Color), second = ColorTranslator.FromHtml(home.Second);
        g.Clear(first);
        if (home.Style == "Gradient") { using var brush = new LinearGradientBrush(new Point(0, 0), new Point(Width, Height), first, second); g.FillRectangle(brush, 0, 0, Width, Height); }
        else if (home.Style == "Image" && System.IO.File.Exists(File(folder, name))) {
            using var image = Image.FromStream(new MemoryStream(System.IO.File.ReadAllBytes(File(folder, name))));
            var scale = Math.Max((float)Width / image.Width, (float)Height / image.Height); float w = image.Width * scale, h = image.Height * scale;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(image, (Width - w) / 2, (Height - h) / 2, w, h);
        }
        return canvas;
    }
    public static uint[] Pixels(Bitmap bitmap) {
        var data = bitmap.LockBits(new(Point.Empty, bitmap.Size), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try { var all = new int[bitmap.Width * bitmap.Height]; System.Runtime.InteropServices.Marshal.Copy(data.Scan0, all, 0, all.Length); return Array.ConvertAll(all, p => (uint)p | 0xFF000000); } finally { bitmap.UnlockBits(data); }
    }
    public static Gpu.Picture Draw(Gpu gpu, Home home, string folder) { using var bitmap = Draw(home, folder); return gpu.Load(Pixels(bitmap), Width, Height); }
}
