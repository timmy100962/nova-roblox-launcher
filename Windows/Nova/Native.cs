using System.Diagnostics;
using System.Runtime.InteropServices;

namespace Nova;

/// The few Windows calls that .NET has no method for.
static class Native {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; public readonly Rectangle Box => Rectangle.FromLTRB(Left, Top, Right, Bottom); }
    [StructLayout(LayoutKind.Sequential)] struct Input { public uint Type; public Key Key; readonly long pad; }
    [StructLayout(LayoutKind.Sequential)] struct Key { public ushort Code, Scan; public uint Flags, Time; public nint Extra; }
    public delegate void WinEvent(nint hook, uint kind, nint window, int item, int child, uint thread, uint time);

    [DllImport("user32.dll")] public static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(nint window, out uint process);
    [DllImport("user32.dll")] static extern bool GetClientRect(nint window, out Rect rect);
    [DllImport("user32.dll")] static extern bool ClientToScreen(nint window, ref Point point);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(nint window);
    [DllImport("user32.dll")] static extern bool IsIconic(nint window);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(nint window);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")] public static extern bool SetLayeredWindowAttributes(nint window, uint key, byte alpha, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")] public static extern bool ShowWindow(nint window, int how);
    [DllImport("user32.dll")] public static extern bool RegisterHotKey(nint window, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] public static extern bool UnregisterHotKey(nint window, int id);
    [DllImport("user32.dll")] public static extern nint SetWinEventHook(uint first, uint last, nint module, WinEvent call, uint process, uint thread, uint flags);
    [DllImport("user32.dll")] public static extern bool UnhookWinEvent(nint hook);
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint count, [In] Input[] inputs, int size);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern nint GetWindow(nint window, uint which);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(nint window, char[] text, int most);
    [DllImport("user32.dll", SetLastError = true)] static extern bool UpdateLayeredWindow(nint window, nint screen, nint place, in Size size, nint from, in Point corner, uint key, in Blend blend, uint flags);
    [DllImport("gdi32.dll")] static extern nint CreateCompatibleDC(nint like);
    [DllImport("gdi32.dll")] static extern nint SelectObject(nint into, nint thing);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(nint canvas);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(nint thing);
    [StructLayout(LayoutKind.Sequential)] struct Blend { public byte How, Flags, Alpha, Format; }
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(nint window, int attribute, out Rect value, int size);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(nint window, int attribute, ref int value, int size);

    public const uint NoSize = 1, NoMove = 2, NoActivate = 0x10, Show = 0x40, NoOrder = 4, HideIt = 0x80;
    public static readonly nint OnTop = -1;

    public static string Title(nint window) { var text = new char[64]; return new(text, 0, GetWindowText(window, text, text.Length)); }
    /// The other window lies over this one. A game that goes fullscreen can put itself on top of everything.
    public static bool Under(nint window, nint other) { for (var i = 0; i < 1000 && (window = GetWindow(window, 3)) != 0; i++) if (window == other) return true; return false; }
    public static void DarkTitle(nint window) { var on = 1; DwmSetWindowAttribute(window, 20, ref on, sizeof(int)); }
    /// The window without its invisible borders: the part that a picture of it shows.
    public static Rectangle Frame(nint window) => DwmGetWindowAttribute(window, 9, out var r, Marshal.SizeOf<Rect>()) == 0 ? r.Box : Rectangle.Empty;
    /// The window without its title bar, on the screen. Empty when it can't be seen.
    public static Rectangle Client(nint window) {
        var corner = Point.Empty;
        return IsWindowVisible(window) && !IsIconic(window) && GetClientRect(window, out var r) && ClientToScreen(window, ref corner) ? new(corner, r.Box.Size) : Rectangle.Empty;
    }
    [StructLayout(LayoutKind.Sequential)] struct LastInput { public int Size; public uint Time; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LastInput last);
    /// Nobody touched the mouse or keyboard for five minutes.
    public static bool Away { get { var last = new LastInput { Size = Marshal.SizeOf<LastInput>() }; return GetLastInputInfo(ref last) && unchecked((uint)Environment.TickCount - last.Time) > 300_000; } }

    [ComImport, Guid("ea1afb91-9e28-4b86-90e9-9e9f8a5eefaf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface ITaskbar {
        void HrInit(); void AddTab(nint w); void DeleteTab(nint w); void ActivateTab(nint w); void SetActiveAlt(nint w); void MarkFullscreen(nint w, int on); void SetProgressValue(nint w, ulong done, ulong all); void SetProgressState(nint w, int state);
        void RegisterTab(nint tab, nint w); void UnregisterTab(nint tab); void SetTabOrder(nint tab, nint before); void SetTabActive(nint tab, nint w, uint how); void AddButtons(nint w, uint count, nint buttons); void UpdateButtons(nint w, uint count, nint buttons); void SetImages(nint w, nint list);
        void SetOverlayIcon(nint w, nint icon, [MarshalAs(UnmanagedType.LPWStr)] string? words);
    }
    [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090")] class Taskbar { }
    [DllImport("user32.dll")] static extern bool DestroyIcon(nint icon);
    /// The red number on Nova's button in the taskbar. Without a taskbar there's nothing to do.
    public static bool Badge(nint window, int count) {
        nint icon = 0;
        try {
            if (count > 0) { using var picture = BadgePicture(count); icon = picture.GetHicon(); }
            var bar = (ITaskbar)new Taskbar(); bar.HrInit(); bar.SetOverlayIcon(window, icon, count > 0 ? $"{count} new messages" : null); Marshal.ReleaseComObject(bar); return true;
        } catch (COMException) { return false; } finally { if (icon != 0) DestroyIcon(icon); } // Windows keeps its own copy.
    }
    public static Bitmap BadgePicture(int count) {
        var picture = new Bitmap(32, 32); using var g = Graphics.FromImage(picture); g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        using var red = new SolidBrush(Color.FromArgb(229, 52, 61)); g.FillEllipse(red, 0, 0, 31, 31); var words = count > 99 ? "99+" : count.ToString();
        using var font = new Font("Segoe UI", words.Length switch { 1 => 21, 2 => 17, _ => 12 }, FontStyle.Bold, GraphicsUnit.Pixel); using var middle = new StringFormat(StringFormat.GenericTypographic) { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
        g.DrawString(words, font, Brushes.White, new RectangleF(0, 0, 31, 31), middle); return picture;
    }
    /// A mouse button is down, also when the mouse is over another app.
    public static bool Holding => GetAsyncKeyState(1) < 0 || GetAsyncKeyState(2) < 0;
    /// A key is down, and it was pressed since the last look.
    public static (bool Held, bool Since) Look(int code) { var state = GetAsyncKeyState(code); return (state < 0, (state & 1) != 0); }
    /// Fills a see-through window. The pixels are BGRA and already multiplied with how solid they are.
    public static void Paint(nint window, uint[] pixels, int side) {
        using var picture = new Bitmap(side, side, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
        var data = picture.LockBits(new(0, 0, side, side), System.Drawing.Imaging.ImageLockMode.WriteOnly, picture.PixelFormat); Marshal.Copy(Array.ConvertAll(pixels, p => (int)p), 0, data.Scan0, pixels.Length); picture.UnlockBits(data); Paint(window, picture);
    }
    public static void Paint(nint window, Bitmap picture) {
        nint bitmap = picture.GetHbitmap(Color.FromArgb(0)), canvas = CreateCompatibleDC(0), old = SelectObject(canvas, bitmap);
        try { if (!UpdateLayeredWindow(window, 0, 0, picture.Size, canvas, Point.Empty, 0, new Blend { Alpha = 255, Format = 1 }, 2)) throw new System.ComponentModel.Win32Exception(); }
        finally { SelectObject(canvas, old); DeleteDC(canvas); DeleteObject(bitmap); }
    }
    /// Presses or lets go of W, A, S or D the way a keyboard does.
    public static bool Press(char key, bool down) {
        var scan = key switch { 'W' => 0x11, 'A' => 0x1E, 'S' => 0x1F, 'D' => 0x20, _ => throw new ArgumentOutOfRangeException(nameof(key)) };
        return SendInput(1, [new() { Type = 1, Key = new() { Scan = (ushort)scan, Flags = down ? 8u : 10u } }], Marshal.SizeOf<Input>()) == 1;
    }
}

/// Finds Roblox's game window when it's the one you are using.
sealed class RobloxFinder {
    nint last, asked; string program = "";
    /// Roblox is in front, but its window is too small for the HUD.
    public bool Small { get; private set; }
    bool IsRoblox(nint window) {
        if (window != asked) {
            asked = window; Native.GetWindowThreadProcessId(window, out var id);
            try { using var process = Process.GetProcessById((int)id); program = process.ProcessName; } catch (Exception e) when (e is ArgumentException or InvalidOperationException) { program = ""; }
        }
        return RobloxApp.Is(program, () => Native.Title(window)); // A window can get its title later.
    }
    /// The process ids of every Roblox that's open.
    public static List<int> Running() {
        var found = new List<int>();
        foreach (var name in RobloxApp.Others.Prepend(RobloxApp.Name)) foreach (var p in Process.GetProcessesByName(name)) using (p)
            try { if (RobloxApp.Is(p.ProcessName, () => p.MainWindowTitle)) found.Add(p.Id); } catch (InvalidOperationException) { } // It closed meanwhile.
        return found;
    }
    /// `ours` are Nova's own panels: while you click in one, Roblox still counts as in front.
    /// Any open Roblox window, also one behind Nova.
    public nint Window { get { if (last != 0 && !Native.Client(last).IsEmpty) return last; foreach (var id in Running()) try { using var p = Process.GetProcessById(id); if (p.MainWindowHandle != 0) return p.MainWindowHandle; } catch (Exception e) when (e is ArgumentException or InvalidOperationException) { } return 0; } }
    public (nint Window, Rectangle Client)? Front(params nint[] ours) {
        var front = Native.GetForegroundWindow(); Small = false;
        if (front == 0) return null;
        if (IsRoblox(front)) last = front; else if (last == 0 || !ours.Contains(front)) return null;
        var client = Native.Client(last);
        Small = client is not { Width: >= 400, Height: >= 300 };
        return Small ? null : (last, client);
    }
}
