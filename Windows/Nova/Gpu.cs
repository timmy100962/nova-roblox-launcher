using System.Numerics;
using System.Runtime.InteropServices;
using Vortice.D3DCompiler;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Nova;

/// Draws a picture of the Roblox window through a look. One thread at a time.
sealed class Gpu : IDisposable {
    [StructLayout(LayoutKind.Sequential)] struct Uniforms { public Vector2 Pixel; public float Mode, Strength; public Vector4 Page, Extra, Card0, Card1, Card2, Card3; }
    /// A picture on the graphics card that can be read and drawn into.
    public sealed class Picture(ID3D11Texture2D texture, ID3D11ShaderResourceView view, ID3D11RenderTargetView target, int width, int height) : IDisposable {
        public ID3D11Texture2D Texture => texture; public ID3D11ShaderResourceView View => view; public ID3D11RenderTargetView Target => target; public int Width => width; public int Height => height;
        public void Dispose() { target.Dispose(); view.Dispose(); texture.Dispose(); }
    }
    /// Remembers which parts of a game are menus.
    public sealed class Watch(Picture changes, Picture[] past, Picture[] next) : IDisposable {
        public readonly Picture Changes = changes; public Picture[] Past = past, Next = next; public bool Fresh = true;
        public void Dispose() { Changes.Dispose(); foreach (var p in Past.Concat(Next)) p.Dispose(); }
    }
    const int Columns = 80, Rows = 48;
    public readonly ID3D11Device Device;
    readonly ID3D11DeviceContext context;
    readonly ID3D11VertexShader corner, moving; readonly ID3D11PixelShader game, home, changed, memory, grid;
    readonly ID3D11SamplerState smooth, wide; readonly ID3D11Buffer uniforms; readonly ID3D11RasterizerState raster;
    readonly Picture blank, samples; readonly ID3D11Texture2D readable;

