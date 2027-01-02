import SwiftUI
import AppKit
import CoreGraphics
import ScreenCaptureKit
import UniformTypeIdentifiers

final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// A separate macOS window that follows Roblox while Nova is running.
@MainActor
final class GameOverlayController: ObservableObject {
    @Published var expanded = false { didSet { reposition() } }
    @Published var chatOpen = false { didSet { if chatOpen != oldValue { chatChanged() } } }
    @Published private(set) var watching = false
    @Published private(set) var visible = false
    @Published private(set) var now = Date()
    @Published private(set) var sessionStarted: Date?
    @Published private(set) var countdownEnd: Date?
    @Published private(set) var countdownFinished = false
    @Published private(set) var stopwatchStarted: Date?
    @Published private(set) var stopwatchAccumulated: TimeInterval = 0
    @Published private(set) var laps: [TimeInterval] = []
    private weak var store: LauncherStore?
    private var panel: HUDPanel?
    private var timer: Timer?
    private var sessionPID: pid_t?
    private var lastBounds: CGRect?
    private var dragged: HUDSpot?, chatDragged: HUDSpot?
    private var homeButton: HUDPanel?, chat: HUDPanel?
    private var stage = RobloxStage(), lastLook = Date.distantPast
    init(store: LauncherStore) { self.store = store }

    func arm() {
        guard let store, store.hud.enabled else { return }
        if timer != nil { tick(); return }
        expanded = store.hud.initiallyExpanded
        watching = true
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer = t
        RunLoop.main.add(t, forMode: .common)
        tick()
    }
    func stop() {
        timer?.invalidate(); timer = nil
        panel?.orderOut(nil); panel?.close(); panel = nil
        homeButton?.orderOut(nil); homeButton = nil; closeChat()
        lastBounds = nil; sessionPID = nil; sessionStarted = nil
        visible = false; watching = false
        countdownEnd = nil; countdownFinished = false
        stopwatchStarted = nil; stopwatchAccumulated = 0; laps = []
    }
    func refresh() {
        guard store?.hud.enabled == true else { stop(); return }
        if timer == nil { arm() } else { tick() }
    }
    private func hidePanel() {
        panel?.orderOut(nil); homeButton?.orderOut(nil); chat?.orderOut(nil); lastBounds = nil
        if visible { visible = false }
    }
    private func tick() {
        guard let store, store.hud.enabled else { stop(); return }
        let date = Date()
        if Int(date.timeIntervalSince1970) != Int(now.timeIntervalSince1970) { now = date }
        if let end = countdownEnd, date >= end {
            countdownEnd = nil; countdownFinished = true
            NSSound.beep()
        }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer")
        guard !apps.isEmpty else {
            if sessionPID != nil { sessionPID = nil; sessionStarted = nil }
            hidePanel()
            return // Keep watching for the next Roblox launch.
        }
        let foreground = NSWorkspace.shared.frontmostApplication
        let pid = apps.first(where: { $0.processIdentifier == foreground?.processIdentifier })?.processIdentifier ?? apps[0].processIdentifier
        if sessionPID != pid {
            sessionPID = pid; sessionStarted = date
        }
        guard apps.contains(where: { $0.processIdentifier == foreground?.processIdentifier }) ||
                (foreground?.processIdentifier == ProcessInfo.processInfo.processIdentifier && (panel?.isKeyWindow == true || chat?.isKeyWindow == true || NSApp.modalWindow != nil)), // A question from the chat counts too.
              let bounds = RobloxWindow.largest(of: Set(apps.map(\.processIdentifier)))?.bounds else {
            hidePanel(); return
        }
        show(over: bounds)
        if date.timeIntervalSince(lastLook) > 3 { stage.look(); lastLook = date }
        showHomeButton(over: stage.read() == "LuaApp" ? bounds : nil)
    }
    /// Where Nova's button goes: the free place under Me in Roblox's side menu, or nil when the window is too small to have it.
    /// shortcut: measured on Roblox 0.751, measure again when Roblox changes its side menu.
    static func underMe(_ window: CGRect, screens: [CGRect]) -> CGRect? {
        guard window.width >= 1000, window.height >= 580 else { return nil }
        return CGRect(x: window.minX + 2, y: window.maxY - RobloxWindow.bar(window, screens: screens) - 432, width: 59, height: 54)
    }
    /// Nova's own button, floating over the Roblox home page. Nil hides it.
    func showHomeButton(over bounds: CGRect?) {
        guard let store, let bounds, let frame = Self.underMe(bounds, screens: NSScreen.screens.map(\.frame)) else { homeButton?.orderOut(nil); return }
        if homeButton == nil { homeButton = floating(RobloxSideButton { [weak self] in self?.openSettings() }.environmentObject(store), shadow: false) }
        if homeButton?.frame != frame { homeButton?.setFrame(frame, display: true) }
        if homeButton?.isVisible != true { homeButton?.orderFrontRegardless() }
    }
    /// Opens Nova Chat on the game, or closes it when it is open.
    func toggleChat() {
        if store?.hud.chatButton == false, var p = store?.hud { p.chatButton = nil; store?.state.gameHUD = p; if let bounds = lastBounds { show(over: bounds) } }
        chatOpen.toggle()
    }
    private func chatChanged() {
        reposition()
        guard let chat, chat.isVisible else { return }
        chat.becomesKeyOnlyIfNeeded = !chatOpen
        if chatOpen { chat.makeKeyAndOrderFront(nil) } else { chat.orderOut(nil); chat.orderFrontRegardless() } // Closing gives the keyboard back to the game.
    }
    func closeChat() { chatOpen = false; chat?.close(); chat?.contentView = nil; chat = nil }
    private func floating(_ view: some View, shadow: Bool) -> HUDPanel {
        let p = HUDPanel(contentRect: .zero,styleMask: [.borderless,.nonactivatingPanel],backing: .buffered,defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = shadow
        p.level = .floating; p.isFloatingPanel = true; p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        p.contentView = NSHostingView(rootView: view)
        return p
    }
    func show(over bounds: CGRect) {
        guard let store else { return }
        if panel == nil { panel = floating(GameHUDPanel(controller: self).environmentObject(store), shadow: true) }
        lastBounds = bounds
        reposition()
        if panel?.isVisible != true { panel?.orderFrontRegardless() }
        if store.hud.chatButton == false { if chat != nil { closeChat() } }
        else {
            if chat == nil { chat = floating(GameChatPanel(controller: self).environmentObject(store), shadow: true); reposition() }
            if chat?.isVisible != true { chat?.orderFrontRegardless() }
        }
        if !visible { visible = true }
    }
    private func reposition() {
        guard let bounds = lastBounds, let store, let panel else { return }
        let prefs = store.hud
        let width = min(bounds.width - 24, expanded ? (prefs.compact ? 320 : 400) : 156)
        let height = min(bounds.height - 48, expanded ? (prefs.compact ? 370 : 480) : 42)
        guard width > 0, height > 0 else { return }
        let size = CGSize(width: width,height: height)
        let frame = CGRect(origin: (dragged ?? prefs.place).origin(in: bounds,size),size: size)
        if panel.frame != frame { panel.setFrame(frame,display: true) }
        guard let chat else { return }
        let room = CGSize(width: min(bounds.width - 24, chatOpen ? 340 : 42), height: min(bounds.height - 48, chatOpen ? 480 : 42))
        let place = CGRect(origin: (chatDragged ?? prefs.chatSpot ?? Self.beside(frame, room, in: bounds)).origin(in: bounds, room), size: room)
        if chat.frame != place { chat.setFrame(place, display: true) }
    }
    /// Next to the HUD, on the side with more room, and level with its outer edge.
    static func beside(_ hud: CGRect, _ size: CGSize, in bounds: CGRect) -> HUDSpot {
        HUDSpot(origin: CGPoint(x: hud.midX > bounds.midX ? hud.minX - 8 - size.width : hud.maxX + 8, y: hud.midY > bounds.midY ? hud.maxY - size.height : hud.minY), in: bounds, size)
    }
    func drag(to origin: CGPoint) {
        guard let bounds = lastBounds, let panel else { return }
        dragged = HUDSpot(origin: origin,in: bounds,panel.frame.size)
        reposition()
    }
    func endDrag() {
        guard let spot = dragged, let store else { return }
        var p = store.hud; p.spot = spot; store.state.gameHUD = p
        dragged = nil
    }
    func dragChat(to origin: CGPoint) {
        guard let bounds = lastBounds, let chat else { return }
        chatDragged = HUDSpot(origin: origin, in: bounds, chat.frame.size)
        reposition()
    }
    func endChatDrag() {
        guard let spot = chatDragged, let store else { return }
        var p = store.hud; p.chatSpot = spot; store.state.gameHUD = p
        chatDragged = nil
    }
    func openSettings(_ section: Section = .hud) {
        store?.navigate(section)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { !($0 is HUDPanel) && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
        hidePanel()
    }
    func startCountdown(seconds: TimeInterval) {
        guard seconds > 0, seconds <= 3600 else { return }
        now = Date(); countdownEnd = now.addingTimeInterval(seconds); countdownFinished = false
    }
    func cancelCountdown() { countdownEnd = nil; countdownFinished = false }
    var stopwatchElapsed: TimeInterval {
        stopwatchAccumulated + (stopwatchStarted.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
    func toggleStopwatch() {
        now = Date()
        if let start = stopwatchStarted {
            stopwatchAccumulated += max(0, now.timeIntervalSince(start)); stopwatchStarted = nil
        } else { stopwatchStarted = now }
    }
    func resetStopwatch() { stopwatchStarted = nil; stopwatchAccumulated = 0; laps = [] }
    func lap() {
        now = Date()
        guard stopwatchStarted != nil else { return }
        laps.insert(stopwatchElapsed, at: 0); laps = Array(laps.prefix(5))
    }
}

/// Looks like the buttons in Roblox's side menu, with its own background so it can be read on a light one too.
struct RobloxSideButton: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .semibold))
                Text("HUD\nsettings").font(.system(size: 9.5, weight: .semibold)).multilineTextAlignment(.center).lineSpacing(-1)
            }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(hover ? 0.7 : 0.45), in: RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help("Open Nova").accessibilityLabel("HUD settings")
    }
}

