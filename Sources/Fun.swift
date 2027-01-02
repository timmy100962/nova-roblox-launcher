import SwiftUI
import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import Compression
import ScreenCaptureKit

// MARK: Keys that work everywhere

/// Control + Option and a letter, also while Roblox is in front.
@MainActor
final class HotKeys {
    private var keys: [EventHotKeyRef] = [], handler: EventHandlerRef?
    fileprivate let signature: OSType, actions: [UInt32: () -> Void]
    /// `signature` has to be different for each set of keys.
    init(_ signature: OSType, _ actions: [UInt32: () -> Void]) {
        self.signature = signature; self.actions = actions
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            var id = EventHotKeyID()
            guard let data, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<HotKeys>.fromOpaque(data).takeUnretainedValue()
            return MainActor.assumeIsolated {
                guard id.signature == me.signature, let action = me.actions[id.id] else { return OSStatus(eventNotHandledErr) }
                action(); return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return }
        for code in actions.keys {
            var key: EventHotKeyRef?
            if RegisterEventHotKey(code, UInt32(controlKey | optionKey), EventHotKeyID(signature: signature, id: code), GetApplicationEventTarget(), 0, &key) == noErr, let key { keys.append(key) }
        }
    }
    func end() { keys.forEach { UnregisterEventHotKey($0) }; keys = []; if let handler { RemoveEventHandler(handler) }; handler = nil }
}

// MARK: Zoom

/// Shows the middle of Roblox bigger. It stays off in shooters, where it would be unfair, and where Nova doesn't know the game.
@MainActor
final class ZoomController: ObservableObject {
    @Published private(set) var message = ""
    @Published private(set) var on = false
    private weak var store: LauncherStore?
    private var keys: HotKeys?, timer: Timer?, panel: NSPanel?, stream: SCStream?, pictures: ZoomPictures?, target: RobloxWindow?
    init(store: LauncherStore) { self.store = store }
    static func allowed(_ place: RobloxPlace?) -> Bool {
        guard let genre = place?.genre, !genre.isEmpty else { return false }
        return (genre + " " + place!.name).range(of: #"shoot|\bfps\b|sniper|\bguns?\b|battlegrounds|battle royale|arsenal"#, options: [.regularExpression, .caseInsensitive]) == nil
    }
    /// The part of the window that fills the screen, in points.
    static func part(_ size: CGSize, _ times: Double) -> CGRect { CGRect(x: size.width * (1 - 1 / times) / 2, y: size.height * (1 - 1 / times) / 2, width: size.width / times, height: size.height / times) }
    func refresh() {
        guard store?.extras.zoom != nil else { stop(); return }
        if keys == nil { keys = HotKeys(0x4E5A4F4D, [UInt32(kVK_ANSI_Z): { [weak self] in self?.toggle() }]) }
    }
    func stop() { keys?.end(); keys = nil; end(); message = "" }
    private func end() {
        timer?.invalidate(); timer = nil; panel?.orderOut(nil); panel = nil; target = nil; on = false
        let s = stream; stream = nil; pictures = nil; Task { try? await s?.stopCapture() }
    }
    private var window: RobloxWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer" else { return nil }
        return RobloxWindow.largest(of: [app.processIdentifier])
    }
    func toggle() {
        if on { end(); return }
        guard let store, let times = store.extras.zoom, let window else { return }
        guard let place = store.gameWatch.playing?.place else { message = "Zoom works once you're in a game."; return }
        guard Self.allowed(place) else { message = "Zoom is off in \(place.name), because it's a shooter or Nova doesn't know what kind of game it is."; NSSound.beep(); return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { message = "Turn on Nova in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen Nova."; return }
        on = true; target = window; message = ""
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in Task { @MainActor in self?.check() } }
        timer = t; RunLoop.main.add(t, forMode: .common)
        Task { do { try await begin(window, times) } catch { end(); message = "Zoom didn't start: \(error.localizedDescription)" } }
    }
    /// Ends when Roblox goes to the back, moves, or opens another game.
    private func check() {
        guard on, let target else { return }
        guard let now = window, now.id == target.id, now.bounds == target.bounds, Self.allowed(store?.gameWatch.playing?.place) else { end(); return }
    }
    private func begin(_ window: RobloxWindow, _ times: Double) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let source = content.windows.first(where: { $0.windowID == window.id }) else { throw CocoaError(.fileNoSuchFile) }
        let config = SCStreamConfiguration(), size = window.bounds.size
        config.sourceRect = Self.part(size, times); config.width = Int(size.width * 2); config.height = Int(size.height * 2); config.scalesToFit = true
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60); config.queueDepth = 3; config.showsCursor = false; config.ignoreShadowsSingleWindow = true
        let view = NSView(frame: CGRect(origin: .zero, size: size)); view.wantsLayer = true; view.layer?.contentsGravity = .resizeAspectFill
        let p = ZoomPictures { [weak view] surface in view?.layer?.contents = surface }, s = SCStream(filter: SCContentFilter(desktopIndependentWindow: source), configuration: config, delegate: nil)
        try s.addStreamOutput(p, type: .screen, sampleHandlerQueue: DispatchQueue(label: "nova.zoom", qos: .userInteractive))
        guard on else { return }
        stream = s; pictures = p; try await s.startCapture()
        guard on, target?.id == window.id else { try? await s.stopCapture(); return }
        let panel = NSPanel(contentRect: window.bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]; panel.contentView = view; panel.orderFrontRegardless(); self.panel = panel
    }
}
private final class ZoomPictures: NSObject, SCStreamOutput, @unchecked Sendable {
    private let show: @MainActor (IOSurface) -> Void
    init(_ show: @escaping @MainActor (IOSurface) -> Void) { self.show = show }
    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let surface = buffer.imageBuffer.flatMap({ CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() }) else { return }
        let picture = unsafeBitCast(surface, to: IOSurface.self); DispatchQueue.main.async { MainActor.assumeIsolated { self.show(picture) } }
    }
}

