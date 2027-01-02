using System.Runtime.InteropServices;
using Vortice.Direct3D11;
using Vortice.DirectComposition;
using Vortice.DXGI;
using Windows.Graphics.Capture;
using Windows.Graphics.DirectX;
using Windows.Graphics.DirectX.Direct3D11;
using WinRT;

namespace Nova;

/// Films one window with Windows' own capture.
sealed class Film : IDisposable {
    [ComImport, Guid("3628E81B-3CAC-4C60-B7F4-23CE0E0C3356"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface ICaptureInterop { nint CreateForWindow(nint window, in Guid iid); nint CreateForMonitor(nint monitor, in Guid iid); }
    [ComImport, Guid("A9B3D012-3DF2-4EE3-B8D1-8695F457D3C1"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IDxgiAccess { nint GetInterface(in Guid iid); }
    [DllImport("d3d11.dll", PreserveSig = false)] static extern void CreateDirect3D11DeviceFromDXGIDevice(nint device, out nint result);
    static readonly Guid ItemId = new("79C3F95B-31F7-4EC2-A464-632EF5D30760");
    readonly IDirect3DDevice device; readonly Direct3D11CaptureFramePool? pool; readonly GraphicsCaptureSession? session;
    /// `arrived` gets every new picture, on another thread.
    public Film(ID3D11Device from, nint target, Action<Direct3D11CaptureFramePool> arrived) {
        using (var dxgi = from.QueryInterface<IDXGIDevice>()) { CreateDirect3D11DeviceFromDXGIDevice(dxgi.NativePointer, out var made); device = MarshalInterface<IDirect3DDevice>.FromAbi(made); Marshal.Release(made); }
        try {
            var pointer = GraphicsCaptureItem.As<ICaptureInterop>().CreateForWindow(target, ItemId);
            var item = GraphicsCaptureItem.FromAbi(pointer); Marshal.Release(pointer);
            pool = Direct3D11CaptureFramePool.CreateFreeThreaded(device, DirectXPixelFormat.B8G8R8A8UIntNormalized, 2, item.Size);
            pool.FrameArrived += (p, _) => arrived(p);
            session = pool.CreateCaptureSession(item); session.IsCursorCaptureEnabled = false;
            // Windows 11 can leave out its yellow border. Windows 10 always draws it.
            if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 20348)) try { session.IsBorderRequired = false; } catch (UnauthorizedAccessException e) { Overlay.Border = e.Message; }
        } catch { Dispose(); throw; }
    }
    public void Start() => session!.StartCapture();
    public static ID3D11Texture2D Picture(Direct3D11CaptureFrame frame) => new(frame.Surface.As<IDxgiAccess>().GetInterface(typeof(ID3D11Texture2D).GUID));
    public void Dispose() { session?.Dispose(); pool?.Dispose(); }
}

/// Draws the picture of a window, changed, in a see-through window on top that clicks pass through.
sealed class Overlay : NativeWindow, IDisposable {
    public readonly nint Target; public Rectangle Client { get; private set; } public readonly double Zoom;
    /// How many pictures were drawn, for tests.
    public int Frames; public Exception? Problem;
    readonly Gpu gpu; readonly float scale; readonly Lock gate = new(); bool closed;
    readonly Gpu.Picture source; readonly IDXGISwapChain1 chain; readonly ID3D11RenderTargetView screen;
    readonly IDCompositionDevice composition; readonly IDCompositionTarget layer; readonly IDCompositionVisual visual;
    readonly Film film;
    readonly Point corner; Gpu.Watch? watch; HomePage? page; string look = "Off"; double strength = 1; Gpu.Picture? art;

    public Overlay(Gpu gpu, nint target, Rectangle client, nint below, double zoom = 1) {
        this.gpu = gpu; Zoom = zoom; Target = target; Client = client; scale = Math.Max(1, Native.GetDpiForWindow(target) / 96f);
        var frame = Native.Frame(target); // Zoomed in, only the middle is filmed, and it is drawn as big as the window.
        var part = new Size((int)(client.Width / zoom), (int)(client.Height / zoom)); corner = new(Math.Max(0, client.X - frame.X) + (client.Width - part.Width) / 2, Math.Max(0, client.Y - frame.Y) + (client.Height - part.Height) / 2);
        source = gpu.Make(part.Width, part.Height);
        try {
            // On top, clicks pass through, no taskbar button, never in front of the keyboard, and drawn only by the graphics card.
            CreateHandle(new CreateParams { Caption = "Nova look", Style = unchecked((int)0x80000000), ExStyle = 0x8 | 0x20 | 0x80 | 0x80000 | 0x8000000 | 0x200000, X = client.X, Y = client.Y, Width = client.Width, Height = client.Height });
            Native.SetLayeredWindowAttributes(Handle, 0, 255, 2);
            using (var dxgi = gpu.Device.QueryInterface<IDXGIDevice1>()) {
                dxgi.MaximumFrameLatency = 1;
                using var adapter = dxgi.GetAdapter(); using var factory = adapter.GetParent<IDXGIFactory2>();
                chain = factory.CreateSwapChainForComposition(gpu.Device, new SwapChainDescription1((uint)client.Width, (uint)client.Height, Format.B8G8R8A8_UNorm, false, Usage.RenderTargetOutput, 2, Scaling.Stretch, SwapEffect.FlipSequential, AlphaMode.Premultiplied));
                using (var back = chain.GetBuffer<ID3D11Texture2D>(0)) screen = gpu.Device.CreateRenderTargetView(back);
                composition = DComp.DCompositionCreateDevice<IDCompositionDevice>(dxgi);
                composition.CreateTargetForHwnd(Handle, true, out layer).CheckError(); visual = composition.CreateVisual();
                visual.SetContent(chain).CheckError(); layer.SetRoot(visual).CheckError(); composition.Commit().CheckError();
            }
            film = new(gpu.Device, target, Arrived);
            Native.SetWindowPos(Handle, below == 0 ? Native.OnTop : below, client.X, client.Y, client.Width, client.Height, Native.NoActivate | Native.Show);
        } catch { Dispose(); throw; } // Nova tries again every few seconds, so nothing may stay behind.
    }
    public void Start() => film.Start();
    /// What Windows said about leaving out its yellow border. Windows 10 always draws it.
    public static string Border = "not asked";
    public static async Task AskBorderless() {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 20348)) return;
        try { Border = (await GraphicsCaptureAccess.RequestAccessAsync(GraphicsCaptureAccessKind.Borderless)).ToString(); } catch (Exception e) { Border = e.Message; } // A look with a border is better than no look.
    }
    /// `art` replaces the home page's background. In a game it is null and the look is used.
    public void Use(string look, double strength, Gpu.Picture? art) {
        lock (gate) {
            if (art == null != (this.art == null)) { if (watch != null) watch.Fresh = true; page = null; }
            (this.look, this.strength, this.art) = (look, strength, art);
        }
    }
    public void Move(Rectangle client) { Client = client; Native.SetWindowPos(Handle, 0, client.X, client.Y, 0, 0, Native.NoSize | Native.NoActivate | 4); }
    void Arrived(Direct3D11CaptureFramePool from) {
        lock (gate) {
            if (closed) return;
            try {
                using var frame = from.TryGetNextFrame();
                if (frame == null) return;
                using var picture = Film.Picture(frame);
                // While the window changes its size, Nova starts again with the new one.
                if (corner.X + source.Width > picture.Description.Width || corner.Y + source.Height > picture.Description.Height) return;
                gpu.Copy(picture, corner, source);
                if (art != null) {
                    page = gpu.FindPage(source) ?? page;
                    if (page != null) gpu.DrawHome(source, screen, page, art, scale); else gpu.DrawGame(source, screen, "Off", 0, scale, null);
                } else gpu.DrawGame(source, screen, look, strength, scale, look == "Off" ? null : watch ??= gpu.NewWatch(source.Width, source.Height, scale), Client.Size);
                chain.Present(1, PresentFlags.None).CheckError(); Frames++;
            } catch (Exception e) { Problem = e; closed = true; }
        }
    }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x84) m.Result = -1; else base.WndProc(ref m); } // Clicks go to the game.
    public void Dispose() {
        lock (gate) closed = true;
        film?.Dispose(); DestroyHandle(); // Some parts are missing when starting failed.
        foreach (var part in new IDisposable?[] { visual, layer, composition, screen, chain, watch, source }) part?.Dispose();
    }
}