/// The empty part of a floating panel's top bar. Dragging it moves the panel.
struct PanelDragArea: NSViewRepresentable {
    let drag: (CGPoint) -> Void, end: () -> Void
    var click: () -> Void = {}
    final class Grip: NSView {
        var drag: (CGPoint) -> Void = { _ in }, end: () -> Void = {}, click: () -> Void = {}
        private var grab: CGPoint?, moved = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { grab = event.locationInWindow; moved = false }
        override func mouseDragged(with event: NSEvent) {
            // The place on screen, because the place in the window changes as the window moves.
            guard let grab, let point = event.cgEvent?.location, let top = NSScreen.screens.first?.frame.maxY else { return }
            let to = CGPoint(x: point.x - grab.x, y: top - point.y - grab.y), from = window?.frame.origin ?? to
            guard moved || hypot(to.x - from.x, to.y - from.y) > 4 else { return } // A small move is still a click.
            moved = true; drag(to)
        }
        override func mouseUp(with event: NSEvent) { grab = nil; if moved { end() } else { click() } }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { view.drag = drag; view.end = end; view.click = click }
}

/// Draws the chosen shader over a game, or the chosen background over the Roblox home page, in a click-through window while Roblox is in front.
@MainActor
final class GameShaderController: ObservableObject {
    @Published private(set) var message = ""
    private weak var store: LauncherStore?
    private var timer: Timer?
    private var panel: NSPanel?
    private var stream: SCStream?
    private var output: GameShaderStream?
    private var target: RobloxWindow?
    private var run = 0
    private var retryAfter = Date.distantPast
    private var stage = RobloxStage(), lastLook = Date.distantPast, inGame = true
    private var home = RobloxHomePreferences(), art: MTLTexture?
    private var sky: LiveSky?, faces: MTLTexture?
    init(store: LauncherStore) { self.store = store }
    private var look: GameShaderPreferences { store?.gameShader ?? GameShaderPreferences() }
    /// Whether there is something to draw on what Roblox shows now.
    private var wanted: Bool { inGame ? look.shader != .off || faces != nil : art != nil }
    private var status: String {
        if inGame { return look.shader != .off ? "\(look.shader.rawValue) is on." : sky != nil ? output?.skyFound == true ? "Your sky is on." : "Looking for this game's sky. Look up at it for a moment." : "Ready. It shows on the Roblox home page." }
        return art == nil ? "Ready. It starts when you join a game." : "Your Roblox background is on."
    }

