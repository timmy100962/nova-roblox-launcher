using System.Text;
using System.Text.Json.Nodes;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace Nova;

/// Shows Nova's own pages in Windows' web view. Nothing on the internet can be opened in it.
sealed class NovaView : WebView2 {
    public const string App = "https://nova.example/", Chat = "https://chat.nova.example/";
    static readonly Dictionary<string, byte[]> Files = Load();
    static Task<CoreWebView2Environment>? environment;
    static readonly string[] Presets = [.. typeof(NovaView).Assembly.GetManifestResourceNames().Where(n => n.StartsWith("presets/")).Select(n => n["presets/".Length..])];
    readonly Launcher nova; readonly string mode; readonly Func<string, byte[]?>? own;
    /// The web view is ready to be shown.
    public event Action? Shown;
    /// Windows' web view crashed or was closed. This page can't be used any more.
    public event Action? Lost;
    /// The web view, or nothing when it isn't there yet or has crashed.
    public CoreWebView2? Web { get { try { return IsDisposed ? null : CoreWebView2; } catch (InvalidOperationException) { return null; } } }

    /// `mode` is "" for the big window, "hud", "chat" or the opening animation's page. `own` gives pictures that are not part of Nova.
    public NovaView(Launcher nova, string mode, Func<string, byte[]?>? own = null) { this.nova = nova; this.mode = mode; this.own = own; Dock = DockStyle.Fill; DefaultBackgroundColor = ColorTranslator.FromHtml(nova.State.Theme.Background); }
    static Dictionary<string, byte[]> Load() {
        var assembly = typeof(NovaView).Assembly;
        return assembly.GetManifestResourceNames().Where(n => n.StartsWith("web") || n.StartsWith("chat")).ToDictionary(n => n.Replace('\\', '/'), n => { using var s = assembly.GetManifestResourceStream(n)!; var all = new byte[s.Length]; s.ReadExactly(all); return all; });
    }
    public async Task Start(string folder) {
        environment ??= CoreWebView2Environment.CreateAsync(null, Path.Combine(folder, "WebView2"));
        try { await EnsureCoreWebView2Async(await environment); } catch (Exception) { environment = null; throw; } // So that the next try starts afresh.
        var web = CoreWebView2; var s = web.Settings;
        s.AreDevToolsEnabled = s.IsStatusBarEnabled = s.AreBrowserAcceleratorKeysEnabled = s.IsZoomControlEnabled = s.IsGeneralAutofillEnabled = s.IsPasswordAutosaveEnabled = s.IsSwipeNavigationEnabled = false;
        web.AddWebResourceRequestedFilter("*://*.nova.example/*", CoreWebView2WebResourceContext.All, CoreWebView2WebResourceRequestSourceKinds.All);
        web.AddWebResourceRequestedFilter(App + "*", CoreWebView2WebResourceContext.All, CoreWebView2WebResourceRequestSourceKinds.All);
        web.WebResourceRequested += (_, e) => e.Response = Serve(e.Request.Uri);
        web.NavigationStarting += (_, e) => e.Cancel = !e.Uri.StartsWith(App);
        web.FrameNavigationStarting += (_, e) => e.Cancel = !e.Uri.StartsWith(Chat) && !e.Uri.StartsWith(App + "opening.html?");
        web.NewWindowRequested += (_, e) => e.Handled = true;
        web.DownloadStarting += (_, e) => e.Cancel = true;
        // Only a call in chat may ask for the microphone, and Windows' web view asks you first.
        web.PermissionRequested += (_, e) => { if (e.PermissionKind != CoreWebView2PermissionKind.Microphone || !e.Uri.StartsWith(Chat)) e.State = CoreWebView2PermissionState.Deny; };
        web.ContextMenuRequested += (_, e) => e.Handled = !e.ContextMenuTarget.IsEditable && !e.ContextMenuTarget.HasSelection;
        web.WebMessageReceived += (_, e) => { if (e.Source.StartsWith(App)) Answer(e.WebMessageAsJson, false, web.PostWebMessageAsJson); };
        web.FrameCreated += (_, f) => f.Frame.WebMessageReceived += (_, e) => { if (e.Source.StartsWith(Chat)) Answer(e.WebMessageAsJson, true, text => { if (f.Frame.IsDestroyed() == 0) f.Frame.PostWebMessageAsJson(text); }); };
        web.ProcessFailed += (_, e) => {
            if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) { environment = null; if (IsHandleCreated) BeginInvoke(() => Lost?.Invoke()); }
            else if (e.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited or CoreWebView2ProcessFailedKind.RenderProcessUnresponsive) Web?.Reload();
        };
        web.NavigationCompleted += (_, _) => Shown?.Invoke();
        web.Navigate(App + (mode == "" || mode.StartsWith("opening.html") ? mode : "?" + mode));
    }
    CoreWebView2WebResourceResponse Serve(string address) {
        var uri = new Uri(address); var chat = address.StartsWith(Chat); var name = uri.AbsolutePath.TrimStart('/') is { Length: > 0 } path ? path : "index.html";
        byte[]? body = chat && name == "bridge.js" ? Encoding.UTF8.GetBytes(Bridge.Chat) : address.StartsWith(App) || chat ? Files.GetValueOrDefault((chat ? "chat/" : "web/") + name) : null;
        if (body == null && address.StartsWith(App)) try { body = own?.Invoke(name) ?? Bridge.Preview(name, uri.Query, Presets, ModBuilder.Preset); } catch (Exception e) when (e is IOException or NovaException) { }
        if (body == null) return CoreWebView2.Environment.CreateWebResourceResponse(null, 404, "Not Found", "");
        if (chat && name == "index.html") body = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(body).Replace("<script", "<script src=\"bridge.js\"></script><script"));
        var headers = $"Content-Type: {Bridge.Type(name)}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff";
        // The same limits as on the Mac: chat can only reach the chat server and Roblox's avatar pictures.
        if (chat) headers += $"\r\nContent-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' https://tr.rbxcdn.com; media-src 'self' blob:; connect-src 'self' https://*.supabase.co; frame-ancestors {App.TrimEnd('/')}; base-uri 'none'";
        return CoreWebView2.Environment.CreateWebResourceResponse(new MemoryStream(body), 200, "OK", headers);
    }
    async void Answer(string json, bool chat, Action<string> reply) {
        JsonNode? call = null; JsonObject answer;
        try {
            var m = JsonNode.Parse(json) as JsonObject ?? throw new NovaException("Unknown request.");
            call = m["call"]?.DeepClone(); m["compact"] = mode != ""; m["from"] = mode;
            if (chat && !Launcher.ChatActions.Contains(m["action"]?.ToString() ?? "")) throw new NovaException("Unknown request.");
            answer = new() { ["result"] = await nova.Handle(m) };
        } catch (Exception e) { answer = new() { ["error"] = e is NovaException ? e.Message : "Something went wrong: " + e.Message }; }
        answer["call"] = call;
        if (Web != null) reply(answer.ToJsonString());
    }
    public void Send(JsonObject message) { if (Web is { } web) web.PostWebMessageAsJson(message.ToJsonString()); }
}
