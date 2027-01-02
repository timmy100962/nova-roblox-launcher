using System.Diagnostics;

namespace Nova;

/// Plays an animation over Roblox's window when Roblox opens. It is only a picture on top: clicks go through, and Roblox loads behind it.
sealed class OpeningWindow : Form {
    readonly Launcher nova; readonly string folder; readonly System.Windows.Forms.Timer timer = new() { Interval = 30 }; NovaView? view; DateTime begun, ready; nint game;
    /// The Robloxes that already had their animation. One that was open before Nova doesn't get one.
    readonly HashSet<uint> greeted = [];
    public bool Playing { get; private set; }
    public OpeningWindow(Launcher nova, string folder) {
        this.nova = nova; this.folder = folder; Text = "Nova opening"; FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; AutoScaleMode = AutoScaleMode.None; Opacity = 1;
        foreach (var p in Process.GetProcesses()) using (p) try { if (RobloxApp.Is(p.ProcessName, () => p.MainWindowTitle) && p.MainWindowHandle != 0) greeted.Add((uint)p.Id); } catch (InvalidOperationException) { } // It closed meanwhile.
        timer.Tick += (_, _) => Step();
    }
    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x8 | 0x20 | 0x80 | 0x80000 | 0x8000000; return p; } } // On top, clicks go through, not in Alt + Tab, and it never takes the keyboard.
    /// Starts it for a new Roblox. True while it plays.
    public bool Follow((nint Window, Rectangle Client)? roblox) {
        if (roblox is not { } r) { Stop(); return false; }
        if (!Playing) {
            Native.GetWindowThreadProcessId(r.Window, out var id); if (!greeted.Add(id) || nova.State.Opening == Nova.Opening.Off) return false;
            (Playing, game, begun, ready) = (true, r.Window, DateTime.UtcNow, default); BackColor = ColorTranslator.FromHtml(nova.State.Theme.Background); Opacity = 1; Bounds = r.Client;
            Show(); Native.SetWindowPos(Handle, Native.OnTop, 0, 0, 0, 0, Native.NoMove | Native.NoSize | Native.NoActivate); Start(); timer.Start();
        }
        if (Bounds != r.Client) Bounds = r.Client;
        if (Native.Under(Handle, r.Window)) Native.SetWindowPos(Handle, Native.OnTop, 0, 0, 0, 0, Native.NoMove | Native.NoSize | Native.NoActivate);
        return Playing;
    }
    async void Start() {
        var mine = view = new(nova, Opening.Page(nova.State, false)); Controls.Add(mine);
        try { await mine.Start(folder); } catch (Exception) { if (view == mine) Stop(); } // Without a picture there's nothing to wait for.
    }
    void Step() {
        var now = DateTime.UtcNow; if (ready == default && view?.Web?.DocumentTitle == "Playing") ready = now; // The page says when its first picture shows.
        var left = ready != default && now - ready > TimeSpan.FromSeconds(2.9) ? (now - ready).TotalSeconds - 2.9 : (now - begun).TotalSeconds - 8;
        if (left >= .5) Stop(); else if (left > 0) Opacity = 1 - left * 2;
    }
    void Stop() { if (!Playing) return; Playing = false; timer.Stop(); Hide(); if (view is { } old) { view = null; Controls.Remove(old); old.Dispose(); } }
    protected override void OnFormClosed(FormClosedEventArgs e) { Stop(); timer.Dispose(); base.OnFormClosed(e); }
}
