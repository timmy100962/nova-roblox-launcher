namespace Nova;

/// How Nova's pages are served and how the chat page, which it shares with the Mac app, talks to it.
public static class Bridge {
    public static string Type(string file) => Path.GetExtension(file) switch {
        ".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".css" => "text/css; charset=utf-8", ".jpg" => "image/jpeg", ".png" => "image/png", ".ttf" => "font/ttf", ".ogg" => "audio/ogg", _ => "application/octet-stream"
    };
    /// A picture, font or sound that a page shows. `names` are Nova's own files, like Cursors/Dot.png, and `read` opens one.
    public static byte[]? Preview(string path, string query, IEnumerable<string> names, Func<string, byte[]> read) {
        if (path == "crosshair.png") {
            var q = System.Web.HttpUtility.ParseQueryString(query); double Number(string key, double plain) => double.TryParse(q[key], out var n) ? n : plain;
            return new Crosshair { Shape = q["shape"] ?? "", Color = q["color"] ?? "", Size = Number("size", 26), Thickness = Number("thickness", 2), Outline = q["outline"] != "false" }.Checked().Png(64, 2);
        }
        if (path.Split('/') is not [var kind, var file]) return null;
        string name = Path.GetFileNameWithoutExtension(Uri.UnescapeDataString(file)), plain = name.Replace(" ", ""); bool Known(string mod) => Mods.Choices[mod].Contains(name);
        var wanted = kind switch {
            "cursors" when Known("cursor") => $"Cursors/{plain}.png", "textures" when Known("texture") => $"Textures/{name}/LoadingBKG.png", "sounds" when Known("sound") => $"Sounds/{plain}.ogg",
            "fonts" when Known("font") => names.FirstOrDefault(n => n.StartsWith("Fonts/") && n.EndsWith(".ttf") && Mods.FontFile(name, Path.GetFileNameWithoutExtension(n))), _ => null
        };
        return wanted == null ? null : read(wanted);
    }
    /// Gives the chat page the message channel it knows from the Mac's web view.
    public const string Chat = """
        ;(()=>{const waiting=new Map();let number=0;
        window.chrome.webview.addEventListener('message',({data})=>{const w=waiting.get(data.call);if(!w)return;waiting.delete(data.call);if(data.error)w.reject(Error(data.error));else w.resolve(data.result);});
        window.webkit={messageHandlers:{nova:{postMessage:m=>new Promise((resolve,reject)=>{waiting.set(++number,{resolve,reject});window.chrome.webview.postMessage({...m,call:number});})}}};
        })();
        """;
}