    func refresh(askForPermission: Bool = false) {
        let home = store?.robloxHome ?? RobloxHomePreferences()
        let sky = store.flatMap { $0.liveSky ? LiveSky($0.mods, directory: $0.directory) : nil }
        guard look.shader != .off || home.style != .original || sky != nil else { self.sky = nil; faces = nil; stop(); say(""); return }
        guard let gpu = GameShaderGPU.shared else { say("This Mac can't run game shaders."); return }
        if home != self.home {
            self.home = home
            art = home.style == .original ? nil : (try? RobloxLoadingArt.draw(home.style, color: home.color, second: home.second, picture: home.image, width: 1920, height: 1200)).flatMap(gpu.texture)
        }
        if sky != self.sky {
            self.sky = sky
            if sky == nil { faces = nil }
            Task {
                guard let sky, let sides = await Task.detached(operation: { sky.sides() }).value, sky == self.sky else { return }
                faces = SkyPainter.texture(sides, device: gpu.device); refresh()
            }
        }
        guard CGPreflightScreenCaptureAccess() || (askForPermission && CGRequestScreenCaptureAccess()) else {
            say("Turn on Nova in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen Nova.")
            return
        }
        output?.use(look, art: inGame ? nil : art, sky: faces)
        if timer == nil {
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            timer = t; RunLoop.main.add(t, forMode: .common)
        }
        tick()
    }
    func stop() { timer?.invalidate(); timer = nil; end() }
    private func say(_ text: String) { if message != text { message = text } }
    private func end() {
        run += 1
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil; output = nil; target = nil
        panel?.orderOut(nil); panel = nil
    }
    private func tick() {
        guard timer != nil else { return }
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer",
              let window = RobloxWindow.largest(of: [app.processIdentifier]) else {
            if target != nil { end() }
            if Date() >= retryAfter { say("Ready. It shows when Roblox is in front.") }
            return
        }
        if Date().timeIntervalSince(lastLook) > 3 { stage.look(); lastLook = Date() }
        let now = stage.read(), playing = now == nil || now == "UGCGame" // Without a log, Nova can't tell, so shaders stay on.
        if playing != inGame { inGame = playing; output?.use(look, art: inGame ? nil : art, sky: faces) }
        guard wanted else {
            if target != nil { end() }
            say(status); return
        }
        if stream != nil { say(status) }
        if let target, target.id == window.id, target.bounds.size == window.bounds.size {
            if target.bounds != window.bounds { panel?.setFrame(window.bounds, display: true); self.target = window }
            return
        }
        guard Date() >= retryAfter else { return }
        end(); target = window
        let run = run
        Task { await begin(window, run) }
    }
    private func begin(_ window: RobloxWindow, _ run: Int) async {
        guard let gpu = GameShaderGPU.shared else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard run == self.run else { return }
            guard let source = content.windows.first(where: { $0.windowID == window.id }) else { throw CocoaError(.fileNoSuchFile) }
            let screen = NSScreen.screens.first { $0.frame.intersects(window.bounds) } ?? NSScreen.main
            let scale = screen?.backingScaleFactor ?? 2
            let config = SCStreamConfiguration()
            config.width = Int(window.bounds.width * scale); config.height = Int(window.bounds.height * scale)
            config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(min(120, max(60, screen?.maximumFramesPerSecond ?? 60))))
            config.pixelFormat = kCVPixelFormatType_32BGRA // No color space: on a display that isn't sRGB, macOS would change the colors, and then the game's sky no longer looks like its pictures.
            config.showsCursor = false; config.ignoreShadowsSingleWindow = true; config.queueDepth = 3
            let output = GameShaderStream(gpu: gpu, look: look, art: inGame ? nil : art, sky: faces, scale: scale, bar: RobloxWindow.bar(window.bounds, screens: NSScreen.screens.map(\.frame))) { [weak self] error in
                Task { @MainActor in self?.failed(error, run) }
            }
            // Only the Roblox window is captured, so Nova never films its own filter.
            let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: source), configuration: config, delegate: output)
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.work)
            try await stream.startCapture()
            guard run == self.run, let bounds = target?.bounds else { try? await stream.stopCapture(); return }
            self.stream = stream; self.output = output
            show(output.layer, at: bounds)
            refresh() // The look may have changed while this was starting.
        } catch { failed(error, run) }
    }
    private func failed(_ error: Error, _ run: Int) {
        guard run == self.run else { return }
        if (error as? SCStreamError)?.code == .userStopped {
            store?.setGameShader { $0.shader = .off }; store?.setRobloxHome { $0.style = .original }; store?.setLiveSky(false) // Stopped from the menu bar.
            return
        }
        end(); retryAfter = Date().addingTimeInterval(3)
        say("The shader stopped: \(error.localizedDescription)")
    }
    private func show(_ layer: CAMetalLayer, at bounds: CGRect) {
        let p = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.level = NSWindow.Level(NSWindow.Level.floating.rawValue - 1) // Above Roblox, below the HUD.
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(frame: CGRect(origin: .zero, size: bounds.size))
        view.layer = layer; view.wantsLayer = true; p.contentView = view
        p.orderFrontRegardless(); panel = p
    }
}