// MARK: Seasons

struct SeasonView: View {
    let season: Season
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still)) { time in
            Canvas { canvas, size in
                let now = time.date.timeIntervalSinceReferenceDate, pieces = season.pieces
                for i in 0..<34 {
                    func part(_ k: Double) -> Double { let x = sin(Double(i) * k + k) * 43758.5; return x - x.rounded(.down) }
                    let speed = 18 + part(12.9) * 30, high = size.height + 60
                    let y = (part(7.7) * high + now * speed).truncatingRemainder(dividingBy: high) - 30, x = part(3.3) * size.width + sin(now * 0.6 + Double(i)) * 18
                    canvas.opacity = 0.2 + part(5.1) * 0.35
                    canvas.draw(Text(pieces[i % pieces.count]).font(.system(size: 9 + part(9.2) * 11)).foregroundColor(.white), at: CGPoint(x: x, y: y))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct SeasonLayer: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View { if let season = store.extras.season?.shown() { SeasonView(season: season) } }
}

// MARK: Music

/// Plays your own music files while you play.
@MainActor
final class MusicPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing = false
    @Published private(set) var title = ""
    @Published private(set) var message = ""
    private weak var store: LauncherStore?
    private var player: AVAudioPlayer?, keys: HotKeys?
    private(set) var index = 0
    init(store: LauncherStore) { self.store = store }
    private var songs: [String] { store?.extras.music ?? [] }
    func refresh() {
        guard !songs.isEmpty else { stop(); return }
        if keys == nil { keys = HotKeys(0x4E4D5553, [UInt32(kVK_ANSI_P): { [weak self] in self?.toggle() }, UInt32(kVK_ANSI_N): { [weak self] in self?.skip(1) }]) }
        player?.volume = Float(store?.extras.volume ?? 0.5)
    }
    func stop() { player?.stop(); player = nil; playing = false; title = ""; keys?.end(); keys = nil }
    func toggle() {
        if let player { if playing { player.pause() } else { player.play() }; playing.toggle() } else { start(index) }
    }
    func skip(_ by: Int) { guard !songs.isEmpty else { return }; start((index + by + songs.count) % songs.count) }
    /// Tries the songs after it when a file is gone or can't be played.
    private func start(_ first: Int) {
        player?.stop(); player = nil; playing = false; let songs = songs
        for step in 0..<songs.count {
            let i = (first + step) % songs.count, url = URL(fileURLWithPath: songs[i])
            guard let p = try? AVAudioPlayer(contentsOf: url) else { continue }
            p.delegate = self; p.volume = Float(store?.extras.volume ?? 0.5); p.play()
            player = p; index = i; playing = true; title = url.deletingPathExtension().lastPathComponent; message = ""; return
        }
        title = ""; message = songs.isEmpty ? "" : "Nova can't play these files. They may have been moved."
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in if self.player === player { self.skip(1) } } }
    func pick() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.audio]; panel.allowsMultipleSelection = true; panel.canChooseDirectories = true; panel.message = "Pick songs, or a folder with songs."
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }
    func add(_ urls: [URL]) {
        let found = urls.flatMap { url -> [URL] in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [url] }
            return ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }.filter { ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "alac", "ogg"].contains($0.pathExtension.lowercased()) }.map(\.path)
        guard !found.isEmpty else { message = "There are no songs in there."; return }
        message = ""; store?.setExtras { e in let old = e.music ?? []; e.music = Array((old + found.filter { !old.contains($0) }).prefix(500)) }
    }
    func clear() { stop(); index = 0; message = ""; store?.setExtras { $0.music = nil } }
}
struct MusicControls: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var music: MusicPlayer
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let songs = store.extras.music, !songs.isEmpty {
                Text(music.title.isEmpty ? "\(songs.count) songs ready" : music.title).font(store.font(14, .semibold)).lineLimit(1)
                HStack {
                    NovaButton(title: "Back", icon: "backward.fill") { music.skip(-1) }
                    NovaButton(title: music.playing ? "Pause" : "Play", icon: music.playing ? "pause.fill" : "play.fill", primary: true) { music.toggle() }
                    NovaButton(title: "Skip", icon: "forward.fill") { music.skip(1) }
                }
                HStack { Image(systemName: "speaker.wave.2"); Slider(value: Binding(get: { store.extras.volume ?? 0.5 }, set: { v in store.setExtras { $0.volume = v } })) }.frame(maxWidth: 280)
            }
            HStack {
                NovaButton(title: "Add songs", icon: "plus") { music.pick() }
                if store.extras.music != nil { NovaButton(title: "Clear list", icon: "xmark") { music.clear() } }
            }
            if !music.message.isEmpty { Text(music.message).font(store.font(12)).foregroundStyle(store.accent) }
        }
    }
}

