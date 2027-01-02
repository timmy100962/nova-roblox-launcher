import SwiftUI
import AppKit
import Vision
import ScreenCaptureKit

/// Finds a name in a line of text that was read from a picture.
enum NameFinder {
    /// Letters that reading often mixes up count as the same one.
    private static func plain(_ c: Character) -> Character? {
        switch c { case "i", "l", "1", "|", "I", "L": return "l"; case "o", "O", "0": return "o"; default: return c.isLetter || c.isNumber ? c.lowercased().first : nil }
    }
    /// Where the name ends in the line, or nothing. It has to be the whole name: "Sam" isn't in "Samuel".
    static func range(of name: String, in line: String) -> Range<String.Index>? {
        let want = name.compactMap(plain); guard want.count >= 3 else { return nil }
        let have = line.indices.compactMap { i in plain(line[i]).map { (i, $0) } }; guard have.count >= want.count else { return nil }
        func part(_ c: Character) -> Bool { c == "_" || plain(c) != nil }
        for start in 0...(have.count - want.count) where zip(want, have[start...]).allSatisfy({ $0 == $1.1 }) {
            let from = have[start].0, to = line.index(after: have[start + want.count - 1].0)
            if from > line.startIndex, part(line[line.index(before: from)]) { continue }
            if to < line.endIndex, part(line[to]) { continue }
            // 1,234 isn't in 51,234,000.
            if from > line.startIndex { let b = line.index(before: from); if line[b] == "," || line[b] == ".", b > line.startIndex, line[line.index(before: b)].isNumber, line[from].isNumber { continue } }
            if to < line.endIndex, line[to] == "," || line[to] == ".", line.index(after: to) < line.endIndex, line[line.index(after: to)].isNumber, line[line.index(before: to)].isNumber { continue }
            return from..<to
        }
        return nil
    }
    /// Every place where the name is in the picture, as parts of its size from the top left.
    static func find(_ name: String, in image: CGImage) -> [CGRect] { find([name], in: image)[0] }
    /// The words are only read once for all names.
    static func find(_ names: [String], in image: CGImage) -> [[CGRect]] {
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.usesLanguageCorrection = false; request.minimumTextHeight = 0
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return names.map { name in (request.results ?? []).compactMap { line in
            guard let text = line.topCandidates(1).first, let range = range(of: name, in: text.string), let box = try? text.boundingBox(for: range)?.boundingBox else { return nil }
            return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
        } }
    }
}

/// Other words over your own ones, in the colors that were there.
struct FakeCover: Equatable {
    var rect: CGRect, text: String, back: NSColor, ink: NSColor
    /// The color around the words, and the one that differs most from it.
    init?(_ rect: CGRect, _ text: String, in image: CGImage) {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let around = CGRect(x: rect.minX * w - 3, y: rect.minY * h - 2, width: rect.width * w + 6, height: rect.height * h + 4)
        let box = around.integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard box.width > 4, box.height > 4, let piece = image.cropping(to: box) else { return nil }
        let wide = piece.width, high = piece.height; var b = [UInt8](repeating: 0, count: wide * high * 4)
        guard let c = CGContext(data: &b, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(piece, in: CGRect(x: 0, y: 0, width: wide, height: high))
        func color(_ i: Int) -> [Int] { (0..<3).map { Int(b[i * 4 + $0]) } }
        func far(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).reduce(0) { $0 + abs($1.0 - $1.1) } }
        func light(_ c: [Int]) -> Int { c[0] + c[1] + c[2] }
        let edge: [[Int]] = (0..<high).map { color($0 * wide) }.sorted { light($0) < light($1) }
        let back: [Int] = edge[edge.count / 2]
        let ink: [Int] = (0..<wide * high).map(color).max { far($0, back) < far($1, back) } ?? [255, 255, 255]
        func ns(_ c: [Int]) -> NSColor { NSColor(srgbRed: CGFloat(c[0]) / 255, green: CGFloat(c[1]) / 255, blue: CGFloat(c[2]) / 255, alpha: 1) }
        self.rect = rect; self.text = text; self.back = ns(back); self.ink = ns(ink)
    }
    func words(_ size: CGSize) -> NSAttributedString { NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: max(7, rect.height * size.height * 0.92), weight: .semibold), .foregroundColor: ink]) }
    /// Where the new words are, for the check that follows them.
    func end(_ size: CGSize) -> CGRect { var r = rect; r.size.width = words(size).size().width / size.width; return r }
    /// The covered part, as wide as the longer of the two.
    func area(_ size: CGSize) -> CGRect { var r = rect; r.size.width = max(rect.width, (words(size).size().width + 2) / size.width); return r }
}
private final class FakeCoverView: NSView {
    let cover: FakeCover, size: CGSize
    init(_ cover: FakeCover, _ size: CGSize) {
        self.cover = cover; self.size = size; let a = cover.area(size)
        super.init(frame: CGRect(x: a.minX * size.width - 1, y: size.height * (1 - a.maxY) - 1, width: a.width * size.width + 2, height: a.height * size.height + 2))
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirty: NSRect) { cover.back.setFill(); bounds.fill(); let t = cover.words(size), s = t.size(); t.draw(at: CGPoint(x: 1, y: (bounds.height - s.height) / 2)) }
}

