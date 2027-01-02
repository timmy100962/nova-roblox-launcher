import SwiftUI
import AppKit
import ScreenCaptureKit
import Darwin

// MARK: Time played and a look for each game

enum PlayTime {
    static func text(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 1 ? "Under a minute" : minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}

/// Where a game server is. It asks ipinfo.io, which only hears the server's address.
enum ServerPlace {
    private struct Answer: Decodable { let city: String?, region: String?, country: String? }
    static func name(city: String?, region: String?, country: String?) -> String? {
        guard let country, !country.isEmpty else { return nil }
        let land = Locale(identifier: "en_US").localizedString(forRegionCode: country) ?? country
        return [city, country == "US" ? region : nil, land].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
    /// Only addresses on the open internet, never one in someone's home.
    static func open(_ address: String) -> Bool {
        let p = address.split(separator: ".").compactMap { UInt8($0) }
        guard p.count == 4, address.split(separator: ".", omittingEmptySubsequences: false).count == 4 else { return false }
        return !(p[0] == 0 || p[0] == 10 || p[0] == 127 || p[0] >= 224 || (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 192 && p[1] == 168) || (p[0] == 169 && p[1] == 254) || (p[0] == 100 && (64...127).contains(p[1])))
    }
    static func find(_ address: String) async throws -> String? {
        guard open(address), let url = URL(string: "https://ipinfo.io/\(address)/json") else { return nil }
        let (data, reply) = try await URLSession(configuration: .ephemeral).data(from: url)
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let a = try JSONDecoder().decode(Answer.self, from: data)
        return name(city: a.city, region: a.region, country: a.country)
    }
}

extension LauncherStore {
    var extras: ExtrasPreferences { state.extras ?? ExtrasPreferences() }
    func setExtras(_ change: (inout ExtrasPreferences) -> Void) { var e = extras; change(&e); state.extras = e; statsOverlay.refresh(); manyRobloxes.refresh(); zoom.refresh(); music.refresh(); discord.refresh() }
    func extra(_ key: WritableKeyPath<ExtrasPreferences, Bool>) -> Binding<Bool> { Binding(get: { self.extras[keyPath: key] }, set: { on in self.setExtras { $0[keyPath: key] = on } }) }
    func addPlayTime(_ seconds: Double, root: String) { var all = state.playTime ?? [:]; all[root, default: 0] += seconds; state.playTime = all }

    /// Saves today's shader and crosshair for this game. They come back every time you play it.
    func saveLook(_ place: RobloxPlace) {
        let now = GameLook(name: place.name, shader: gameShader, crosshair: crosshair)
        setExtras { if $0.normal == nil { $0.normal = lookBefore ?? now }; $0.looks[place.root] = now }
        notify("This look is saved for \(place.name).")
    }
    func removeLook(_ root: String) { setExtras { $0.looks[root] = nil } }
    /// Called with the game you're in now, or nil. What you had before comes back when you leave.
    func useLook(for root: String?) {
        var e = extras
        lookBefore = root == nil ? nil : e.normal ?? GameLook(name: "", shader: gameShader, crosshair: crosshair)
        if let root, let look = e.looks[root] {
            if e.normal == nil { e.normal = GameLook(name: "", shader: gameShader, crosshair: crosshair) }
            state.gameShader = look.shader; state.crosshair = look.crosshair
        } else if let before = e.normal { state.gameShader = before.shader; state.crosshair = before.crosshair; e.normal = nil } else { return }
        state.extras = e; gameShaders.refresh(); crosshairs.refresh()
    }
}

// MARK: Stats and keys on screen

/// Counts how many times something happened in the last second.
struct Rate {
    private var marks: [(time: Double, count: UInt32)] = []
    mutating func add(_ count: UInt32, at time: Double) -> Int {
        marks.append((time, count)); while marks.count > 2, marks[1].time <= time - 1 { marks.removeFirst() }
        return Int(count &- marks[0].count)
    }
}

/// Counts the new pictures of the Roblox window, in a tiny copy of it so it costs almost nothing.
final class FrameCounter: NSObject, SCStreamOutput, @unchecked Sendable {
    private let lock = NSLock(); private var frames: UInt32 = 0, stream: SCStream?
    var count: UInt32 { lock.withLock { frames } }
    func start(_ id: CGWindowID) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CocoaError(.fileNoSuchFile) }
        let config = SCStreamConfiguration(); config.width = 64; config.height = 36; config.showsCursor = false; config.minimumFrameInterval = CMTime(value: 1, timescale: 240)
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "nova.frames")); try await s.startCapture(); stream = s
    }
    func stop() { let s = stream; stream = nil; Task { try? await s?.stopCapture() } }
    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first, info[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        lock.withLock { frames &+= 1 }
    }
}