    /// `software` is slow and only for tests on a PC without a graphics card.
    public Gpu(bool software = false) {
        D3D11.D3D11CreateDevice(null, software ? DriverType.Warp : DriverType.Hardware, DeviceCreationFlags.BgraSupport, [FeatureLevel.Level_11_1, FeatureLevel.Level_11_0], out Device!, out context!).CheckError();
        using (var threads = Device.QueryInterface<ID3D11Multithread>()) threads.SetMultithreadProtected(true); // Windows' own capture uses the device too.
        using var stream = typeof(Gpu).Assembly.GetManifestResourceStream("shaders.hlsl")!; var source = new StreamReader(stream).ReadToEnd();
        // Compiling takes a moment, so all of them are done at the same time.
        var code = new[] { "gameVertex", "memoryVertex", "gameFragment", "homeFragment", "changeFragment", "memoryFragment", "gridFragment" }.AsParallel().AsOrdered()
            .Select(name => Compiler.Compile(source, name, "shaders.hlsl", name.EndsWith("Vertex") ? "vs_5_0" : "ps_5_0").ToArray()).ToArray();
        corner = Device.CreateVertexShader(code[0]); moving = Device.CreateVertexShader(code[1]);
        game = Device.CreatePixelShader(code[2]); home = Device.CreatePixelShader(code[3]); changed = Device.CreatePixelShader(code[4]); memory = Device.CreatePixelShader(code[5]); grid = Device.CreatePixelShader(code[6]);
        smooth = Device.CreateSamplerState(new SamplerDescription(Filter.MinMagLinearMipPoint, TextureAddressMode.Clamp, TextureAddressMode.Clamp, TextureAddressMode.Clamp) { MaxLOD = float.MaxValue });
        wide = Device.CreateSamplerState(new SamplerDescription(Filter.MinMagMipLinear, TextureAddressMode.Clamp, TextureAddressMode.Clamp, TextureAddressMode.Clamp) { MaxLOD = float.MaxValue });
        raster = Device.CreateRasterizerState(new RasterizerDescription(CullMode.None, FillMode.Solid));
        uniforms = Device.CreateBuffer((uint)Marshal.SizeOf<Uniforms>(), BindFlags.ConstantBuffer);
        blank = Make(1, 1); samples = Make(Columns, Rows);
        readable = Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, Columns, Rows, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
    }
    public void Dispose() {
        context.ClearState(); context.Flush();
        foreach (var part in new IDisposable[] { readable, samples, blank, uniforms, raster, wide, smooth, grid, memory, changed, home, game, moving, corner, context, Device }) part.Dispose();
    }
    public Picture Make(int width, int height, Format format = Format.B8G8R8A8_UNorm, bool small = false) {
        var texture = Device.CreateTexture2D(new Texture2DDescription(format, (uint)width, (uint)height, 1, small ? 0u : 1u, BindFlags.ShaderResource | BindFlags.RenderTarget, miscFlags: small ? ResourceOptionFlags.GenerateMips : ResourceOptionFlags.None));
        return new(texture, Device.CreateShaderResourceView(texture), Device.CreateRenderTargetView(texture, new RenderTargetViewDescription(texture, RenderTargetViewDimension.Texture2D, format)), width, height);
    }
    /// `pixels` are BGRA, row by row.
    public Picture Load(ReadOnlySpan<uint> pixels, int width, int height) {
        var picture = Make(width, height); context.UpdateSubresource(pixels, picture.Texture, 0, (uint)width * 4, 0, null); return picture;
    }
    public uint[] Read(Picture picture) {
        using var copy = Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)picture.Width, (uint)picture.Height, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
        context.CopyResource(copy, picture.Texture); return Pixels(copy, picture.Width, picture.Height);
    }
    unsafe uint[] Pixels(ID3D11Texture2D texture, int width, int height) {
        var all = new uint[width * height]; var map = context.Map(texture, 0, MapMode.Read);
        try { for (var y = 0; y < height; y++) new ReadOnlySpan<uint>((byte*)map.DataPointer + y * map.RowPitch, width).CopyTo(all.AsSpan(y * width)); } finally { context.Unmap(texture, 0); }
        return all;
    }
    /// Copies the part of a window's picture that starts at `from`.
    public void Copy(ID3D11Texture2D window, Point from, Picture to) =>
        context.CopySubresourceRegion(to.Texture, 0, 0, 0, 0, window, 0, new Vortice.Mathematics.Box(from.X, from.Y, 0, from.X + to.Width, from.Y + to.Height, 1));
    public Watch NewWatch(int width, int height, float scale) {
        Picture Small(Format format) => Make(Math.Max(1, (int)(width / scale)), Math.Max(1, (int)(height / scale)), format, true);
        Picture[] Three() => [Small(Format.R16G16B16A16_Float), Small(Format.R16G16B16A16_Float), Small(Format.R8G8_UNorm)];
        return new(Small(Format.R8G8_UNorm), Three(), Three());
    }
    void Draw(ID3D11PixelShader shader, ID3D11ShaderResourceView[] pictures, Uniforms values, ID3D11RenderTargetView[] targets, int width, int height, Picture? movement = null) {
        context.UpdateSubresource(in values, uniforms);
        context.PSSetShaderResources(0, new ID3D11ShaderResourceView[4]); context.VSSetShaderResources(0, new ID3D11ShaderResourceView[1]); // A picture can't be read and drawn into at once.
        context.OMSetRenderTargets(targets);
        context.RSSetState(raster); context.RSSetViewport(0, 0, width, height);
        context.IASetInputLayout(null); context.IASetPrimitiveTopology(PrimitiveTopology.TriangleList);
        context.VSSetShader(movement == null ? corner : moving); context.PSSetShader(shader);
        context.PSSetConstantBuffer(0, uniforms); context.PSSetSampler(0, smooth); context.PSSetSampler(1, wide); context.VSSetSampler(1, wide);
        context.PSSetShaderResources(0, pictures); if (movement != null) context.VSSetShaderResource(0, movement.View);
        context.Draw(3, 0);
        context.OMSetRenderTargets(Array.Empty<ID3D11RenderTargetView>());
    }
    // Effect sizes are in points, so they look the same on every screen.
    static Uniforms Start(Picture source, float scale) => new() { Pixel = new(scale / source.Width, scale / source.Height) };
    /// Draws a game. Its menus are left alone when there is a `watch`.
    public void DrawGame(Picture source, ID3D11RenderTargetView target, string look, double strength, float scale, Watch? watch, Size? onto = null) {
        var u = Start(source, scale); u.Mode = Array.IndexOf(Shader.Looks, look); u.Strength = (float)Math.Clamp(strength, 0, 1); u.Extra = new(1, 1, 0, 0);
        if (watch != null && u.Mode > 0) {
            var step = u; step.Mode = watch.Fresh ? 1 : 0; var c = watch.Changes;
            Draw(changed, [source.View, watch.Past[0].View], step, [c.Target], c.Width, c.Height); context.GenerateMips(c.View);
            Draw(memory, [source.View, .. watch.Past.Select(p => p.View)], step, [.. watch.Next.Select(p => p.Target)], c.Width, c.Height, c); context.GenerateMips(watch.Next[0].View);
            watch.Fresh = false; (watch.Past, watch.Next) = (watch.Next, watch.Past);
            u.Extra.Z = 1;
        }
        Draw(game, [source.View, (watch != null && u.Mode > 0 ? watch.Past[0] : blank).View], u, [target], onto?.Width ?? source.Width, onto?.Height ?? source.Height);
    }
    /// Draws Roblox's home page with `art` behind it.
    public void DrawHome(Picture source, ID3D11RenderTargetView target, HomePage page, Picture art, float scale) {
        var u = Start(source, scale); float window = (float)source.Width / source.Height, shape = (float)art.Width / art.Height;
        u.Page = new(page.Color, 1); u.Extra = new(Math.Min(1, window / shape), Math.Min(1, shape / window), 0, 0);
        Vector4 Card(int i) => i < page.Cards.Count ? new(page.Cards[i], 1) : default;
        (u.Card0, u.Card1, u.Card2, u.Card3) = (Card(0), Card(1), Card(2), Card(3));
        Draw(home, [source.View, blank.View, art.View], u, [target], source.Width, source.Height);
    }
    public HomePage? FindPage(Picture source) {
        Draw(grid, [source.View], Start(source, 1), [samples.Target], Columns, Rows);
        context.CopyResource(readable, samples.Texture);
        return HomePage.Find(Pixels(readable, Columns, Rows), Columns, Rows);
    }
}