struct GameHUDPanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameOverlayController
    @State private var tab: HUDTab = .quick
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Group {
                    Image(systemName: "sparkle").foregroundStyle(Color(hex: store.hud.accent))
                    Text("Nova HUD").font(store.font(13,.bold))
                    Spacer(minLength: 4)
                }.allowsHitTesting(false)
                if controller.expanded {
                    Button { controller.openSettings() } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 28, height: 42).contentShape(Rectangle())
                    }.help("Open Nova HUD settings")
                }
                Button { controller.expanded.toggle() } label: {
                    Image(systemName: controller.expanded ? "chevron.up" : "chevron.down").frame(width: 28, height: 42).contentShape(Rectangle())
                }.help(controller.expanded ? "Collapse HUD" : "Expand HUD")
            }.buttonStyle(.plain).padding(.leading,13).padding(.trailing,5).frame(height: 42)
                .background(PanelDragArea(drag: controller.drag, end: controller.endDrag).help("Drag to move the HUD"))
            if controller.expanded {
                Divider().opacity(0.4)
                if store.hud.layout == .sidebar {
                    HStack(alignment: .top,spacing: 4) {
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(store.hud.tabs) { item in tabButton(item) }
                            }.padding(.vertical,10)
                        }.frame(width: 82)
                        tabContent
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.hud.tabs) { item in tabButton(item) }
                        }.padding(8)
                    }.fixedSize(horizontal: false, vertical: true)
                    tabContent
                }
            }
        }
        .frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .top)
        .foregroundStyle(.white).background {
            ZStack {
                Color(hex: store.hud.background).opacity(store.hud.opacity)
                if store.hud.useMedia && [.image,.video].contains(store.appearance.backgroundKind) {
                    CustomBackdrop(appearance: store.appearance).opacity(0.7)
                }
                // Drawn, not real glass, so nothing has to blur a moving game.
                LinearGradient(colors: [.white.opacity(0.15),.white.opacity(0.02),Color(hex: store.hud.accent).opacity(0.2)],
                               startPoint: .topLeading,endPoint: .bottomTrailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20)).novaRim(RoundedRectangle(cornerRadius: 20))
        .preferredColorScheme(.dark)
        .onAppear { tab = store.hud.initialTab }
        .onChange(of: store.hud.tabs) { _, tabs in if !tabs.contains(tab) { tab = .quick } }
        .onChange(of: store.hud.initialTab) { _, initial in tab = initial }
    }
    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .quick: HUDQuickJoin()
        case .servers: HUDServerFinder()
        case .ai:
            ScrollView {
                VStack(alignment: .leading,spacing: 10) {
                    ScreenHelperAsk()
                    NovaButton(title: "AI settings",icon: "key") { controller.openSettings(.ai) }
                    AIGuessClueView(compact: true)
                }.padding(8)
            }
        case .afk:
            ScrollView { CircleWalkHUDControl().padding(13).frame(maxWidth: .infinity, alignment: .leading) }
        case .shaders: HUDShaders(controller: store.gameShaders)
        case .tools: HUDSessionTools(controller: controller)
        case .notes: ScrollView { HUDNotesEditor().padding(13) }
        case .skies: HUDSkies(controller: store.gameShaders)
        case .cursors: HUDCursors()
        case .social: EmptyView() // A button that opens the chat next to the HUD.
        }
    }
    private func tabButton(_ item: HUDTab) -> some View {
        Button { if item == .social { controller.toggleChat() } else { tab = item } } label: {
            VStack(spacing: 3) {
                Image(systemName: item.icon).font(.system(size: 12))
                Text(item.title).font(store.font(11,.semibold))
            }.frame(minWidth: 46, maxWidth: store.hud.layout == .sidebar ? .infinity : nil).padding(7)
                .background(tab == item ? Color(hex: store.hud.accent).opacity(0.45) : .white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).help(item == .social ? "Open Nova Chat" : item.title)
    }
}

/// The chat on the game: a round button next to the HUD that opens into the chat. The page keeps running while it is closed.
struct GameChatPanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameOverlayController
    @State private var started = false
    @State private var error: String?
    @State private var reload = UUID()
    var body: some View {
        let open = controller.chatOpen, shape = RoundedRectangle(cornerRadius: open ? 20 : 21)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: open ? 13 : 16)).foregroundStyle(Color(hex: store.hud.accent))
                if open {
                    Text("Nova Chat").font(store.font(13, .bold))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up").frame(width: 28)
                }
            }.padding(.leading, open ? 13 : 0).padding(.trailing, open ? 5 : 0).frame(maxWidth: .infinity).frame(height: open ? 38 : 42).allowsHitTesting(false)
                .background(PanelDragArea(drag: controller.dragChat, end: controller.endChatDrag, click: controller.toggleChat).help(open ? "Close the chat, or drag to move it" : "Open Nova Chat, or drag to move it"))
                .accessibilityElement().accessibilityLabel(open ? "Close Nova Chat" : "Open Nova Chat").accessibilityAddTraits(.isButton).accessibilityAction { controller.toggleChat() }
            if started {
                Group {
                    if let service = store.socialService, error == nil {
                        SocialWebView(service: service, compact: true, error: $error).id(service.origin.absoluteString + service.key + reload.uuidString)
                    } else {
                        VStack(spacing: 10) {
                            Text(error ?? "Nova Chat isn't online yet.").font(store.font(13))
                            if error != nil { NovaButton(title: "Try again", icon: "arrow.clockwise") { error = nil; reload = UUID() } }
                        }.padding(10)
                    }
                }.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).foregroundStyle(.white)
        .background {
            ZStack {
                Color(hex: store.hud.background).opacity(store.hud.opacity)
                LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.02), Color(hex: store.hud.accent).opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(shape).novaRim(shape).preferredColorScheme(.dark)
        .overlay(alignment: .topTrailing) { if !open { ChatBadge(alerts: store.chatAlerts).allowsHitTesting(false) } }
        .onChange(of: open) { _, open in if open { started = true } }
    }
}

struct HUDCornerPicker: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        Picker("Position", selection: store.hudCorner) {
            if store.hud.spot != nil { Text("Where you dragged it").tag(HUDPosition?.none) }
            ForEach(HUDPosition.allCases) { Text($0.rawValue).tag(Optional($0)) }
        }
    }
}
struct HUDQuickJoin: View {
    @EnvironmentObject var store: LauncherStore
    @State private var filter = "Favorites"
    @State private var query = ""
    private var games: [GameEntry] {
        let list: [GameEntry]
        if filter == "Favorites" { list = store.state.games.filter(\.favorite) }
        else { list = store.state.games.filter { $0.lastLaunched != nil }.sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) } }
        return query.isEmpty ? list : list.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 12) {
                UpdateNote(updates: store.updates)
                Text("Quick join").font(store.font(18,.bold))
                PlayingNow(watch: store.gameWatch)
                if let lastGame = store.lastPlayed {
                    NovaButton(title: "Join \(lastGame.name)",icon: "play.fill",primary: true) { store.launch(lastGame) }
                }
                if let last = store.state.lastServer {
                    NovaButton(title: "Rejoin last server",icon: "arrow.clockwise") {
                        store.joinServer(place: last.placeID,server: last.serverID,name: last.name)
                    }
                }
                Picker("Games", selection: $filter) {
                    Text("Favorites").tag("Favorites"); Text("Recent").tag("Recent")
                }.pickerStyle(.segmented)
                TextField("Search games", text: $query).textFieldStyle(.roundedBorder)
                if games.isEmpty {
                    Text("No games here yet. Add favorites in Nova’s Library.").font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                }
                ForEach(Array(games.prefix(10))) { game in
                    HStack {
                        Text(game.name).font(store.font(13,.medium)).lineLimit(1)
                        Spacer()
                        Button { store.toggleFavorite(game) } label: {
                            Image(systemName: game.favorite ? "star.fill" : "star")
                        }.buttonStyle(.plain).help("Toggle favorite")
                        NovaButton(title: "Play",icon: "play.fill") { store.launch(game) }
                    }
                }
            }.frame(maxWidth: .infinity,alignment: .leading).padding(13)
        }
    }
}

