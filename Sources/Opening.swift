import AppKit
import SwiftUI
import WebKit

/// The page with the animation, which the Windows app shows too.
enum OpeningPage {
    static func html(_ style: OpeningStyle, theme: LauncherTheme, loop: Bool) -> String? {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Opening") else { return nil }
        return html(style, theme: theme, loop: loop, folder: folder)
    }
    static func html(_ style: OpeningStyle, theme: LauncherTheme, loop: Bool, folder: URL) -> String? {
        func file(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
        guard let page = file("opening.html"), let look = file("opening.css"), let script = file("opening.js") else { return nil }
        var ask = ["style": style.rawValue, "a": theme.accent, "b": theme.secondary, "back": theme.background]; if loop { ask["loop"] = "1" }
        guard let data = try? JSONEncoder().encode(ask) else { return nil }
        // One piece of text, so the web view doesn't need to read any files. Nothing in it may look like the end of the script.
        let settings = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        return page.replacingOccurrences(of: #"<link rel="stylesheet" href="opening.css">"#, with: "<style>\(look)</style>")
            .replacingOccurrences(of: #"<script src="opening.js"></script>"#, with: "<script>window.OPENING=\(settings);\n\(script)</script>")
    }
    @MainActor static func view(_ html: String) -> WKWebView {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config); view.underPageBackgroundColor = .black
        view.loadHTMLString(html, baseURL: nil); return view
    }
}

/// Plays an animation over Roblox's window when Roblox opens. It is only a picture on top: clicks go through, and Roblox loads behind it.
@MainActor
final class OpeningController {
    private weak var store: LauncherStore?
    private var timer: Timer?, panel: NSPanel?, web: WKWebView?, page = "", begun = Date.distantPast, ready: Date?, leaving = false
    /// The Robloxes that already had their animation.
    private var greeted: Set<pid_t>?
    var playing: Bool { panel != nil }
    init(store: LauncherStore) { self.store = store }
    func refresh() {
        guard let store, store.opening != .off else { stop(); return }
        guard timer == nil else { return }
        // A Roblox that was open before Nova doesn't get one.
        greeted = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").map(\.processIdentifier).filter { RobloxWindow.largest(of: [$0]) != nil })
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    func stop() { timer?.invalidate(); timer = nil; close(); web = nil }
    private func tick() {
        guard timer != nil else { return }
        // A page takes a moment to load. It does that while Roblox is still starting, so the animation is ready when the window comes.
        if web == nil, NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").contains(where: { greeted?.contains($0.processIdentifier) != true }) { load() }
        // Roblox stays open without a window after you quit it. Its animation waits until there is a window to play on.
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer" else { close(); return }
        let pid = app.processIdentifier
        guard playing || greeted?.contains(pid) != true, let window = RobloxWindow.largest(of: [pid]) else { return }
        greeted?.insert(pid); follow(window.bounds)
    }
    /// Keeps a page that is already there when nothing about it changed.
    private func load() {
        guard !playing, let store, let html = OpeningPage.html(store.opening, theme: store.theme, loop: false), web == nil || html != page else { return }
        page = html; web = OpeningPage.view(html)
    }
    /// Starts the animation over this window, or keeps it there until it's over.
    func follow(_ window: CGRect) {
        let bar = RobloxWindow.bar(window, screens: NSScreen.screens.map(\.frame)), frame = CGRect(x: window.minX, y: window.minY, width: window.width, height: window.height - bar)
        if panel == nil {
            load(); guard let store, let view = web else { return }
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
            p.level = .floating + 1; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let box = NSView(frame: CGRect(origin: .zero, size: frame.size))
            box.wantsLayer = true; box.layer?.backgroundColor = NSColor(store.background).cgColor; box.layer?.masksToBounds = true
            if bar > 0 { box.layer?.cornerRadius = 10; box.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner] }
            view.frame = box.bounds; view.autoresizingMask = [.width, .height]; box.addSubview(view)
            p.contentView = box; p.orderFrontRegardless(); panel = p; begun = Date(); ready = nil; leaving = false
        }
        guard let panel else { return }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if ready == nil, web?.title == "Playing" { ready = Date() }
        guard !leaving, ready.map({ Date().timeIntervalSince($0) > 2.9 }) ?? false || Date().timeIntervalSince(begun) > 6 else { return }
        leaving = true
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.5; panel.animator().alphaValue = 0 }, completionHandler: { [weak self] in MainActor.assumeIsolated { if self?.panel === panel { self?.close() } } })
    }
    private func close() { guard panel != nil else { return }; panel?.orderOut(nil); panel?.contentView = nil; panel = nil; web = nil }
}

private struct OpeningPreview: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView { context.coordinator.html = html; return OpeningPage.view(html) }
    func updateNSView(_ view: WKWebView, context: Context) { if context.coordinator.html != html { context.coordinator.html = html; view.loadHTMLString(html, baseURL: nil) } }
    final class Shown { var html = "" }
    func makeCoordinator() -> Shown { Shown() }
}

struct OpeningPanel: View {
    @EnvironmentObject var store: LauncherStore
    private var loading: Binding<RobloxLoadingStyle> {
        Binding(get: { store.mods.loadingStyle ?? .original }, set: { value in var p = store.mods; p.loadingStyle = value; store.state.robloxMods = p })
    }
    private func color(_ key: WritableKeyPath<RobloxModProfile, String?>, fallback: String) -> Binding<String> {
        Binding(get: { store.mods[keyPath: key] ?? fallback }, set: { value in var p = store.mods; p[keyPath: key] = value; store.state.robloxMods = p })
    }
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 13) {
                Label("Opening animation", systemImage: "play.rectangle").font(store.font(20, .bold))
                Text("Plays over Roblox every time you open it. You don't need to build a copy. Nova has to be open.").font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                Picker("Animation", selection: Binding(get: { store.opening }, set: { store.state.opening = $0; store.openings.refresh() })) {
                    ForEach(OpeningStyle.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                if store.opening != .off, let html = OpeningPage.html(store.opening, theme: store.theme, loop: true) {
                    OpeningPreview(html: html).allowsHitTesting(false).aspectRatio(16 / 9, contentMode: .fit).frame(maxWidth: 520).clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityLabel("Preview of \(store.opening.rawValue)")
                    Text("It uses the colors of your Nova theme. Roblox loads behind it, and it lasts about three seconds.").font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                }
                Divider()
                Picker("Picture behind Roblox's own loading screen", selection: loading) { ForEach(RobloxLoadingStyle.allCases) { Text($0.rawValue).tag($0) } }
                if loading.wrappedValue != .original {
                    if loading.wrappedValue != .image { HexEditor(label: "Color", value: color(\.loadingColor, fallback: "#10121E")) }
                    if loading.wrappedValue == .gradient { HexEditor(label: "Second color", value: color(\.loadingAccent, fallback: "#34245A")) }
                    if loading.wrappedValue == .image { NovaButton(title: "Choose image", icon: "photo") { store.importLoadingImage() } }
                    if let data = try? RobloxLoadingArt.render(store.mods), let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                Text("The picture needs a built copy, and games may show a loading screen of their own.").font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}
