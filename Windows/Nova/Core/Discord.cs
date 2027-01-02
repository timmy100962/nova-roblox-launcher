using System.Buffers.Binary;
using System.IO.Pipes;
using System.Text;
using System.Text.Json.Nodes;

namespace Nova;

/// Shows your game on your Discord profile, through the door that the Discord app opens for this on your own PC. It never sees your Discord login.
/// `open` connects to Discord, or gives nothing when it isn't running.
public sealed class DiscordStatus(Launcher nova, Func<Task<Stream?>>? open = null) : IDisposable {
    Stream? pipe; string shown = "", tried = ""; DateTime retry; bool busy, gone;
    public string Message { get; private set; } = "";

    public static byte[] Frame(uint kind, JsonObject body) {
        var words = Encoding.UTF8.GetBytes(body.ToJsonString()); var all = new byte[8 + words.Length];
        BinaryPrimitives.WriteUInt32LittleEndian(all, kind); BinaryPrimitives.WriteUInt32LittleEndian(all.AsSpan(4), (uint)words.Length); words.CopyTo(all, 8); return all;
    }
    static async Task<(uint Kind, JsonNode? Body)> Read(Stream from, CancellationToken stop) {
        var head = new byte[8]; await from.ReadExactlyAsync(head, stop); var size = BinaryPrimitives.ReadUInt32LittleEndian(head.AsSpan(4)); if (size > 65536) throw new InvalidDataException();
        var body = new byte[size]; await from.ReadExactlyAsync(body, stop); return (BinaryPrimitives.ReadUInt32LittleEndian(head), JsonNode.Parse(body));
    }
    static async Task<Stream?> Find() {
        for (var i = 0; i < 10; i++) {
            var door = new NamedPipeClientStream(".", "discord-ipc-" + i, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            try { await door.ConnectAsync(100); return door; } catch (Exception e) when (e is TimeoutException or IOException or UnauthorizedAccessException) { await door.DisposeAsync(); }
        }
        return null;
    }
    /// What Discord gets. Its texts need at least two letters.
    public static JsonObject Activity(int process, string game, DateTime start) {
        var name = game.Trim().Length < 2 ? "Roblox " + game.Trim() : game.Trim(); if (name.Length > 100) name = name[..100];
        return new() { ["cmd"] = "SET_ACTIVITY", ["args"] = new JsonObject { ["pid"] = process, ["activity"] = new JsonObject { ["details"] = name, ["state"] = "Playing Roblox", ["timestamps"] = new JsonObject { ["start"] = new DateTimeOffset(start).ToUnixTimeMilliseconds() } } }, ["nonce"] = Guid.NewGuid().ToString() };
    }
    public async Task Tick() {
        if (busy || gone) return;
        var x = nova.State.Extras; var ready = x.Discord && x.DiscordApp.Length is >= 17 and <= 20;
        if (!ready || nova.Playing is not { } now) { Close(); (tried, retry) = ("", default); Message = !x.Discord ? "" : !ready ? "Paste your application ID. It has 17 to 20 digits." : "Ready. It shows when you join a game."; return; }
        var want = x.DiscordApp + now.Place.Root + now.Join.Server; if (pipe != null && shown == want) return;
        if (want != tried) { tried = want; retry = default; } if (DateTime.UtcNow < retry) return;
        busy = true; retry = DateTime.UtcNow.AddMinutes(1); Close();
        try {
            if (await (open ?? Find)() is not { } door) { Message = "Open the Discord app to show your game."; return; }
            pipe = door; using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(8));
            await door.WriteAsync(Frame(0, new() { ["v"] = 1, ["client_id"] = x.DiscordApp }), limit.Token);
            if ((await Read(door, limit.Token)).Kind != 1) { Close(); Message = "Discord doesn't know this application ID."; return; }
            await door.WriteAsync(Frame(1, Activity(Environment.ProcessId, now.Place.Name, now.Join.Date)), limit.Token);
            if ((string?)(await Read(door, limit.Token)).Body?["evt"] == "ERROR") { Close(); Message = "Discord didn't accept the status."; return; }
            (shown, Message) = (want, $"Discord shows {now.Place.Name}."); _ = Wait(door);
        } catch (Exception e) when (e is IOException or OperationCanceledException or ObjectDisposedException or InvalidDataException or System.Text.Json.JsonException or InvalidOperationException) { Close(); Message = "Discord didn't answer. Nova tries again in a minute."; }
        finally { busy = false; if (gone) Close(); }
    }
    /// Notices when Discord is closed, and answers when it asks whether Nova is still there.
    async Task Wait(Stream door) {
        try { while (true) { var (kind, body) = await Read(door, default); if (kind == 2) break; if (kind == 3) await door.WriteAsync(Frame(4, body as JsonObject ?? [])); } }
        catch (Exception e) when (e is IOException or ObjectDisposedException or InvalidDataException or System.Text.Json.JsonException or InvalidOperationException or OperationCanceledException) { }
        if (pipe == door) { Close(); retry = DateTime.UtcNow.AddMinutes(1); Message = "Open the Discord app to show your game."; }
    }
    /// Discord takes the status away when Nova hangs up.
    void Close() { pipe?.Dispose(); pipe = null; shown = ""; }
    public void Dispose() { gone = true; Close(); }
}