private func hudTime(_ seconds: TimeInterval) -> String {
    let n = max(0, Int(seconds))
    return String(format: "%d:%02d", n / 60, n % 60)
}

struct HUDShaders: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameShaderController
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label("Shaders", systemImage: "camera.filters").font(store.font(18,.bold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(GameShader.allCases) { shader in
                        let on = store.gameShader.shader == shader
                        Button { store.setGameShader { $0.shader = shader } } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                GameShaderPreview(shader: shader, height: 56)
                                Text(shader.rawValue).font(store.font(12,.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            }.padding(6).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color(hex: store.hud.accent) : .white.opacity(0.08), lineWidth: on ? 2 : 1))
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if store.gameShader.shader != .off { GameShaderStrength() }
                if !controller.message.isEmpty { Text(controller.message).font(store.font(12,.semibold)).foregroundStyle(Color(hex: store.hud.accent)) }
            }.padding(13)
        }
    }
}

struct HUDSkies: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameShaderController
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { Label("Skies", systemImage: "moon.stars").font(store.font(18,.bold)); UnderWorks() }
                SkyChoices(small: true)
                if store.liveSky, store.mods.sky != nil, !controller.message.isEmpty { Text(controller.message).font(store.font(12,.semibold)).foregroundStyle(Color(hex: store.hud.accent)) }
                HUDBuildCopy(done: "This sky is in your copy.")
            }.padding(13)
        }
    }
}

struct HUDCursors: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(get: { store.crosshair.enabled }, set: { on in store.setCrosshair { $0.enabled = on } })) { Label("Crosshair", systemImage: "scope").font(store.font(18,.bold)) }.tint(store.accent)
                CrosshairShapes()
                Divider()
                Toggle(isOn: store.modBinding(\.cursorEnabled)) { Label("Roblox cursor", systemImage: "cursorarrow").font(store.font(18,.bold)) }.tint(store.accent)
                CursorChoices()
                HUDBuildCopy(done: "This cursor is in your copy.")
            }.toggleStyle(.switch).padding(13)
        }
    }
}

/// Builds the copy without leaving the game. The new one starts the next time Roblox opens.
struct HUDBuildCopy: View {
    @EnvironmentObject var store: LauncherStore
    let done: String
    var body: some View {
        if store.mods.hasEnabledMods {
            if store.managedReady { Text(done).font(store.font(12)).foregroundStyle(.white.opacity(0.74)) }
            else {
                NovaButton(title: store.modBusy ? "Building…" : store.managedRecord == nil ? "Build modded copy" : "Build and open Roblox", icon: "shippingbox", primary: true) {
                    // The first time, the Mods page explains what a copy is.
                    if store.managedRecord == nil { store.gameOverlay.openSettings(.mods) } else { store.buildManagedRoblox(open: true) }
                }.disabled(store.modBusy)
                Text("This isn't in your copy yet. Roblox closes and opens again, so you leave your game.").font(store.font(12)).foregroundStyle(.white.opacity(0.74))
            }
            if store.modBuildFailed, let message = store.modBuildMessage { Text(message).font(store.font(12)).foregroundStyle(Color(hex: "#FFD078")) }
        }
    }
}

struct HUDSessionTools: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameOverlayController
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label("Session tools", systemImage: "timer").font(store.font(18,.bold))
                if let start = controller.sessionStarted {
                    Text("Roblox app open · \(hudTime(controller.now.timeIntervalSince(start)))")
                        .font(store.font(13)).foregroundStyle(store.accent)
                }
                Divider()
                Text("Countdown").font(store.font(14,.bold))
                if let end = controller.countdownEnd {
                    Text(hudTime(ceil(end.timeIntervalSince(controller.now)))).font(store.font(23,.bold)).monospacedDigit()
                    NovaButton(title: "Cancel timer") { controller.cancelCountdown() }
                } else {
                    if controller.countdownFinished { Text("Timer finished").foregroundStyle(store.accent) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 58))], alignment: .leading) {
                        ForEach([1, 5, 10, 25], id: \.self) { minutes in
                            NovaButton(title: "\(minutes)m") { controller.startCountdown(seconds: Double(minutes * 60)) }
                        }
                    }
                }
                Divider()
                Text("Stopwatch").font(store.font(14,.bold))
                Text(hudTime(controller.stopwatchElapsed)).font(store.font(23,.bold)).monospacedDigit()
                HStack {
                    NovaButton(title: controller.stopwatchStarted == nil ? "Start" : "Pause") { controller.toggleStopwatch() }
                    NovaButton(title: "Lap") { controller.lap() }.disabled(controller.stopwatchStarted == nil)
                    NovaButton(title: "Reset") { controller.resetStopwatch() }
                }
                ForEach(Array(controller.laps.enumerated()), id: \.offset) { index, lap in
                    Text("Lap \(controller.laps.count - index) · \(hudTime(lap))").font(store.font(12))
                }
                Divider()
                Text("Clips").font(store.font(14,.bold))
                HStack {
                    if store.extras.clips { NovaButton(title: "Save clip", icon: "square.and.arrow.down") { store.clips.save() } }
                    NovaButton(title: "Screenshot", icon: "camera") { store.clips.screenshot() }
                }
                Divider()
                Text("Music").font(store.font(14,.bold))
                MusicControls(music: store.music)
                Divider()
                Text("Party").font(store.font(14,.bold))
                PartyControls(party: store.party, alerts: store.chatAlerts)
                Divider()
                Text("HUD appearance").font(store.font(14,.bold))
                HUDCornerPicker()
                Toggle("Compact panel", isOn: store.hudBinding(\.compact)).tint(store.accent)
                NovaButton(title: "All HUD settings", icon: "slider.horizontal.3") { controller.openSettings() }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
        }
    }
}