@MainActor
final class StatsOverlayController: ObservableObject {
    struct Shown: Equatable { var lines: [String] = [], keys: Set<Int> = [], left = false, right = false }
    @Published private(set) var shown = Shown()
    private weak var store: LauncherStore?
    private var timer: Timer?, fast = false, panel: NSPanel?, clicks = Rate(), frames = Rate(), counter: FrameCounter?, counted: CGWindowID?, nextLines = 0.0, countAgain = 0.0
    static let keys = [("W", 13), ("A", 0), ("S", 1), ("D", 2), ("Space", 49), ("Shift", 56)]
    init(store: LauncherStore) { self.store = store }
    func refresh() {
        guard let e = store?.extras, e.stats || e.fps || e.keys || e.clicks else { stop(); return }
        if timer == nil || fast != e.keys {
            timer?.invalidate(); fast = e.keys
            let t = Timer(timeInterval: fast ? 1.0 / 30 : 0.25, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            timer = t; RunLoop.main.add(t, forMode: .common)
        }
        if !e.fps { endCounting() }
    }
    func stop() { timer?.invalidate(); timer = nil; hide() }
    private func endCounting() { counter?.stop(); counter = nil; counted = nil; frames = Rate() }
    private func hide() { panel?.orderOut(nil); panel = nil; endCounting() }
    private func tick() {
        guard timer != nil, let store else { return }
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer", let window = RobloxWindow.largest(of: [app.processIdentifier]) else { hide(); return }
        let e = store.extras, now = ProcessInfo.processInfo.systemUptime; var new = shown
        if e.fps, counted != window.id, now > countAgain, CGPreflightScreenCaptureAccess() {
            endCounting(); let c = FrameCounter(); counter = c; counted = window.id
            Task { do { try await c.start(window.id) } catch { if counter === c { endCounting(); countAgain = now + 5 } } }
        }
        if e.keys {
            new.keys = Set(Self.keys.map(\.1).filter { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) })
            new.left = CGEventSource.buttonState(.combinedSessionState, button: .left); new.right = CGEventSource.buttonState(.combinedSessionState, button: .right)
        }
        if now >= nextLines {
            nextLines = now + 0.25; var lines: [String] = []
            if e.fps, let counter { lines.append("\(frames.add(counter.count, at: now)) FPS") }
            if e.clicks { lines.append("\(clicks.add(CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown), at: now)) clicks/s") }
            if e.stats {
                lines.append(Date().formatted(date: .omitted, time: .shortened))
                if let playing = store.gameWatch.playing { lines.append(PlayTime.text(max(0, Date().timeIntervalSince(playing.join.date)))) }
                if e.place, let place = store.gameWatch.serverPlace { lines.append(place) }
            }
            new.lines = lines
        }
        if new != shown { shown = new }
        show(over: window.bounds, corner: e.corner)
    }
    private func show(over window: CGRect, corner: HUDPosition) {
        guard let store else { return }
        if panel == nil {
            let p = NSPanel(contentRect: window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
            p.level = .floating; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.contentView = NSHostingView(rootView: StatsView(controller: self).environmentObject(store)); p.orderFrontRegardless(); panel = p
        }
        guard let panel, let size = panel.contentView?.fittingSize else { return }
        let bar = RobloxWindow.bar(window, screens: NSScreen.screens.map(\.frame)), left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
        // Roblox has its own buttons in the top corners.
        let frame = CGRect(x: left ? window.minX + 12 : window.maxX - size.width - 12, y: top ? window.maxY - bar - 62 - size.height : window.minY + 12, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }
}
struct StatsView: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: StatsOverlayController
    private func key(_ name: String, _ on: Bool, _ width: CGFloat = 32) -> some View {
        Text(name).font(.system(size: name.count > 1 ? 11 : 14, weight: .bold)).frame(width: width, height: 30)
            .background(on ? AnyShapeStyle(store.accent) : AnyShapeStyle(.black.opacity(0.5)), in: RoundedRectangle(cornerRadius: 8))
    }
    var body: some View {
        let s = controller.shown, down = { (code: Int) in s.keys.contains(code) }
        VStack(alignment: .leading, spacing: 6) {
            if !s.lines.isEmpty {
                VStack(alignment: .leading, spacing: 2) { ForEach(s.lines, id: \.self) { Text($0).font(.system(size: 13, weight: .semibold)).monospacedDigit() } }
                    .padding(.horizontal, 10).padding(.vertical, 7).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }
            if store.extras.keys {
                VStack(spacing: 4) {
                    key("W", down(13))
                    HStack(spacing: 4) { key("A", down(0)); key("S", down(1)); key("D", down(2)) }
                    HStack(spacing: 4) { key("Shift", down(56), 50); key("Space", down(49), 50) }
                    HStack(spacing: 4) { key("Left", s.left, 50); key("Right", s.right, 50) }
                }
            }
        }.foregroundStyle(.white).fixedSize()
    }
}

// MARK: More than one Roblox

/// What people can buy with the game pass. Without a pass there is nothing to buy, and everyone has the free amount.
enum NovaPro {
    /// The number in the game pass's link on Roblox.
    static let pass: String? = nil
    static let free = 3, most = 10
    static func limit(pro: Bool) -> Int { pro ? most : free }
    /// Asks Roblox whether this account has the pass. The account is the one you proved is yours in Social.
    static func owns(_ user: String, pass: String) async -> Bool {
        guard let user = RobloxLinks.validID(user), let pass = RobloxLinks.validID(pass), let url = URL(string: "https://inventory.roblox.com/v1/users/\(user)/items/GamePass/\(pass)/is-owned"),
              let (data, reply) = try? await URLSession(configuration: .ephemeral).data(from: url), (reply as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "true"
    }
}

/// Opens more than one of Nova's own Roblox copy, and keeps the ones in the back quiet.
@MainActor
final class ManyRobloxes: ObservableObject {
    @Published private(set) var message = ""
    @Published private(set) var pro = false
    @Published private(set) var count = 0
    private weak var store: LauncherStore?
    private var timer: Timer?, covers: [pid_t: NSPanel] = [:], slowed: Set<pid_t> = [], opening = false
    init(store: LauncherStore) { self.store = store }
    private static var running: [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer") }
    static func canOpen(_ open: Int, pro: Bool) -> Bool { open < NovaPro.limit(pro: pro) }
    func checkPro() {
        guard let pass = NovaPro.pass, let me = store?.socialClient.me?.roblox else { return }
        Task { pro = await NovaPro.owns(me, pass: pass) }
    }
    /// Another Roblox next to the ones that are open.
    func open() {
        guard let store, !opening else { return }
        count = Self.running.count
        guard store.mods.many == true, store.managedReady, let record = store.managedRecord else { message = "Turn it on and build your copy first."; return }
        guard Self.canOpen(count, pro: pro) else { message = "\(count) are open, and that's the most\(pro ? "." : " for free.")"; return }
        let app = RobloxModBuilder.appURL(store.directory, record.versionID)
        guard Self.running.allSatisfy({ $0.bundleURL?.standardizedFileURL.path == app.standardizedFileURL.path }) else { message = "Quit the Roblox that's open. It isn't your newest copy, and it only allows one."; return }
        let config = NSWorkspace.OpenConfiguration(); config.createsNewApplicationInstance = true
        let before = count; opening = true; message = "Opening Roblox…"
        NSWorkspace.shared.openApplication(at: app, configuration: config) { _, error in Task { @MainActor in
            if let error { self.opening = false; self.message = "Could not open it: \(error.localizedDescription)"; return }
            try? await Task.sleep(for: .seconds(8)) // Roblox closes itself when it doesn't want to be open twice.
            self.opening = false; self.count = Self.running.count
            self.message = self.count > before ? "\(self.count) open." : "Roblox closed the extra one. Nova won't get around that."
        } }
    }
    func refresh() {
        guard store?.extras.quiet == true else { stop(); return }
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    func stop() {
        timer?.invalidate(); timer = nil
        covers.values.forEach { $0.orderOut(nil) }; covers = [:]
        slowed.forEach { Self.slow($0, false) }; slowed = []
    }
    /// macOS gives an app in the back less of the computer, and takes that back right away.
    nonisolated static func slow(_ pid: pid_t, _ on: Bool) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/taskpolicy"); p.arguments = [on ? "-b" : "-B", "-p", "\(pid)"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; if (try? p.run()) != nil { p.waitUntilExit() }
    }
    private func tick() {
        guard timer != nil else { return }
        let apps = Self.running, front = NSWorkspace.shared.frontmostApplication?.processIdentifier, all = Set(apps.map(\.processIdentifier)), back = all.subtracting([front ?? 0])
        if count != apps.count { count = apps.count }
        for pid in slowed.subtracting(back) { if all.contains(pid) { Self.slow(pid, false) }; slowed.remove(pid) }
        for pid in back.subtracting(slowed) { Self.slow(pid, true); slowed.insert(pid) }
        for (pid, cover) in covers where !back.contains(pid) { cover.orderOut(nil); covers[pid] = nil }
        for pid in back {
            guard let window = RobloxWindow.largest(of: [pid]) else { covers[pid]?.orderOut(nil); covers[pid] = nil; continue }
            cover(pid, window)
        }
    }
    private func cover(_ pid: pid_t, _ window: RobloxWindow) {
        let p = covers[pid] ?? {
            let p = NSPanel(contentRect: window.bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = true; p.backgroundColor = .black; p.hasShadow = false; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.level = .normal; p.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
            p.contentView = NSHostingView(rootView: QuietCover { NSRunningApplication(processIdentifier: pid)?.activate() }); covers[pid] = p; return p
        }()
        if p.frame != window.bounds { p.setFrame(window.bounds, display: true) }
        p.order(.above, relativeTo: Int(window.id)) // Right on top of this Roblox, and still under your other apps.
    }
}
struct QuietCover: View {
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            VStack(spacing: 6) { Image(systemName: "moon.zzz.fill").font(.system(size: 26)); Text("Resting to save power").font(.system(size: 14, weight: .semibold)); Text("Click to play this one").font(.system(size: 12)).opacity(0.75) }
                .foregroundStyle(.white.opacity(0.8)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: The page

struct ExtrasView: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View { ExtrasPage(watch: store.gameWatch, clips: store.clips, many: store.manyRobloxes) }
}
private struct ExtrasPage: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var watch: GameWatch
    @ObservedObject var clips: ClipController
    @ObservedObject var many: ManyRobloxes
    @State private var warn = false
    private func small(_ text: String) -> some View { Text(text).font(store.font(12)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal: false, vertical: true) }
    private func box<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        Panel { VStack(alignment: .leading, spacing: 12) { Label(title, systemImage: icon).font(store.font(18, .bold)); content() } }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PlayingNow(watch: watch)
                box("On your screen", "gauge.with.dots.needle.67percent") {
                    Toggle("Clock and time in this game", isOn: store.extra(\.stats))
                    Toggle("FPS", isOn: Binding(get: { store.extras.fps }, set: { on in if on { _ = CGRequestScreenCaptureAccess() }; store.setExtras { $0.fps = on } }))
                    Toggle("Clicks each second", isOn: store.extra(\.clicks))
                    Toggle("Keys and mouse buttons", isOn: store.extra(\.keys))
                    Picker("Corner", selection: Binding(get: { store.extras.corner }, set: { c in store.setExtras { $0.corner = c } })) { ForEach(HUDPosition.allCases) { Text($0.rawValue).tag($0) } }.frame(maxWidth: 300)
                    small("Shows over Roblox, and clicks go through it. FPS counts new pictures in the Roblox window, so it can't go above what your screen shows. The keys are W, A, S, D, Shift and Space, and nothing you press is saved.")
                }
                box("Clips and screenshots", "record.circle") {
                    Toggle("Keep the last 30 seconds ready", isOn: Binding(get: { store.extras.clips }, set: { on in store.setExtras { $0.clips = on }; clips.refresh(ask: on) }))
                    HStack {
                        NovaButton(title: "Save clip", icon: "square.and.arrow.down", primary: true) { clips.save() }.disabled(!store.extras.clips)
                        NovaButton(title: "Screenshot", icon: "camera") { clips.screenshot() }
                        NovaButton(title: "Open folder", icon: "folder") { clips.reveal() }
                    }
                    if !clips.message.isEmpty { Text(clips.message).font(store.font(12, .semibold)).foregroundStyle(store.accent) }
                    small("While this is on, press Control–Option–C in a game for a clip or Control–Option–S for a screenshot. Nova's HUD isn't in them. It only records the Roblox window and its sound, and everything stays in Movies → Nova on this Mac. Recording uses some power, so games can run a bit slower.")
                }
                box("A look for each game", "wand.and.stars") {
                    if let place = watch.playing?.place { NovaButton(title: "Save this look for \(place.name)", icon: "plus", primary: true) { store.saveLook(place) } }
                    else { small("Join a game, set up your shader and crosshair, then come back here and save them for that game.") }
                    ForEach(store.extras.looks.sorted { $0.value.name < $1.value.name }, id: \.key) { root, look in
                        HStack { VStack(alignment: .leading) { Text(look.name).font(store.font(14, .semibold)); small("Shader: \(look.shader.shader.rawValue) · Crosshair: \(look.crosshair?.enabled == true ? "on" : "off")") }; Spacer(); RoundIcon(icon: "trash", label: "Remove the look for \(look.name)") { store.removeLook(root) } }
                    }
                    if !store.extras.looks.isEmpty { small("Your normal look comes back when you leave the game.") }
                }
                box("Where your server is", "globe") {
                    Toggle("Show the city of the server I'm in", isOn: Binding(get: { store.extras.place }, set: { on in store.setExtras { $0.place = on }; watch.findServer() }))
                    if store.extras.place, let place = watch.serverPlace { Text(place).font(store.font(15, .semibold)).foregroundStyle(store.accent) }
                    small("Nova asks ipinfo.io where the game server's address is. Like every website, it also sees your own address. It can be wrong about the city.")
                }
                box("More than one Roblox", "square.on.square") {
                    Toggle("Let my copy open more than once", isOn: Binding(get: { store.mods.many == true }, set: { on in if on { warn = true } else { store.setMany(false) } }))
                    if store.mods.many == true {
                        HStack {
                            NovaButton(title: "Open another Roblox", icon: "plus.square.on.square", primary: true) { many.open() }.disabled(!store.managedReady)
                            if !store.managedReady { NovaButton(title: "Build my copy", icon: "shippingbox") { store.buildManagedRoblox() }.disabled(store.modBusy) }
                        }
                        if let text = store.modBuildMessage, !store.managedReady { small(text) }
                    }
                    if !many.message.isEmpty { Text(many.message).font(store.font(12, .semibold)).foregroundStyle(store.accent) }
                    small("\(NovaPro.free) are free. " + (many.pro ? "You have Nova Pro, so you can open \(NovaPro.most)." : NovaPro.pass == nil ? "Nova Pro with up to \(NovaPro.most) isn't out yet." : "Nova Pro opens up to \(NovaPro.most). Add your Roblox account in Social so Nova can see that you have it."))
                    if !many.pro, let pass = NovaPro.pass { HStack { NovaButton(title: "Get Nova Pro", icon: "star") { if let url = URL(string: "https://www.roblox.com/game-pass/\(pass)") { NSWorkspace.shared.open(url) } }; NovaButton(title: "I have it", icon: "arrow.clockwise") { many.checkPro() } } }
                    Divider()
                    Toggle("Low FPS mode for the ones in the back", isOn: store.extra(\.quiet))
                    small("Covers every Roblox you aren't using with a black screen and gives it less of your Mac, so the one in front runs better. Click a black one to play it. For the lowest graphics too, turn on FPS mode in Roblox Mods and build your copy.")
                }
                MoreExtras(zoom: store.zoom, discord: store.discord)
            }.padding(28)
        }
        .onAppear { many.checkPro() }
        .alert("This can get your accounts banned", isPresented: $warn) {
            Button("Turn it on", role: .destructive) { store.setMany(true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Roblox only lets one Roblox run at a time, and its terms say not to get around parts of its service. Nova changes that limit in its own copy. Your installed Roblox stays as it is. Many games also ban farming with more accounts.") }
    }
}