/// Decides when to show a look or a background, and on what.
sealed class ShaderController(Launcher nova, string folder, string logs) : IDisposable {
    readonly RobloxStage stage = new(logs);
    Gpu? gpu; Gpu.Picture? art; Overlay? overlay; string drawn = ""; DateTime looked, retry; bool broken; Task<Gpu>? starting;
    public string Message { get; private set; } = "";
    public Overlay? Current => overlay;
    /// Draws without a graphics card, for tests.
    public bool Software;
    /// Makes the middle of a game bigger.
    public double Zoom = 1; public bool Broken => broken;

    /// Roblox shows a game, not its home page. Without a log Nova can't tell, so then it says yes.
    public bool InGame() {
        if (DateTime.UtcNow - looked > TimeSpan.FromSeconds(3)) { stage.Look(); looked = DateTime.UtcNow; }
        return stage.Read() is null or "UGCGame";
    }
    /// The look goes right under the window `below`.
    public void Tick((nint Window, Rectangle Client)? roblox, nint below) {
        var state = nova.State;
        if (state.Shader.Look == "Off" && state.Home.Style == "Original" && Zoom == 1) { Stop(); Message = ""; return; }
        if (broken) return;
        if (gpu == null) {
            starting ??= Task.Run(async () => { await Overlay.AskBorderless(); return new Gpu(Software); });
            if (!starting.IsCompleted) { Message = "Getting ready…"; return; }
            if (starting.IsFaulted) { broken = true; Message = "This PC can't run game shaders: " + starting.Exception!.GetBaseException().Message; return; }
            gpu = starting.Result;
        }
        if (overlay?.Problem is { } problem) { Fail(problem); return; }
        if (roblox is not { } r) { Stop(); if (DateTime.UtcNow >= retry) Message = "Ready. It shows when Roblox is in front."; return; }
        var inGame = InGame();
        try {
            Paint(state.Home);
            var zoom = inGame ? Zoom : 1; if (inGame ? state.Shader.Look == "Off" && zoom == 1 : art == null) { Stop(); Message = inGame ? "Ready. It shows on the Roblox home page." : "Ready. Shaders start when you join a game."; return; }
            if (overlay != null && (overlay.Target != r.Window || overlay.Client.Size != r.Client.Size || overlay.Zoom != zoom)) Stop();
            if (DateTime.UtcNow < retry) return;
            if (overlay == null) {
                overlay = new(gpu, r.Window, r.Client, below, zoom);
                overlay.Use(state.Shader.Look, state.Shader.Strength, inGame ? null : art); overlay.Start();
            } else {
                if (overlay.Client != r.Client) overlay.Move(r.Client);
                if (Native.Under(overlay.Handle, r.Window)) Native.SetWindowPos(overlay.Handle, below == 0 ? Native.OnTop : below, 0, 0, 0, 0, Native.NoMove | Native.NoSize | Native.NoActivate);
                overlay.Use(state.Shader.Look, state.Shader.Strength, inGame ? null : art);
            }
            Message = overlay.Frames == 0 ? "Starting…" : inGame ? state.Shader.Look == "Off" ? "" : state.Shader.Look + " is on." : "Your Roblox background is on.";
        } catch (Exception e) { Fail(e); }
    }
    /// Makes the picture for behind the home page again when its settings change.
    void Paint(Home home) {
        var key = $"{home.Style} {home.Color} {home.Second} {home.Picture}";
        if (key == drawn) return;
        Stop(); art?.Dispose(); art = null; drawn = key;
        if (home.Style != "Original") art = HomeArt.Draw(gpu!, home, folder);
    }
    void Fail(Exception e) { Stop(); retry = DateTime.UtcNow.AddSeconds(3); Message = "The shader stopped: " + e.Message; }
    void Stop() { overlay?.Dispose(); overlay = null; }
    public void Dispose() { Stop(); art?.Dispose(); gpu?.Dispose(); }
}
