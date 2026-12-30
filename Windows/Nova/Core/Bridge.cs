namespace Nova;

/// How Nova's pages are served and how the chat page, which it shares with the Mac app, talks to it.
public static class Bridge {
    public static string Type(string file) => Path.GetExtension(file) switch {
        ".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".css" => "text/css; charset=utf-8", ".jpg" => "image/jpeg", _ => "application/octet-stream"
    };
    /// Gives the chat page the message channel it knows from the Mac's web view.
    public const string Chat = """
        ;(()=>{const waiting=new Map();let number=0;
        window.chrome.webview.addEventListener('message',({data})=>{const w=waiting.get(data.id);if(!w)return;waiting.delete(data.id);if(data.error)w.reject(Error(data.error));else w.resolve(data.result);});
        window.webkit={messageHandlers:{nova:{postMessage:m=>new Promise((resolve,reject)=>{waiting.set(++number,{resolve,reject});window.chrome.webview.postMessage({...m,id:number});})}}};
        })();
        """;
}