struct HUDNotesEditor: View {
    @EnvironmentObject var store: LauncherStore
    @State private var draft = ""
    private var notes: [HUDNote] { store.state.hudNotes ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Local notes", systemImage: "note.text").font(store.font(18,.bold))
            Text("Keep a checklist or save game codes on this Mac.")
                .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            TextField("New note or task", text: $draft, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(1...3)
                .onSubmit { add() }
            NovaButton(title: "Add note", icon: "plus") { add() }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || notes.count >= 30)
            ForEach(notes) { note in
                HStack(alignment: .top) {
                    Button { toggle(note.id) } label: {
                        Image(systemName: note.done ? "checkmark.circle.fill" : "circle")
                    }.buttonStyle(.plain).help("Toggle completed")
                    Text(note.text).font(store.font(13)).strikethrough(note.done)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(note.text, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).help("Copy note")
                    Button { remove(note.id) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).help("Delete note")
                }
                Divider().opacity(0.3)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func add() {
        let text = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
        guard !text.isEmpty, notes.count < 30 else { return }
        store.state.hudNotes = notes + [HUDNote(text: text)]
        draft = ""
    }
    private func toggle(_ id: UUID) {
        var list = notes
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].done.toggle(); store.state.hudNotes = list
    }
    private func remove(_ id: UUID) { store.state.hudNotes = notes.filter { $0.id != id } }
}

struct HUDServerBookmarkRow: View {
    @EnvironmentObject var store: LauncherStore
    let server: ServerBookmark
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(server.name).font(store.font(13,.medium)).lineLimit(1)
                Text(String(server.serverID.prefix(8))).font(store.font(10)).foregroundStyle(.white.opacity(0.74))
            }
            Spacer()
            Button { store.toggleSavedServer(server) } label: {
                Image(systemName: store.isServerSaved(server) ? "star.fill" : "star")
            }.buttonStyle(.plain).help("Toggle saved server")
            NovaButton(title: "Join") { store.joinServer(place: server.placeID, server: server.serverID, name: server.name) }
        }
    }
}

private struct HUDMonitorStatus: View {
    @ObservedObject var controller: GameOverlayController
    var body: some View {
        Label(controller.visible ? "HUD visible on Roblox" : controller.watching ? "Watching for Roblox" : "HUD is off",
              systemImage: controller.visible ? "checkmark.circle.fill" : "eye")
            .font(.caption).foregroundStyle(.secondary)
    }
}

private struct HUDTabSettings: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("HUD tabs").font(store.font(15,.bold))
            HStack {
                NovaButton(title: "Minimal") { applyProfile([.quick, .tools], compact: true) }
                NovaButton(title: "Explorer") { applyProfile([.quick, .servers, .tools, .notes], compact: false) }
                NovaButton(title: "All tabs") { applyProfile(HUDTab.allCases, compact: false) }
            }
            Text("Show or reorder tabs. Quick is always available.").font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            ForEach(HUDTab.allCases) { tab in
                HStack {
                    Toggle(tab.title, isOn: Binding(
                        get: { store.hud.tabs.contains(tab) },
                        set: { enabled in
                            var tabs = store.hud.tabs
                            if enabled && !tabs.contains(tab) { tabs.append(tab) }
                            if !enabled && tab != .quick { tabs.removeAll { $0 == tab } }
                            store.hudBinding(\.enabledTabs).wrappedValue = tabs
                            if let start = store.hud.startTab, !tabs.contains(start) {
                                store.hudBinding(\.startTab).wrappedValue = .quick
                            }
                        }
                    )).disabled(tab == .quick)
                    Spacer()
                    if let index = store.hud.tabs.firstIndex(of: tab) {
                        Button { move(tab, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(index == 0).help("Move tab earlier")
                        Button { move(tab, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(index == store.hud.tabs.count - 1).help("Move tab later")
                    }
                }
            }
            Picker("Opening tab", selection: Binding(
                get: { store.hud.initialTab },
                set: { store.hudBinding(\.startTab).wrappedValue = $0 }
            )) {
                ForEach(store.hud.tabs.filter { $0 != .social }) { Text($0.rawValue).tag($0) }
            }
        }
    }
    private func applyProfile(_ tabs: [HUDTab], compact: Bool) {
        var hud = store.hud
        hud.enabledTabs = tabs; hud.startTab = .quick; hud.compact = compact
        store.state.gameHUD = hud
        store.gameOverlay.refresh()
    }
    private func move(_ tab: HUDTab, by offset: Int) {
        var tabs = store.hud.tabs
        guard let index = tabs.firstIndex(of: tab), tabs.indices.contains(index + offset) else { return }
        tabs.swapAt(index, index + offset)
        store.hudBinding(\.enabledTabs).wrappedValue = tabs
    }
}

struct HUDServerFinder: View {
    @EnvironmentObject var store: LauncherStore
    @State private var place = ""
    @State private var region: ServerRegion = .all
    @State private var results: [PublicServer] = []
    @State private var resultPlace = ""
    @State private var message = ""
    @State private var busy = false
    @State private var consent = false
    @State private var cursor: String?
    @State private var list = "Saved"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 10) {
                Picker("Server list", selection: $list) {
                    Text("Saved").tag("Saved"); Text("Recent").tag("Recent")
                }.pickerStyle(.segmented)
                let bookmarks = list == "Saved" ? (store.state.savedServers ?? []) : (store.state.serverHistory ?? [])
                if bookmarks.isEmpty {
                    Text(list == "Saved" ? "Star a server to save it here." : "Joined servers will appear here.")
                        .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                }
                ForEach(bookmarks) { server in HUDServerBookmarkRow(server: server) }
                Divider()
                TextField("Place ID or Roblox link",text: $place).textFieldStyle(.roundedBorder)
                Picker("Region",selection: $region) {
                    ForEach(ServerRegion.allCases) { Text($0.rawValue).tag($0) }
                }
                if region != .all && store.state.regionLookupConsent != true {
                    Text("Region lookup shares the place ID and location request with RoValra.")
                        .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                    NovaButton(title: "Enable lookup") { consent = true }
                }
                NovaButton(title: busy ? "Searching…" : "Find servers",icon: "magnifyingglass",primary: true) { search(more: false) }
                    .disabled(busy || RobloxLinks.placeID(place) == nil || (region != .all && store.state.regionLookupConsent != true))
                if !message.isEmpty { Text(message).font(store.font(11)).foregroundStyle(.white.opacity(0.7)) }
                ForEach(results) { server in
                    HStack {
                        VStack(alignment: .leading,spacing: 3) {
                            Text(server.location ?? "Public server").font(store.font(13,.semibold))
                            Text("\(server.playing)/\(server.maxPlayers) · \(server.id.prefix(8))")
                                .font(store.font(10)).foregroundStyle(.white.opacity(0.74))
                        }
                        Spacer()
                        let bookmark = ServerBookmark(placeID: resultPlace, serverID: server.id, name: "Place \(resultPlace)", date: Date())
                        Button { store.toggleSavedServer(bookmark) } label: {
                            Image(systemName: store.isServerSaved(bookmark) ? "star.fill" : "star")
                        }.buttonStyle(.plain).help("Save server")
                        NovaButton(title: "Join") { store.joinServer(place: resultPlace,server: server.id,name: "Place \(resultPlace)") }
                            .disabled(server.playing >= server.maxPlayers)
                    }
                    Divider().opacity(0.35)
                }
                if cursor != nil { NovaButton(title: "More servers") { search(more: true) }.disabled(busy) }
            }.padding(13)
        }
        .onAppear {
            if place.isEmpty { place = store.state.lastServer?.placeID ?? store.state.games.first?.placeID ?? "" }
        }
        .alert("Enable RoValra lookup?",isPresented: $consent) {
            Button("Cancel",role: .cancel) {}
            Button("Enable") { store.state.regionLookupConsent = true }
        } message: { Text("Searches send the place ID and requested location to apis.rovalra.com. You can disable lookup in Nova’s Servers page.") }
    }
    private func search(more: Bool) {
        guard let id = RobloxLinks.placeID(place), !busy else { return }
        let selection = region, next = more ? cursor : nil
        guard selection == .all || store.state.regionLookupConsent == true else { return }
        if more && (id != resultPlace || selection != .all) { return }
        busy = true; message = ""
        if !more { results = []; cursor = nil; resultPlace = id }
        Task {
            defer { busy = false }
            do {
                if selection == .all {
                    let page = try await ServerLookup.publicPage(place: id,cursor: next)
                    let existing = Set(results.map(\.id))
                    results += page.data.filter { ServerLookup.validServerID($0.id) && !existing.contains($0.id) }
                    cursor = page.nextPageCursor
                } else {
                    results = try await ServerLookup.regional(place: id,region: selection); cursor = nil
                }
                if results.isEmpty { message = "No servers found." }
            } catch { message = error.localizedDescription }
        }
    }
}

