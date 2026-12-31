namespace Nova;

/// Holds down W, A, S and D in turn while Roblox is in front, and lets go when anything else happens.
sealed class CircleWalk : NativeWindow, IDisposable {
    readonly Func<nint?> roblox; readonly System.Windows.Forms.Timer timer = new() { Interval = 50 };
    DateTime armed, started; Circle settings = new(); nint target; string held = ""; bool active;
    public string Message { get; private set; } = "Ready."; public int Left { get; private set; } public bool Active => active;
    /// `roblox` gives Roblox's window, but only when it really has the keyboard.
    public CircleWalk(Func<nint?> roblox) {
        this.roblox = roblox; timer.Tick += (_, _) => Tick(); CreateHandle(new CreateParams { Parent = -3 }); // Only for the shortcut's messages.
        Microsoft.Win32.SystemEvents.PowerModeChanged += Slept;
    }
    void Slept(object? sender, Microsoft.Win32.PowerModeChangedEventArgs e) { if (e.Mode == Microsoft.Win32.PowerModes.Suspend) Stop("Stopped before sleep."); }
    public void Start(Circle circle) {
        if (active) return;
        (settings, armed, target, active, Left) = (new() { Speed = circle.Speed, Minutes = circle.Minutes }, DateTime.UtcNow, 0, true, 30);
        var shortcut = Native.RegisterHotKey(Handle, 1, 3, 'X'); // Ctrl + Alt + X
        Message = "Click the game within 30 seconds." + (shortcut ? "" : " Another app uses Ctrl + Alt + X, so stop it by leaving Roblox.");
        timer.Start();
    }
    void Tick() {
        var front = roblox(); var now = DateTime.UtcNow;
        if (target == 0) {
            Left = Math.Max(0, (int)Math.Ceiling(30 - (now - armed).TotalSeconds));
            if (front is { } window) { target = window; started = now; Message = "Walking in a circle."; } else { if (Left == 0) Stop("Roblox wasn't opened in time."); return; }
        }
        if (front != target) { Stop("Stopped because you left Roblox."); return; }
        var elapsed = (now - started).TotalSeconds; Left = Math.Max(0, (int)Math.Ceiling(settings.Minutes * 60 - elapsed));
        if (Left == 0 && settings.Minutes > 0) { Stop("Time's up."); return; }
        if (!Hold(CirclePath.Keys(elapsed, Circle.Speeds[settings.Speed]))) Stop("Windows didn't let Nova press the keys.");
    }
    bool Hold(string keys) {
        foreach (var key in held.Except(keys).ToList()) { if (!Native.Press(key, false)) return false; held = held.Replace(key.ToString(), ""); }
        foreach (var key in keys.Except(held).ToList()) { if (!Native.Press(key, true)) return false; held += key; }
        return true;
    }
    public void Stop(string why = "Stopped.") {
        if (!active) return;
        active = false; timer.Stop(); Native.UnregisterHotKey(Handle, 1); Left = 0; Message = why;
        Hold(""); held = "";
    }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x312) Stop("Stopped with the shortcut."); base.WndProc(ref m); }
    public void Dispose() { Stop(); Microsoft.Win32.SystemEvents.PowerModeChanged -= Slept; timer.Dispose(); DestroyHandle(); }
}
