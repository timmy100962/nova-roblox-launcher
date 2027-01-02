using System.Net;
using System.Text;
using System.Text.Json.Nodes;
using Nova;

/// Shows Nova's real pages in a normal browser, with the real logic and a pretend Windows: `dotnet run --project Windows/Tests -- serve`.
static class Serve {
    // Stands in for the web view's message channel.
    const string Shim = """
        (()=>{const listeners=[];let last='';
        const chat=location.pathname.startsWith('/chat/');
        const send=async m=>(await fetch('/ask'+(chat?parent.location.search?'?page&small':'?page':location.search),{method:'POST',body:JSON.stringify(m)})).json();
        const tell=data=>listeners.forEach(f=>f({data}));
        const poll=async()=>{const r=await send({action:'state'});const now=JSON.stringify(r.result);if(now!==last){last=now;tell({state:r.result});}};
        window.chrome={webview:{addEventListener:(_,f)=>listeners.push(f),postMessage:async m=>{const r=await send(m);if(!chat)await poll();tell({call:m.call,...r});}}};
        if(!chat)setInterval(poll,1000);})();
        """;
    public static async Task Run(int port) {
        var web = Path.GetFullPath("Windows/Nova/web"); var opening = Path.GetFullPath("Resources/Opening"); var chat = Path.GetFullPath("Resources/Social/public");
        var folder = Directory.CreateTempSubdirectory("nova-serve-").FullName;
        var nova = new Launcher(folder, new Pretend());
        var shown = Directory.GetFiles("Resources/Presets", "*", SearchOption.AllDirectories).ToDictionary(f => Path.GetRelativePath("Resources/Presets", f).Replace('\\', '/').Replace("Open/", ""));
        _ = nova.GetFonts();
        using var listener = new HttpListener(); listener.Prefixes.Add($"http://localhost:{port}/"); listener.Start();
        Console.WriteLine($"http://localhost:{port}/");
        while (true) {
            var context = await listener.GetContextAsync(); var path = context.Request.Url!.AbsolutePath; var reply = context.Response;
            byte[] body;
            if (path == "/ask") {
                var m = JsonNode.Parse(await new StreamReader(context.Request.InputStream).ReadToEndAsync())!.AsObject();
                var from = context.Request.Url.Query; m["compact"] = from is "?hud" or "?chat" or "?page&small"; m["from"] = from.TrimStart('?');
                JsonObject answer;
                try {
                    if (from.StartsWith("?page") && !Launcher.ChatActions.Contains((string?)m["action"] ?? "")) throw new NovaException("Unknown request.");
                    answer = new() { ["result"] = await nova.Handle(m) };
                } catch (NovaException e) { answer = new() { ["error"] = e.Message }; }
                body = Encoding.UTF8.GetBytes(answer.ToJsonString()); reply.ContentType = "application/json";
            } else if (path is "/shim.js" or "/chat/shim.js") { body = Encoding.UTF8.GetBytes(Shim + (path.StartsWith("/chat") ? Bridge.Chat : "")); reply.ContentType = "text/javascript"; }
            else {
                var root = path.StartsWith("/chat/") ? chat : path.StartsWith("/opening.") ? opening : web; var name = path[(root == chat ? 6 : 1)..]; if (name == "") name = "index.html";
                var file = Path.GetFullPath(Path.Combine(root, name)); if (name.StartsWith("fonts/") && FontTip.Kept(folder, Path.GetFileNameWithoutExtension(Uri.UnescapeDataString(name))) is { } kept) { reply.ContentType = Bridge.Type(name); reply.OutputStream.Write(File.ReadAllBytes(kept)); reply.Close(); continue; }
                if (root == web && Bridge.Preview(name, context.Request.Url.Query, shown.Keys, n => File.ReadAllBytes(shown[n])) is { } preview) { reply.ContentType = Bridge.Type(name); try { reply.OutputStream.Write(preview); reply.Close(); } catch (HttpListenerException) { } continue; }
                if (!file.StartsWith(root) || !File.Exists(file)) { reply.StatusCode = 404; reply.Close(); continue; }
                body = File.ReadAllBytes(file); reply.ContentType = Bridge.Type(file);
                if (name == "index.html") body = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(body).Replace("connect-src 'none'", "connect-src 'self'").Replace("<script", "<script src=\"shim.js\"></script><script"));
            }
            try { reply.OutputStream.Write(body); reply.Close(); } catch (HttpListenerException) { }
        }
    }
    sealed class Pretend : IHost {
        string secret = ""; bool walking, built;
        public bool HasRoblox => true;
        public bool Open(string link) { Console.WriteLine("open " + link); return true; }
        public string ReadSecret() => secret;
        public void WriteSecret(string value) => secret = value;
        public Task<JsonNode?> Handle(string action, JsonObject message) { walking = action == "circleStart"; built |= action == "modBuild"; if (action == "modRemove") built = false; Console.WriteLine(action); return Task.FromResult<JsonNode?>(true); }
        public string? RobloxFolder => null; public int PictureSide(byte[] picture) => 64; public byte[] PictureSquare(byte[] picture, int side) => new byte[side * side * 4]; public void KeepFont(string file) { }
        public JsonObject Status() => new() {
            ["roblox"] = true, ["shader"] = "Ready. It shows when Roblox is in front.", ["verify"] = "", ["chat"] = "/chat/", ["version"] = "test",
            ["mods"] = new JsonObject { ["ready"] = built, ["built"] = built, ["busy"] = false, ["message"] = built ? "Your copy is ready. Play and Join in Nova open it now." : "", ["failed"] = false, ["fresh"] = built },
            ["extras"] = new JsonObject { ["zoom"] = "", ["song"] = "", ["playing"] = false, ["music"] = "", ["discord"] = "", ["shot"] = "" },
            ["walk"] = new JsonObject { ["active"] = walking, ["message"] = walking ? "Click the game within 30 seconds." : "Ready.", ["left"] = walking ? 30 : 0 }
        };
    }
}