struct GameHUDStudio: View {
    @EnvironmentObject var store: LauncherStore
    @State private var studioExport = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 16) {
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Label("Game window overlay",systemImage: "rectangle.on.rectangle").font(store.font(21,.bold))
                        Text("Nova keeps watching for Roblox while Nova is open. The panel returns when you rejoin or reopen Roblox, even if you launch it outside Nova.")
                            .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                        Toggle("Show HUD whenever Roblox is open",isOn: store.hudBinding(\.enabled)).tint(store.accent)
                        HUDMonitorStatus(controller: store.gameOverlay)
                        HUDLayoutPreview()
                        NovaButton(title: "Show with running Roblox",icon: "rectangle.on.rectangle",primary: true) {
                            store.gameOverlay.arm()
                            store.notify("HUD will appear when Roblox is in front.")
                        }.disabled(!store.hud.enabled)
                    }
                }
                Panel {
                    VStack(alignment: .leading,spacing: 13) {
                        Label("HUD layout",systemImage: "slider.horizontal.3").font(store.font(18,.bold))
                        HUDCornerPicker()
                        Text("You can also drag the HUD by its top bar. Pick a corner to put it back.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        Picker("Navigation",selection: Binding(
                            get: { store.hud.layout ?? .tabs },
                            set: { store.hudBinding(\.layout).wrappedValue = $0 }
                        )) {
                            ForEach(HUDLayout.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        HUDTabSettings()
                        Toggle("Compact panel",isOn: store.hudBinding(\.compact)).tint(store.accent)
                        Toggle("Start expanded",isOn: store.hudBinding(\.initiallyExpanded)).tint(store.accent)
                        Toggle("Show the chat button next to the HUD",isOn: Binding(get: { store.hud.chatButton != false }, set: { store.hudBinding(\.chatButton).wrappedValue = $0 })).tint(store.accent)
                        if store.hud.chatSpot != nil {
                            NovaButton(title: "Put the chat back next to the HUD", icon: "arrow.uturn.backward") { store.hudBinding(\.chatSpot).wrappedValue = nil }
                        }
                        HexEditor(label: "HUD accent",value: store.hudBinding(\.accent))
                        HexEditor(label: "HUD background",value: store.hudBinding(\.background))
                        SettingSlider(label: "Background opacity",value: store.hudBinding(\.opacity),range: 0.35...1,format: { "\(Int($0 * 100))%" })
                        Toggle("Use Nova’s image or video background",isOn: store.hudBinding(\.useMedia)).tint(store.accent)
                        Text("Choose media in Appearance. The HUD uses Nova’s font from Theme Studio.")
                            .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                    }
                }
                Panel { HUDNotesEditor() }
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Label("Inside your own Roblox game",systemImage: "hammer").font(store.font(18,.bold))
                        Text("For real in-game UI, use Roblox Studio to add Nova’s editable HUD scripts to an experience you own. The overlay cannot rearrange Roblox’s built-in menus or another creator’s game UI.")
                            .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                        Picker("Studio lighting preset",selection: Binding(
                            get: { store.hud.studioLighting ?? .original },
                            set: { store.hudBinding(\.studioLighting).wrappedValue = $0 }
                        )) {
                            ForEach(StudioLightingPreset.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Text("The export includes an optional lighting script for your own experience.")
                            .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                        TextField("Death audio asset ID · optional",text: Binding(
                            get: { store.hud.studioDeathID ?? "" },
                            set: { store.hudBinding(\.studioDeathID).wrappedValue = $0 }
                        )).textFieldStyle(.roundedBorder)
                        TextField("Background image asset ID · optional",text: Binding(
                            get: { store.hud.studioImageID ?? "" },
                            set: { store.hudBinding(\.studioImageID).wrappedValue = $0 }
                        )).textFieldStyle(.roundedBorder)
                        Picker("Studio HUD font",selection: Binding(
                            get: { store.hud.studioFont ?? "Gotham" },
                            set: { store.hudBinding(\.studioFont).wrappedValue = $0 }
                        )) {
                            ForEach(["Gotham","GothamBold","Code","SourceSans","SourceSansBold","Nunito","Arcade"],id: \.self) {
                                Text($0).tag($0)
                            }
                        }
                        HStack {
                            NovaButton(title: "Export Studio scripts",icon: "square.and.arrow.up") { studioExport = true }
                            NovaButton(title: "Save Brick Clatter WAV",icon: "waveform") { store.saveBrickAudio() }
                        }
                        Text("To use Brick Clatter in your game, upload the WAV to Roblox and enter its permitted audio asset ID above.")
                            .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                        Text("Export includes layout, quick join, a server directory and optional death audio. Follow the included setup guide.")
                            .font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                    }
                }
            }.padding(28)
        }
        .alert("Export Studio scripts?",isPresented: $studioExport) {
            Button("Cancel",role: .cancel) {}
            Button("Choose folder") { store.exportStudioScripts() }
        } message: { Text("Choose a folder for a new Nova Studio Kit directory.") }
    }
}

