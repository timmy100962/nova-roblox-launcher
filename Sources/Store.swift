import AppKit
import SwiftUI
import CoreText
import UniformTypeIdentifiers

extension Color {
    init(hex: String) {
        let s = HexColor.normalize(hex) ?? "#10121E"
        let n = UInt32(s.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((n >> 16) & 255) / 255,
                  green: Double((n >> 8) & 255) / 255,
                  blue: Double(n & 255) / 255)
    }
    var hexString: String? {
        guard let rgb = NSColor(self).usingColorSpace(.deviceRGB) else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}

enum Section: String, CaseIterable, Identifiable {
    case home = "Home", social = "Social", library = "Library", circle = "AFK Circle", daily = "Daily Games", ai = "AI Guess", servers = "Servers", mods = "Roblox Mods", skies = "Skies", cursors = "Cursors", shaders = "Shaders", extras = "Extras", hud = "Game HUD", appearance = "Appearance", themes = "Theme Studio", cursor = "Cursor Lab", guide = "Guide", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .social: return "bubble.left.and.bubble.right"
        case .library: return "square.grid.2x2"
        case .ai: return "sparkles"
        case .daily: return "calendar"
        case .circle: return "arrow.trianglehead.clockwise"
        case .hud: return "rectangle.inset.filled"
        case .servers: return "network"
        case .appearance: return "rectangle.on.rectangle"
        case .guide: return "book"
        case .mods: return "shippingbox"
        case .skies: return "moon.stars"
        case .cursors: return "cursorarrow"
        case .shaders: return "camera.filters"
        case .extras: return "wand.and.stars"
        case .themes: return "paintpalette"
        case .cursor: return "cursorarrow.rays"
        case .settings: return "slider.horizontal.3"
        }
    }
    var subtitle: String {
        switch self {
        case .home: return "Your games and Nova friends"
        case .social: return "Connect with linked Nova accounts"
        case .library: return "Your personal collection"
        case .ai: return "Get help with your screen, or guess from clues"
        case .daily: return "Three offline challenges that refresh each day"
        case .circle: return "Circle walking for the focused Roblox window"
        case .hud: return "Customize the panel shown over Roblox"
        case .servers: return "Browse public servers and rejoin a saved instance"
        case .appearance: return "Arrange your workspace and preview backgrounds"
        case .guide: return "Get started and find customization resources"
        case .mods: return "Customize your Roblox client assets"
        case .skies: return "Change the sky in Roblox"
        case .cursors: return "Roblox's cursor and your crosshair"
        case .shaders: return "Change how your games look"
        case .extras: return "Stats, clips, looks for each game and more"
        case .themes: return "Shape the look of your workspace"
        case .cursor: return "Design your pointer and click effects"
        case .settings: return "Preferences and app information"
        }
    }
}