// MARK: Share your setup

/// Your look as a short text. It only holds choices that come with Nova: no files, names, accounts or settings that need a permission.
struct SetupCode: Codable, Equatable {
    var shader: GameShaderPreferences?, crosshair: CrosshairPreferences?, shiftLock: Crosshair?, sky: String?, cursor: String?, emoji: EmojiStyle?, plain: Bool?, fps: Bool?, season: Season?
    static let start = "NOVA1-"
    var text: String? {
        guard let json = try? JSONEncoder().encode(self), let small = try? (json as NSData).compressed(using: .zlib) as Data else { return nil }
        return Self.start + small.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    /// Nil when it isn't a code from Nova. Numbers outside of what the sliders allow are pulled back.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines); guard text.hasPrefix(Self.start), text.count < 4000 else { return nil }
        var code = text.dropFirst(Self.start.count).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/"); code += String(repeating: "=", count: (4 - code.count % 4) % 4)
        guard let small = Data(base64Encoded: code), let json = Self.open(small), var s = try? JSONDecoder().decode(SetupCode.self, from: json) else { return nil }
        func fix(_ c: inout Crosshair) { c.color = HexColor.normalize(c.color) ?? "#FFFFFF"; c.size = min(60, max(6, c.size)); c.thickness = min(8, max(1, c.thickness)) }
        if var c = s.crosshair { fix(&c.look); c.nudge = min(40, max(-40, c.nudge)); s.crosshair = c }
        if var c = s.shiftLock { fix(&c); s.shiftLock = c }
        if let strength = s.shader?.strength { s.shader!.strength = min(1, max(0, strength)) }
        if let sky = s.sky, RobloxSky(rawValue: sky) == nil { s.sky = nil }
        if let cursor = s.cursor, !BuiltInAssets.cursors.contains(where: { $0.id == cursor }) { s.cursor = nil }
        self = s
    }
    /// At most 16 KB, so a made-up code can't fill the memory.
    private static func open(_ small: Data) -> Data? {
        var out = [UInt8](repeating: 0, count: 16384)
        let n = small.withUnsafeBytes { b in b.bindMemory(to: UInt8.self).baseAddress.map { compression_decode_buffer(&out, out.count, $0, small.count, nil, COMPRESSION_ZLIB) } ?? 0 }
        return n > 0 && n < out.count ? Data(out.prefix(n)) : nil
    }
    init(shader: GameShaderPreferences?, crosshair: CrosshairPreferences?, mods: RobloxModProfile, season: Season?) {
        self.shader = shader; self.crosshair = crosshair; shiftLock = mods.shiftLock; sky = mods.sky; emoji = mods.emoji; plain = mods.plainTextures; fps = mods.fpsMode; self.season = season
        cursor = mods.cursorEnabled ? BuiltInAssets.cursors.first { $0.name == mods.cursorPresetName }?.id : nil
    }
    var summary: String {
        var all: [String] = []
        if let shader, shader.shader != .off { all.append("\(shader.shader.rawValue) shader") }
        if crosshair?.enabled == true { all.append("crosshair") }
        if shiftLock != nil { all.append("Shift Lock crosshair") }
        if let sky = sky.flatMap(RobloxSky.init) { all.append("\(sky.name) sky") }
        if let cursor { all.append(BuiltInAssets.cursors.first { $0.id == cursor }?.name ?? "cursor") }
        if let emoji { all.append("\(emoji.rawValue) emojis") }
        if plain == true { all.append("plain textures") }
        if fps == true { all.append("FPS mode") }
        if let season { all.append("\(season.rawValue) season") }
        return all.isEmpty ? "Everything off" : all.joined(separator: ", ")
    }
}
extension LauncherStore {
    var setup: SetupCode { SetupCode(shader: gameShader, crosshair: crosshair, mods: mods, season: extras.season) }
    /// Your own files, like a font, a sound or a downloaded mod, stay as they are.
    func use(_ setup: SetupCode) {
        state.crosshair = setup.crosshair; crosshairs.refresh(); setExtras { $0.season = setup.season }
        let cursor = setup.cursor.flatMap { id in BuiltInAssets.cursors.first { $0.id == id } }, picture = cursor.flatMap { try? BuiltInAssets.data($0.file) }
        choose("Setup loaded.") { p in
            p.shiftLock = setup.shiftLock; p.sky = setup.sky; p.emoji = setup.emoji; p.plainTextures = setup.plain; p.fpsMode = setup.fps
            if let cursor, let picture { p.cursorData = picture; p.cursorPresetName = cursor.name; p.cursorTip = nil; p.cursorEnabled = true }
        }
        setGameShader { $0 = setup.shader ?? GameShaderPreferences() }
    }
}