struct HUDLayoutPreview: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [Color(hex: "#72BCEC"),Color(hex: "#A7DCE8")],startPoint: .top,endPoint: .bottom)
                VStack(spacing: 0) {
                    Spacer()
                    HStack(alignment: .bottom,spacing: 0) {
                        ForEach(0..<12) { i in
                            Rectangle().fill(i % 3 == 0 ? Color(hex: "#69AB72") : Color(hex: "#80BD79"))
                                .frame(height: CGFloat(24 + (i * 19 % 45)))
                        }
                    }
                    Rectangle().fill(Color(hex: "#619A62")).frame(height: 28)
                }
                VStack {
                    if store.hud.place.y < 0.5 { Spacer() }
                    HStack {
                        if store.hud.place.x >= 0.5 { Spacer() }
                        VStack(alignment: .leading,spacing: 6) {
                            Label("Nova HUD",systemImage: "sparkle").font(.system(size: 11,weight: .bold))
                                .foregroundStyle(Color(hex: store.hud.accent))
                            if store.hud.layout == .sidebar {
                                HStack(alignment: .top,spacing: 6) {
                                    VStack(spacing: 4) {
                                        previewTab("Quick", selected: true)
                                        previewTab("Servers", selected: false)
                                    }
                                    previewContent
                                }
                            } else {
                                HStack(spacing: 4) {
                                    previewTab("Quick", selected: true)
                                    previewTab("Servers", selected: false)
                                }
                                previewContent
                            }
                        }.padding(10).background(Color(hex: store.hud.background).opacity(store.hud.opacity),
                                                 in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.3)))
                        if store.hud.place.x < 0.5 { Spacer() }
                    }
                    if store.hud.place.y >= 0.5 { Spacer() }
                }.padding(12)
            }.frame(width: g.size.width,height: g.size.height).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }.frame(height: 170)
    }
    private func previewTab(_ title: String, selected: Bool) -> some View {
        Text(title).font(.system(size: 9,weight: .semibold))
            .padding(.horizontal,6).padding(.vertical,4)
            .background(selected ? Color(hex: store.hud.accent).opacity(0.4) : .white.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 4))
    }
    private var previewContent: some View {
        VStack(alignment: .leading,spacing: 4) {
            Capsule().fill(.white.opacity(0.6)).frame(width: 50,height: 4)
            Capsule().fill(Color(hex: store.hud.accent)).frame(width: 38,height: 7)
        }
    }
}

extension LauncherStore {
    func saveBrickAudio() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "BrickClatter.wav"
        panel.allowedContentTypes = [UTType(filenameExtension: "wav")!]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try BuiltInAssets.data("Sounds/BrickClatter.wav").write(to: url,options: .atomic); notify("WAV saved.") }
        catch { notify("Could not save audio.") }
    }
    func exportStudioScripts() {
        let prefs = hud
        for id in [prefs.studioDeathID, prefs.studioImageID].compactMap({ $0 }).filter({ !$0.isEmpty }) {
            guard RobloxLinks.validID(id) != nil else { notify("Use numeric Roblox asset IDs."); return }
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let parent = panel.url,
              let source = Bundle.main.resourceURL?.appendingPathComponent("StudioKit",isDirectory: true) else { return }
        do {
            let fm = FileManager.default
            var destination = parent.appendingPathComponent("Nova Studio Kit",isDirectory: true)
            if fm.fileExists(atPath: destination.path) {
                destination = parent.appendingPathComponent("Nova Studio Kit " + UUID().uuidString.prefix(8),isDirectory: true)
            }
            try fm.copyItem(at: source,to: destination)
            let script = destination.appendingPathComponent("NovaHUD.client.lua")
            var lua = try String(contentsOf: script,encoding: .utf8)
            func rgb(_ value: String) -> String {
                let n = UInt32((HexColor.normalize(value) ?? "#10121E").dropFirst(),radix: 16) ?? 0
                return "Color3.fromRGB(\((n >> 16) & 255), \((n >> 8) & 255), \(n & 255))"
            }
            let position = prefs.position.rawValue.replacingOccurrences(of: " ",with: "")
            let font = ["Gotham","GothamBold","Code","SourceSans","SourceSansBold","Nunito","Arcade"]
                .contains(prefs.studioFont ?? "") ? prefs.studioFont! : "Gotham"
            lua = lua.replacingOccurrences(of: "position = \"TopRight\"",with: "position = \"\(position)\"")
            lua = lua.replacingOccurrences(of: "accent = Color3.fromRGB(155, 123, 255)",with: "accent = \(rgb(prefs.accent))")
            lua = lua.replacingOccurrences(of: "background = Color3.fromRGB(23, 26, 43)",with: "background = \(rgb(prefs.background))")
            lua = lua.replacingOccurrences(of: "transparency = 0.12",with: "transparency = \(min(1,max(0,1-prefs.opacity)))")
            lua = lua.replacingOccurrences(of: "font = Enum.Font.Gotham",with: "font = Enum.Font.\(font)")
            lua = lua.replacingOccurrences(of: "compact = false",with: "compact = \(prefs.compact)")
            lua = lua.replacingOccurrences(of: "initiallyExpanded = false",with: "initiallyExpanded = \(prefs.initiallyExpanded)")
            if prefs.layout == .sidebar { lua = lua.replacingOccurrences(of: "layout = \"Tabs\"",with: "layout = \"Stacked\"") }
            for (field,id) in [("deathSoundId",prefs.studioDeathID),("backgroundImage",prefs.studioImageID)] {
                if let id, !id.isEmpty {
                    lua = lua.replacingOccurrences(of: "\(field) = \"\"",with: "\(field) = \"rbxassetid://\(id)\"")
                }
            }
            try lua.write(to: script,atomically: true,encoding: .utf8)
            let lighting = destination.appendingPathComponent("NovaLighting.server.lua")
            var lightingLua = try String(contentsOf: lighting,encoding: .utf8)
            lightingLua = lightingLua.replacingOccurrences(of: "local PRESET = \"Original\"",
                with: "local PRESET = \"\((prefs.studioLighting ?? .original).rawValue)\"")
            try lightingLua.write(to: lighting,atomically: true,encoding: .utf8)
            NSWorkspace.shared.open(destination)
            notify("Studio kit exported.")
        } catch { notify("Could not export Studio kit: " + error.localizedDescription) }
    }
}