@MainActor
final class LauncherStore: ObservableObject {
    @Published var state = LauncherState() {
        didSet { scheduleSave() }
    }
    @Published var section: Section = .home
    @Published var socialFocusID: String?
    @Published var modBusy = false
    @Published var modBuildMessage: String?
    @Published var modBuildFailed = false
    @Published var managedRecord: ManagedRobloxRecord?
    @Published var showAdd = false
    @Published var editingGame: GameEntry?
    @Published var notice: String?
    @Published var focusSearch = false
    private var saveTask: DispatchWorkItem?
    /// The shader and crosshair from when you joined the game you're in.
    var lookBefore: GameLook?
    private var noticeTask: DispatchWorkItem?
    let directory: URL
    var stateFile: URL { directory.appendingPathComponent("state.json") }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        directory = base.appendingPathComponent("NovaLauncher", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("state.json")
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let data = try Data(contentsOf: file)
                state = try JSONDecoder().decode(LauncherState.self, from: data)
            } catch {
                let backup = directory.appendingPathComponent("state-unreadable-\(UUID().uuidString).json")
                try? FileManager.default.copyItem(at: file, to: backup)
                notice = "Settings could not be read. A backup was kept."
            }
        }
        _ = BuiltInAssets.registeredFonts
        managedRecord = RobloxModBuilder.record(directory)
        for (_, filename) in state.importedFonts {
            let url = directory.appendingPathComponent(filename)
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    lazy var gameWatch = GameWatch(store: self)
    lazy var gameOverlay = GameOverlayController(store: self)
    lazy var gameShaders = GameShaderController(store: self)
    lazy var crosshairs = CrosshairController(store: self)
    lazy var modDownloader = ModDownloader(store: self)
    lazy var chatAlerts = ChatAlerts(store: self)
    lazy var updates = UpdateCheck(store: self)
    lazy var openings = OpeningController(store: self)
    lazy var fakeVerify = FakeVerifyController(store: self)
    lazy var statsOverlay = StatsOverlayController(store: self)
    lazy var clips = ClipController(store: self)
    lazy var manyRobloxes = ManyRobloxes(store: self)
    lazy var zoom = ZoomController(store: self)
    lazy var music = MusicPlayer(store: self)
    lazy var discord = DiscordStatus(store: self)
    lazy var party = PartyController(store: self)
    var opening: OpeningStyle { state.opening ?? .warp }
    var gameShader: GameShaderPreferences { state.gameShader ?? GameShaderPreferences() }
    func setGameShader(_ change: (inout GameShaderPreferences) -> Void) {
        var look = gameShader; change(&look); state.gameShader = look
        gameShaders.refresh(askForPermission: true)
    }
    var robloxHome: RobloxHomePreferences { state.robloxHome ?? RobloxHomePreferences() }
    func setRobloxHome(_ change: (inout RobloxHomePreferences) -> Void) {
        var home = robloxHome; change(&home); state.robloxHome = home
        gameShaders.refresh(askForPermission: true)
    }
    lazy var circleWalk = CircleWalkController()
    lazy var screenHelper = ScreenHelperController(store: self)
    lazy var socialClient = SocialHomeClient()
    var circlePreferences: CircleWalkPreferences { state.circleWalk ?? CircleWalkPreferences() }
    func circleBinding<T>(_ key: WritableKeyPath<CircleWalkPreferences, T>) -> Binding<T> {
        Binding(get: { self.circlePreferences[keyPath: key] }, set: { value in
            var p = self.circlePreferences; p[keyPath: key] = value; self.state.circleWalk = p
        })
    }
    var hud: GameHUDPreferences { state.gameHUD ?? GameHUDPreferences() }
    /// The corner the HUD is in, or nil after it was dragged somewhere else.
    var hudCorner: Binding<HUDPosition?> {
        Binding(get: { self.hud.spot == nil ? self.hud.position : nil }, set: { corner in
            guard let corner else { return }
            var p = self.hud; p.position = corner; p.spot = nil; self.state.gameHUD = p
            self.gameOverlay.refresh()
        })
    }
    func hudBinding<T>(_ key: WritableKeyPath<GameHUDPreferences, T>) -> Binding<T> {
        Binding(get: { self.hud[keyPath: key] }, set: { value in
            var p = self.hud; p[keyPath: key] = value; self.state.gameHUD = p
            self.gameOverlay.refresh()
        })
    }
    var appearance: LauncherAppearance { state.appearance ?? LauncherAppearance() }
    var theme: LauncherTheme { state.theme }
    var accent: Color { Color(hex: theme.accent) }
    var secondary: Color { Color(hex: theme.secondary) }
    var background: Color { Color(hex: theme.background) }
    var surface: Color { Color(hex: theme.surface) }
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let scaled = size * CGFloat(state.theme.fontScale)
        if state.theme.fontName == "System" { return .system(size: scaled, weight: weight) }
        return .custom(state.theme.fontName, size: scaled)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: task)
    }
    func saveNow() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state).write(to: stateFile, options: .atomic)
        } catch { notify("Could not save settings: \(error.localizedDescription)") }
    }
    func notify(_ message: String) {
        noticeTask?.cancel()
        notice = message
        let task = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: task)
    }
    func sound() {
        guard theme.sounds, let s = NSSound(named: NSSound.Name("Tink")) else { return }
        s.volume = Float(min(1, max(0, theme.volume)))
        s.stop(); s.play()
    }
    func navigate(_ destination: Section) {
        section = destination
        sound()
    }
    func toggleFavorite(_ game: GameEntry) {
        guard let i = state.games.firstIndex(where: { $0.id == game.id }) else { return }
        state.games[i].favorite.toggle(); sound()
    }
    func deleteGame(_ game: GameEntry) {
        state.games.removeAll { $0.id == game.id }
        notify("Game removed from your library.")
    }
    func saveGame(id: UUID?, name: String, placeID: String, privateLink: String?) -> Bool {
        guard let valid = RobloxLinks.validID(placeID) else { notify("Invalid place ID."); return false }
        if state.games.contains(where: { $0.placeID == valid && $0.id != id }) {
            notify("This place is already in your library."); return false
        }
        if let privateLink, RobloxLinks.privateURL(privateLink) == nil {
            notify("Use a valid Roblox private-server link."); return false
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id, let i = state.games.firstIndex(where: { $0.id == id }) {
            state.games[i].name = title.isEmpty ? "Place \(valid)" : String(title.prefix(70))
            state.games[i].placeID = valid
            state.games[i].privateLink = privateLink
            state.games[i].seen = nil // It's yours now.
        } else {
            state.games.insert(GameEntry(name: title.isEmpty ? "Place \(valid)" : String(title.prefix(70)),
                                         placeID: valid, privateLink: privateLink, favorite: true), at: 0)
        }
        sound(); notify("Game saved."); return true
    }
    func launch(_ game: GameEntry) {
        guard RobloxLinks.validID(game.placeID) != nil else { notify("Invalid place ID."); return }
        let workspace = NSWorkspace.shared
        let target: URL
        if game.privateLink != nil {
            guard let link = game.privateLink.flatMap(RobloxLinks.privateURL) else {
                notify("Invalid private-server link."); return
            }
            target = link
        } else {
            let deep = game.launchURL
            target = workspace.urlForApplication(toOpen: deep) == nil ? game.webLaunchURL : deep
        }
        guard openRoblox(target) else { return }
        if let i = state.games.firstIndex(where: { $0.id == game.id }) { state.games[i].lastLaunched = Date() }
        sound(); notify("Opening \(game.name)…")
    }
    func openPage(_ game: GameEntry) { NSWorkspace.shared.open(game.pageURL) }
    func apply(_ preset: LauncherTheme) {
        state.theme = preset; sound(); notify("\(preset.name) applied.")
    }
    func savePreset(name: String) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
        guard !title.isEmpty else { return }
        var copy = theme; copy.id = UUID(); copy.name = title
        state.presets.append(copy); notify("Preset saved.")
    }
    func deletePreset(_ id: UUID) {
        state.presets.removeAll { $0.id == id }; notify("Preset removed.")
    }
    func resetTheme() { state.theme = .violet; notify("Default theme restored.") }
    private func pickFile(types: [UTType]) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types; panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
    func importImage(cursor: Bool) {
        guard let url = pickFile(types: cursor ? [.png] : [.png, .jpeg, .heic]) else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let limit = cursor ? 2_000_000 : 8_000_000
            guard size > 0, size <= limit else { notify("Image is too large for this setting."); return }
            let data = try Data(contentsOf: url)
            guard NSImage(data: data) != nil else { notify("This image could not be opened."); return }
            if cursor {
                state.theme.cursorImage = data
                state.theme.cursorStyle = .custom
                state.theme.cursorEnabled = true
            } else { state.theme.backgroundImage = data }
            notify(cursor ? "Cursor image imported." : "Background imported.")
        } catch { notify("Could not import image.") }
    }
    /// What you can pick a font from. Font sites give you a zip.
    static let fontTypes = (ModFiles.fonts.sorted() + ModFiles.archives.sorted()).compactMap { UTType(filenameExtension: $0) }
    /// The fonts you added, then the ones that come with Nova.
    var fonts: [NovaPreset] {
        state.importedFonts.sorted { $0.key < $1.key }.map { font in
            let tip = FontTip.all.first { $0.font == font.key }
            return NovaPreset(id: "added-" + font.key, name: tip?.name ?? NSFont(name: font.key, size: 12)?.displayName ?? font.key, detail: tip == nil ? "Added by you" : "From DaFont, for personal use", file: font.value, icon: "textformat", added: font.key)
        } + BuiltInAssets.fonts
    }
    /// Keeps a TTF, an OTF or the zip it came in, so it stays in the galleries.
    func addFont(_ url: URL) throws -> NovaPreset {
        let fm = FileManager.default, temp = fm.temporaryDirectory.appendingPathComponent("NovaFont-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        var file = url
        if ModFiles.isArchive(url.lastPathComponent) {
            try ModFiles.unpack(url, to: temp)
            guard let inside = ModFiles.font(in: temp) else { throw RobloxModError.message("There is no TTF or OTF font in this file.") }
            file = inside
        }
        guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= 12_000_000 else { throw RobloxModError.message("This font is too large.") }
        let data = try Data(contentsOf: file)
        guard let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData),
              let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String else { throw RobloxModError.message("This font could not be read. It may be damaged.") }
        if state.importedFonts[name] == nil {
            let filename = "\(UUID().uuidString).\(file.pathExtension.lowercased())", kept = directory.appendingPathComponent(filename)
            try data.write(to: kept, options: .atomic)
            CTFontManagerRegisterFontsForURL(kept as CFURL, .process, nil) // This fails when the Mac already has the font, which is fine.
            guard NSFont(name: name, size: 14) != nil else { try? fm.removeItem(at: kept); throw RobloxModError.message("This font could not be read. It may be damaged.") }
            state.importedFonts[name] = filename
        }
        return fonts.first { $0.added == name }!
    }
    func importFont() {
        guard let url = pickFile(types: Self.fontTypes) else { return }
        do { let font = try addFont(url); state.theme.fontName = font.font; notify("\(font.name) added and used in Nova.") }
        catch { notify(error.localizedDescription) }
    }
    func exportTheme(_ preset: LauncherTheme? = nil) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\((preset ?? theme).name.replacingOccurrences(of: "/", with: "-")).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(preset ?? theme).write(to: url, options: .atomic)
            notify("Theme exported.")
        } catch { notify("Could not export theme.") }
    }
    func importTheme() {
        guard let url = pickFile(types: [.json]) else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size < 16_000_000 else { notify("Theme file is too large."); return }
            var t = try JSONDecoder().decode(LauncherTheme.self, from: Data(contentsOf: url))
            guard [t.accent, t.secondary, t.background, t.surface].allSatisfy({ HexColor.normalize($0) != nil }),
                  (t.backgroundImage?.count ?? 0) <= 8_000_000, (t.cursorImage?.count ?? 0) <= 2_000_000,
                  (t.backgroundImage == nil || NSImage(data: t.backgroundImage!) != nil),
                  (t.cursorImage == nil || NSImage(data: t.cursorImage!) != nil) else {
                notify("Invalid theme file."); return
            }
            t.id = UUID(); t.name = String(t.name.prefix(48))
            t.cursorSize = min(64, max(16, t.cursorSize))
            t.hotspotX = min(1, max(0, t.hotspotX)); t.hotspotY = min(1, max(0, t.hotspotY))
            t.glow = min(1, max(0, t.glow)); t.particles = min(80, max(0, t.particles))
            t.fontScale = min(1.35, max(0.85, t.fontScale)); t.volume = min(1, max(0, t.volume))
            if t.fontName != "System" && NSFont(name: t.fontName, size: 14) == nil { t.fontName = "System" }
            state.presets.append(t); state.theme = t; notify("Theme imported.")
        } catch { notify("Could not read this theme file.") }
    }
}