// MARK: Discord status

/// Shows your game on your Discord profile, through the Discord app on this Mac. It never signs in and never sees your account.
final class DiscordPipe: @unchecked Sendable {
    private let fd: Int32
    private init(_ fd: Int32) { self.fd = fd }
    deinit { close(fd) }
    /// Discord listens in the folder for temporary files, as discord-ipc-0 to 9.
    static func open(_ folder: String = NSTemporaryDirectory()) -> DiscordPipe? {
        for i in 0..<10 {
            let path = (folder as NSString).appendingPathComponent("discord-ipc-\(i)"); var place = sockaddr_un(); place.sun_family = sa_family_t(AF_UNIX)
            guard FileManager.default.fileExists(atPath: path), path.utf8.count < MemoryLayout.size(ofValue: place.sun_path) else { continue }
            withUnsafeMutableBytes(of: &place.sun_path) { $0.copyBytes(from: path.utf8) }
            let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { continue }
            var yes: Int32 = 1, wait = timeval(tv_sec: 4, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size)); setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
            let ok = withUnsafePointer(to: &place) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
            if ok == 0 { return DiscordPipe(fd) }; close(fd)
        }
        return nil
    }
    static func frame(_ kind: UInt32, _ body: [String: Any]) -> Data {
        let json = (try? JSONSerialization.data(withJSONObject: body)) ?? Data(); var d = Data()
        for n in [kind, UInt32(json.count)] { withUnsafeBytes(of: n.littleEndian) { d.append(contentsOf: $0) } }
        return d + json
    }
    private func read(_ count: Int) -> [UInt8]? {
        var all = [UInt8](repeating: 0, count: count), have = 0
        while have < count { let n = all.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress! + have, count - have) }; guard n > 0 else { return nil }; have += n }
        return all
    }
    /// Sends one message and waits for the answer. Nil when Discord is gone.
    func ask(_ kind: UInt32, _ body: [String: Any]) -> (kind: UInt32, body: [String: Any])? {
        let d = [UInt8](Self.frame(kind, body)); var sent = 0
        while sent < d.count { let n = d.withUnsafeBytes { write(fd, $0.baseAddress! + sent, d.count - sent) }; guard n > 0 else { return nil }; sent += n }
        guard let head = read(8) else { return nil }
        func number(_ i: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(head[i + $1]) << UInt32(8 * $1) } }
        guard number(4) < 1_000_000, let text = read(Int(number(4))), let json = try? JSONSerialization.jsonObject(with: Data(text)) as? [String: Any] else { return nil }
        return (number(0), json)
    }
}
@MainActor
final class DiscordStatus: ObservableObject {
    @Published private(set) var message = ""
    private weak var store: LauncherStore?
    private let folder: String, work = DispatchQueue(label: "nova.discord")
    private var pipe: DiscordPipe?, app = "", watching: AnyCancellable?, retry: Timer?, run = 0
    init(store: LauncherStore, folder: String = NSTemporaryDirectory()) { self.store = store; self.folder = folder }
    static func appID(_ text: String?) -> String? { text.flatMap { (17...20).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber } ? $0 : nil } }
    static func activity(_ name: String, since: Date) -> [String: Any] {
        let name = name.count < 2 ? "Roblox " + name : String(name.prefix(100))
        return ["details": name, "state": "Playing Roblox", "timestamps": ["start": Int(since.timeIntervalSince1970 * 1000)]]
    }
    func refresh() {
        guard let store, store.extras.discord == true else { stop(); return }
        guard Self.appID(store.extras.discordApp) != nil else { stop(); message = "Add your Discord application ID first."; return }
        if watching == nil { watching = store.gameWatch.$playing.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] in self?.show($0) } } // It starts with the game you're in now.
        else if app != store.extras.discordApp { pipe = nil; show(store.gameWatch.playing) }
    }
    /// Closing the connection takes the status away.
    func stop() { watching = nil; retry?.invalidate(); retry = nil; pipe = nil; run += 1; message = "" }
    func show(_ playing: GameWatch.Playing?) {
        guard let id = Self.appID(store?.extras.discordApp) else { return }
        retry?.invalidate(); retry = nil; run += 1
        guard let playing else { pipe = nil; message = "Ready. It shows when you join a game."; return }
        let mine = run, open = app == id ? pipe : nil, folder = folder, activity = Self.activity(playing.place.name, since: playing.join.date), pid = ProcessInfo.processInfo.processIdentifier; app = id
        work.async {
            var used = open, problem: String?
            if used == nil {
                used = DiscordPipe.open(folder)
                if let hello = used?.ask(0, ["v": 1, "client_id": id]) { if hello.kind != 1 { used = nil; problem = "Discord doesn't know this application ID." } } else { used = nil; problem = "Open the Discord app to show your game." }
            }
            if let pipe = used {
                if let answer = pipe.ask(1, ["cmd": "SET_ACTIVITY", "args": ["pid": pid, "activity": activity], "nonce": UUID().uuidString]) { if answer.body["evt"] as? String == "ERROR" { problem = "Discord didn't accept the status." } }
                else { used = nil; problem = "Discord closed. Nova tries again in a minute." }
            }
            let result = used
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard mine == self.run else { return }
                self.pipe = result; self.message = problem ?? "Discord shows \(playing.place.name)."
                if result == nil { self.retry = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in Task { @MainActor in self?.show(self?.store?.gameWatch.playing) } } }
            } }
        }
    }
}