/// Puts a pretend blue check next to your name in Roblox. It's a picture on your own screen: nobody else in the game sees it.
/// Looks for your name in the Roblox window, and draws the check beside it. Clicks go through.
@MainActor
final class FakeVerifyController: ObservableObject {
    @Published private(set) var message = ""
    private weak var store: LauncherStore?
    private var timer: Timer?, panel: NSPanel?, stage = RobloxStage(), lastLook = Date.distantPast, next = Date.distantPast, scanning = false, misses = 0, run = 0
    private(set) var spots: [CGRect] = [], covers: [FakeCover] = []
    init(store: LauncherStore) { self.store = store }
    private var wanted: FakeVerifyPreferences? { store?.state.fakeVerify.flatMap { ($0.on && $0.name.count >= 3) || !$0.swaps.isEmpty ? $0 : nil } }
    func refresh(ask: Bool = false) {
        guard wanted != nil else { stop(); message = store?.state.fakeVerify?.on == true ? "Type your name as Roblox shows it." : ""; return }
        guard CGPreflightScreenCaptureAccess() || (ask && CGRequestScreenCaptureAccess()) else {
            stop(); message = "Turn on Nova in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen Nova."; return
        }
        run += 1; scanning = false; next = .distantPast; message = "Ready. It shows when Roblox is in front and your name is on the screen."
        if timer == nil {
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            timer = t; RunLoop.main.add(t, forMode: .common)
        }
    }
    func stop() { timer?.invalidate(); timer = nil; run += 1; scanning = false; hide() }
    private func hide() { panel?.orderOut(nil); panel = nil; spots = []; covers = []; misses = 0 }
    private func tick() {
        guard timer != nil, let wanted else { return }
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer", let window = RobloxWindow.largest(of: [app.processIdentifier]) else { hide(); return }
        if let panel, panel.frame != window.bounds { show(spots, covers, over: window.bounds) }
        guard !scanning, Date() >= next else { return }
        if Date().timeIntervalSince(lastLook) > 3 { stage.look(); lastLook = Date() }
        let game = stage.read() == "UGCGame", run = run; scanning = true
        Task {
            let found = await Self.scan(window.id, wanted, game: game)
            guard run == self.run else { return }
            // shortcut: reads the words twice a second at home and less in a game, to leave power for the game. Follow the picture itself if the check lags too much.
            scanning = false; next = Date().addingTimeInterval(game ? 1.5 : 0.4)
            guard let found else { return }
            let none = found.names.isEmpty && found.covers.isEmpty; misses = none ? misses + 1 : 0
            if !none { show(found.names, found.covers, over: window.bounds) } else if !game || misses > 1 { hide() }
        }
    }
    /// In a game it only reads the top right, where the player list is.
    nonisolated private static func scan(_ id: CGWindowID, _ wanted: FakeVerifyPreferences, game: Bool) async -> (names: [CGRect], covers: [FakeCover])? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let window = content.windows.first(where: { $0.windowID == id }) else { return nil }
        let config = SCStreamConfiguration(); config.width = Int(window.frame.width * 2); config.height = Int(window.frame.height * 2); config.showsCursor = false; config.ignoreShadowsSingleWindow = true
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config) else { return nil }
        let part = game ? CGRect(x: 0.6, y: 0, width: 0.4, height: 0.7) : CGRect(x: 0, y: 0, width: 1, height: 1), w = CGFloat(image.width), h = CGFloat(image.height)
        guard let piece = image.cropping(to: CGRect(x: part.minX * w, y: part.minY * h, width: part.width * w, height: part.height * h)) else { return nil }
        return look(for: wanted, in: piece, part)
    }
    nonisolated static func look(for wanted: FakeVerifyPreferences, in piece: CGImage, _ part: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> (names: [CGRect], covers: [FakeCover]) {
        func whole(_ r: CGRect) -> CGRect { CGRect(x: part.minX + r.minX * part.width, y: part.minY + r.minY * part.height, width: r.width * part.width, height: r.height * part.height) }
        let swaps = wanted.swaps, found = NameFinder.find([wanted.name] + swaps.map { $0[0] }, in: piece)
        let covers = zip(swaps, found.dropFirst()).flatMap { swap, spots in spots.compactMap { spot in FakeCover(spot, swap[1], in: piece).map { var c = $0; c.rect = whole(spot); return c } } }
        return (wanted.on ? found[0].map(whole) : [], covers)
    }
    /// The check goes right after the name, as tall as its letters.
    static func badge(beside name: CGRect, in size: CGSize) -> CGRect {
        let side = min(40, max(12, name.height * size.height * 0.95))
        return CGRect(x: name.maxX * size.width + side * 0.25, y: size.height * (1 - name.midY) - side / 2, width: side, height: side)
    }
    static let picture: NSImage? = NSImage(systemSymbolName: "checkmark.seal.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 48, weight: .bold).applying(.init(paletteColors: [.white, NSColor(srgbRed: 0.04, green: 0.45, blue: 1, alpha: 1)])))
    func show(_ names: [CGRect], _ covers: [FakeCover] = [], over window: CGRect) {
        if panel == nil {
            let p = NSPanel(contentRect: window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
            p.level = .floating; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]; p.contentView = NSView(); p.orderFrontRegardless(); panel = p
        }
        guard let panel, let view = panel.contentView else { return }
        if panel.frame != window { panel.setFrame(window, display: true) } else if spots == names, self.covers == covers, !view.subviews.isEmpty { return }
        spots = names; self.covers = covers
        // The check goes after the pretend name when there is one.
        let ends = names.prefix(8).map { name in covers.first { $0.rect == name }?.end(window.size) ?? name }
        view.subviews = covers.prefix(12).map { FakeCoverView($0, window.size) } + ends.map { let v = NSImageView(frame: Self.badge(beside: $0, in: window.size)); v.image = Self.picture; v.imageScaling = .scaleProportionallyUpOrDown; return v }
    }
}

struct FakeVerifyPanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: FakeVerifyController
    private func set(_ change: (inout FakeVerifyPreferences) -> Void, ask: Bool = false) { var v = store.state.fakeVerify ?? .init(); change(&v); store.state.fakeVerify = v; controller.refresh(ask: ask) }
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { store.state.fakeVerify?.on == true }, set: { on in set({ $0.on = on; if $0.name.isEmpty { $0.name = store.socialClient.me?.username ?? "" } }, ask: on) })) {
                    Label("Fake Verify", systemImage: "checkmark.seal.fill").font(store.font(17, .bold))
                }.tint(store.accent)
                Text("Puts a pretend blue check next to your name in Roblox. Only you see it, and your account doesn't change. You don't need to build a copy.").font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                TextField("Your name, as Roblox shows it", text: Binding(get: { store.state.fakeVerify?.name ?? "" }, set: { name in set { $0.name = String(name.prefix(30)) } })).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                Divider()
                HStack {
                    TextField("Pretend name", text: Binding(get: { store.state.fakeVerify?.shownName ?? "" }, set: { t in set({ $0.shownName = t.isEmpty ? nil : String(t.prefix(30)) }, ask: !t.isEmpty) }))
                    TextField("Your Robux, as Roblox shows it", text: Binding(get: { store.state.fakeVerify?.robux ?? "" }, set: { t in set { $0.robux = t.isEmpty ? nil : String(t.prefix(20)) } }))
                    TextField("Pretend Robux", text: Binding(get: { store.state.fakeVerify?.shownRobux ?? "" }, set: { t in set({ $0.shownRobux = t.isEmpty ? nil : String(t.prefix(20)) }, ask: !t.isEmpty) }))
                }.textFieldStyle(.roundedBorder).frame(maxWidth: 620)
                Text("Covers your name and Robux with other words on your own screen. Your Robux don't change. It needs 3 letters or digits to find them, and your clips and Nova's screenshots show the real ones.").font(store.font(12)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal: false, vertical: true)
                if !controller.message.isEmpty { Text(controller.message).font(store.font(12)).foregroundStyle(store.accent) }
                Text("It works on the Roblox home page and on the player list in games. The check can lag a little when you scroll. Nova reads the words in the Roblox window on this Mac, and nothing is saved or sent. It's just for fun, so don't use it to trick people.").font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}
