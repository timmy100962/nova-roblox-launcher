import Foundation
import CoreGraphics

enum ShaderMode: String, Codable, CaseIterable, Identifiable {
    case off = "Off", aurora = "Aurora", retro = "Retro scanlines", prism = "Prism", grid = "Signal grid"
    case nebula = "Nebula", liquid = "Liquid glass", holo = "Hologram", sunset = "Sunset"
    case pixel = "Pixel mosaic", waves = "Interference", frost = "Frost", tunnel = "Pulse rings"
    case silk = "Silk folds", lattice = "Hex lattice", caustic = "Water caustics"
    case vapor = "Vapor bands", ember = "Embers", terminal = "Terminal rain"
    var id: String { rawValue }
    var index: Float {
        switch self {
        case .off: return 0
        case .aurora: return 1
        case .retro: return 2
        case .prism: return 3
        case .grid: return 4
        case .nebula: return 5
        case .liquid: return 6
        case .holo: return 7
        case .sunset: return 8
        case .pixel: return 9
        case .waves: return 10
        case .frost: return 11
        case .tunnel: return 12
        case .silk: return 13
        case .lattice: return 14
        case .caustic: return 15
        case .vapor: return 16
        case .ember: return 17
        case .terminal: return 18
        }
    }
}

enum CursorStyle: String, Codable, CaseIterable, Identifiable {
    case arrow = "Arrow", crosshair = "Crosshair", diamond = "Diamond", custom = "Custom PNG"
    var id: String { rawValue }
}

struct LauncherTheme: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = "Nova Violet"
    var accent = "#9B7BFF"
    var secondary = "#41DDE8"
    var background = "#10121E"
    var surface = "#1B1E30"
    var backgroundImage: Data? = nil
    var cursorImage: Data? = nil
    var cursorStyle: CursorStyle = .arrow
    var cursorEnabled = true
    var cursorSize = 30.0
    var hotspotX = 0.08
    var hotspotY = 0.08
    var cursorTrail = true
    var rainbowCursor = false
    var clickRipples = true
    var glow = 0.65
    var particles = 28.0
    var shader: ShaderMode? = .aurora
    var animated = true
    var lowPower = false
    var fontName = "System"
    var fontScale = 1.0
    var sounds = false
    var volume = 0.35
    var intro = false

    static let violet = LauncherTheme()
    static let builtIns: [LauncherTheme] = {
        var teal = LauncherTheme()
        teal.name = "Aqua Circuit"; teal.accent = "#28E1C0"; teal.secondary = "#58A8FF"
        teal.background = "#0B1920"; teal.surface = "#162B35"
        var ember = LauncherTheme()
        ember.name = "Solar Ember"; ember.accent = "#FF8A48"; ember.secondary = "#FFD36A"
        ember.background = "#201414"; ember.surface = "#302024"
        var ice = LauncherTheme()
        ice.name = "Arctic Signal"; ice.accent = "#80B9FF"; ice.secondary = "#C7E6FF"
        ice.background = "#101928"; ice.surface = "#1A2B40"
        return [.violet, teal, ember, ice]
    }()
}

struct GameEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var placeID: String
    var privateLink: String? = nil
    var favorite = false
    /// When you played it last, from Nova or straight from Roblox.
    var lastLaunched: Date? = nil
    /// Nova added it by itself, because you played it.
    var seen: Bool? = nil
    var pageURL: URL { URL(string: "https://www.roblox.com/games/\(placeID)")! }
    var launchURL: URL {
        if let privateLink, let url = RobloxLinks.privateURL(privateLink) { return url }
        return URL(string: "roblox://placeId=\(placeID)")!
    }
    var webLaunchURL: URL { URL(string: "https://www.roblox.com/games/start?placeId=\(placeID)")! }
    static let starters: [GameEntry] = [
        GameEntry(name: "Adopt Me!", placeID: "920587237", favorite: true),
        GameEntry(name: "Blox Fruits", placeID: "2753915549", favorite: true),
        GameEntry(name: "Brookhaven RP", placeID: "4924922222", favorite: true)
    ]
}

enum RobloxLinks {
    static func validID(_ value: String) -> String? {
        let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...19).contains(s.count), s.allSatisfy({ $0.isASCII && $0.isNumber }),
              let n = UInt64(s), n > 0 else { return nil }
        return String(n)
    }
    static func serverURL(place: String, server: String) -> URL? {
        guard let id = validID(place), server.count == 36, UUID(uuidString: server) != nil else { return nil }
        return URL(string: "roblox://experiences/start?placeId=\(id)&gameInstanceId=\(server)")
    }
    enum Receiver: Equatable { case running(URL), modded(URL), system, busy }
    /// Who gets a game link. An open Roblox takes roblox:// links itself: it leaves its game and joins the new one.
    static func receiver(link: URL, running: URL?, modded: URL?) -> Receiver {
        if let running, link.scheme == "roblox" { return .running(running) }
        guard let modded else { return .system }
        return running == nil ? .modded(modded) : .busy
    }
    static func allowedComponents(_ raw: String) -> URLComponents? {
        guard raw.count < 4096, let c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https",
              ["roblox.com", "www.roblox.com"].contains(c.host?.lowercased() ?? ""),
              c.user == nil, c.password == nil, c.port == nil else { return nil }
        return c
    }
    static func placeID(_ raw: String) -> String? {
        if let id = validID(raw) { return id }
        guard let c = allowedComponents(raw) else { return nil }
        let parts = c.path.split(separator: "/").map(String.init)
        guard parts.first?.lowercased() == "games", parts.count >= 2 else { return nil }
        if parts[1].lowercased() == "start" {
            return c.queryItems?.first(where: { $0.name.lowercased() == "placeid" })?.value.flatMap(validID)
        }
        return validID(parts[1])
    }
    static func privateURL(_ raw: String) -> URL? {
        guard let c = allowedComponents(raw) else { return nil }
        let path = c.path.lowercased()
        let items = c.queryItems ?? []
        func value(_ key: String) -> String? {
            items.first { $0.name.lowercased() == key }?.value
        }
        let share = path == "/share" && value("type")?.lowercased() == "server" && !(value("code") ?? "").isEmpty
        let game = placeID(raw) != nil && (!(value("privateserverlinkcode") ?? "").isEmpty || !(value("linkcode") ?? "").isEmpty)
        guard share || game else { return nil }
        return c.url
    }
}

enum HexColor {
    static func normalize(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return "#" + digits.uppercased()
    }
}

enum RobloxLoadingStyle: String, Codable, CaseIterable, Identifiable {
    case original = "Original", solid = "Solid color", gradient = "Gradient", image = "Image"
    var id: String { rawValue }
}
struct RobloxModProfile: Codable, Equatable {
    var fontEnabled = false
    var fontData: Data? = nil
    var fontExtension = "ttf"
    var fontLabel = ""
    var cursorEnabled = false
    var cursorColor = "#9B7BFF"
    var cursorData: Data? = nil
    var cursorPresetName: String? = nil
    /// Whether the cursor clicks with its tip or its middle. Nil lets Nova tell from the picture.
    var cursorTip: Bool? = nil
    var soundEnabled = false
    var soundData: Data? = nil
    var soundLabel = ""
    var soundTarget: String? = nil
    var loadingStyle: RobloxLoadingStyle? = nil
    var loadingColor: String? = nil
    var loadingAccent: String? = nil
    var loadingImage: Data? = nil
    var packIDs: [String] = []
    var sky: String? = nil
    var fpsMode: Bool? = nil
    var shiftLock: Crosshair? = nil
    /// The copy may open more than once.
    var many: Bool? = nil
    var plainTextures: Bool? = nil
    var emoji: EmojiStyle? = nil
    var sounds: [String: ModSound]? = nil // By SoundSpot.
    var hasEnabledMods: Bool {
        fontEnabled || cursorEnabled || soundEnabled || !packIDs.isEmpty || (loadingStyle != nil && loadingStyle != .original)
            || sky != nil || fpsMode == true || shiftLock != nil || many == true || plainTextures == true || emoji != nil || sounds?.isEmpty == false
    }
}
struct ModSound: Codable, Equatable {
    var name: String, data: Data
    /// OGG, or MP3 with or without a title in front.
    static func fits(_ d: Data) -> Bool {
        let b = [UInt8](d.prefix(4)); guard b.count == 4, d.count <= 2_000_000 else { return false }
        return d.starts(with: Data("OggS".utf8)) || d.starts(with: Data("ID3".utf8)) || (b[0] == 0xFF && b[1] & 0xE0 == 0xE0 && b[1] & 0x06 != 0)
    }
}
/// The sounds your character makes. They are files inside Roblox.
enum SoundSpot: String, CaseIterable, Identifiable {
    case jump = "action_jump.mp3", land = "action_jump_land.mp3", walk = "action_footsteps_plastic.mp3", swim = "action_swim.mp3", splash = "impact_water.mp3", fall = "action_falling.ogg", up = "action_get_up.mp3"
    var id: String { rawValue }
    var name: String { switch self { case .jump: return "Jump"; case .land: return "Land"; case .walk: return "Walk"; case .swim: return "Swim"; case .splash: return "Fall in water"; case .fall: return "Fall"; case .up: return "Get up" } }
}
/// Other colors for Roblox's emojis.
enum EmojiStyle: String, Codable, CaseIterable, Identifiable {
    case gray = "Black and white", gold = "Gold", ice = "Ice", pastel = "Pastel", neon = "Neon"
    var id: String { rawValue }
    func color(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let light = r * 0.3 + g * 0.59 + b * 0.11
        func strong(_ x: Double) -> Double { min(1, max(0, light + (x - light) * 1.9)) }
        switch self {
        case .gray: return (light, light, light)
        case .gold: return (min(1, 0.22 + light), 0.1 + light * 0.78, light * 0.38)
        case .ice: return (light * 0.72, 0.1 + light * 0.84, min(1, 0.3 + light * 0.8))
        case .pastel: return (r * 0.5 + 0.5, g * 0.5 + 0.5, b * 0.5 + 0.5)
        case .neon: return (strong(r), strong(g), strong(b))
        }
    }
}

enum CrosshairShape: String, Codable, CaseIterable, Identifiable {
    case cross = "Cross", gap = "Gap cross", gapDot = "Cross and dot", dot = "Dot", circle = "Circle", circleDot = "Circle and dot", scope = "Scope", tee = "T shape"
    case ex = "X shape", chevron = "Arrow tip", square = "Square", corners = "Corners", diamond = "Diamond", triangle = "Triangle", star = "Star", heart = "Heart"
    var id: String { rawValue }
}
struct Crosshair: Codable, Equatable {
    var shape: CrosshairShape = .gapDot
    var color = "#FFFFFF"
    var size: Double = 26, thickness: Double = 2
    var outline = true
}
/// The crosshair Nova draws over the middle of a game. `nudge` moves it up, in points.
struct CrosshairPreferences: Codable, Equatable {
    var enabled = false
    var look = Crosshair()
    var nudge: Double = 0
}

/// The animation over Roblox when it opens. The names are the ones in Resources/Opening/opening.js.
enum OpeningStyle: String, Codable, CaseIterable, Identifiable {
    case off = "Off", warp = "Warp", portal = "Portal", blocks = "Blocks", neon = "Neon"
    var id: String { rawValue }
}
/// The newest message you read in a chat.
struct ChatMark: Codable, Equatable { var id: String; var at: String? = nil }

struct FlagPreferences: Codable {
    var texture = -1
    var msaa = 0
}

enum LauncherLayout: String, Codable, CaseIterable, Identifiable {
    case sidebar = "Sidebar", top = "Top navigation", rail = "Icon rail"
    var id: String { rawValue }
}
enum CollectionLayout: String, Codable, CaseIterable, Identifiable {
    case cards = "Cards", list = "List"
    var id: String { rawValue }
}
enum BackgroundKind: String, Codable, CaseIterable, Identifiable {
    case theme = "Theme", solid = "Solid color", gradient = "Gradient", image = "Image", video = "Video"
    var id: String { rawValue }
}
struct LauncherAppearance: Codable, Equatable {
    var navigation: LauncherLayout = .sidebar
    var collection: CollectionLayout = .cards
    var compact = false
    var backgroundKind: BackgroundKind = .theme
    var color = "#10121E"
    var secondColor = "#34245A"
    var dim = 0.25
    var mediaFile: String? = nil
}
struct ServerBookmark: Codable, Equatable, Identifiable {
    var id: String { placeID + ":" + serverID }
    var placeID: String
    var serverID: String
    var name: String
    var date: Date
}
enum HUDPosition: String, Codable, CaseIterable, Identifiable {
    case topRight = "Top right", topLeft = "Top left", bottomRight = "Bottom right", bottomLeft = "Bottom left"
    var id: String { rawValue }
    var spot: HUDSpot {
        HUDSpot(x: self == .topRight || self == .bottomRight ? 1 : 0, y: self == .topRight || self == .topLeft ? 1 : 0)
    }
}
/// Where the HUD sits in the free space of the Roblox window: 0,0 is the bottom left and 1,1 the top right.
struct HUDSpot: Codable, Equatable {
    var x: Double, y: Double
    init(x: Double, y: Double) { self.x = x; self.y = y }
    init(origin: CGPoint, in bounds: CGRect, _ size: CGSize) {
        let room = Self.room(bounds, size)
        x = room.width > 0 ? min(1, max(0, (origin.x - room.minX) / room.width)) : 0
        y = room.height > 0 ? min(1, max(0, (origin.y - room.minY) / room.height)) : 0
    }
    func origin(in bounds: CGRect, _ size: CGSize) -> CGPoint {
        let room = Self.room(bounds, size)
        return CGPoint(x: room.minX + x * room.width, y: room.minY + y * room.height)
    }
    private static func room(_ bounds: CGRect, _ size: CGSize) -> CGRect {
        CGRect(x: bounds.minX + 12, y: bounds.minY + 12, width: max(0, bounds.width - size.width - 24), height: max(0, bounds.height - size.height - 48))
    }
}
enum StudioLightingPreset: String, Codable, CaseIterable, Identifiable {
    case original = "Original", aurora = "Aurora", neon = "Neon", retro = "Retro",
         sunset = "Sunset", arctic = "Arctic", dream = "Dream", noir = "Noir", vibrant = "Vibrant"
    var id: String { rawValue }
}
enum HUDLayout: String, Codable, CaseIterable, Identifiable {
    case tabs = "Top tabs", sidebar = "Side menu"
    var id: String { rawValue }
}
enum HUDTab: String, Codable, CaseIterable, Identifiable {
    case quick = "Quick", servers = "Servers", ai = "AI", afk = "AFK", shaders = "Shaders", skies = "Skies", cursors = "Cursors", tools = "Tools", notes = "Notes", social = "Social"
    var id: String { rawValue }
    /// Chat is a button that opens the chat next to the HUD. It keeps its old name in saved settings.
    var title: String { self == .social ? "Chat" : rawValue }
    var icon: String {
        switch self {
        case .quick: return "bolt.fill"
        case .servers: return "network"
        case .ai: return "sparkles"
        case .afk: return "arrow.trianglehead.clockwise"
        case .shaders: return "camera.filters"
        case .skies: return "moon.stars"
        case .cursors: return "cursorarrow"
        case .tools: return "timer"
        case .notes: return "note.text"
        case .social: return "bubble.left.and.bubble.right"
        }
    }
}
struct HUDNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var done = false
}
struct GameHUDPreferences: Codable, Equatable {
    var enabled = true
    var position: HUDPosition = .topRight
    var spot: HUDSpot? = nil
    var place: HUDSpot { spot ?? position.spot }
    var chatButton: Bool? = nil // Nil is on.
    var chatSpot: HUDSpot? = nil // Nil is next to the HUD.
    var layout: HUDLayout? = nil
    var compact = false
    var initiallyExpanded = false
    var accent = "#9B7BFF"
    var background = "#171A2B"
    var opacity = 0.92
    var useMedia = false
    var studioDeathID: String? = nil
    var studioImageID: String? = nil
    var studioFont: String? = nil
    var studioLighting: StudioLightingPreset? = nil
    var enabledTabs: [HUDTab]? = nil
    var startTab: HUDTab? = nil
    var tabs: [HUDTab] {
        let chosen = enabledTabs ?? HUDTab.allCases
        var seen = Set<HUDTab>()
        let unique = chosen.filter { seen.insert($0).inserted }
        return unique.contains(.quick) ? unique : [.quick] + unique
    }
    var initialTab: HUDTab { startTab.flatMap { tabs.contains($0) && $0 != .social ? $0 : nil } ?? .quick }
}
enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case apple = "Apple On-Device", openAI = "OpenAI", claude = "Claude"
    var id: String { rawValue }
    var defaultModel: String {
        switch self {
        case .apple: return "On-device"
        case .openAI: return "gpt-6.1-terra"
        case .claude: return "claude-haiku-5-5"
        }
    }
}
struct AIGuessPreferences: Codable {
    var provider: AIProvider = .apple
    var openAIModel = AIProvider.openAI.defaultModel
    var claudeModel = AIProvider.claude.defaultModel
    var dailyLimit: Int? = nil
    var localLimit: Int { min(100, max(1, dailyLimit ?? 25)) }
    var model: String {
        switch provider {
        case .apple: return AIProvider.apple.defaultModel
        case .openAI: return openAIModel
        case .claude: return claudeModel
        }
    }
}
struct LocalAIUsage: Codable {
    var day: Date
    var requests: Int
    func count(on date: Date, calendar: Calendar = .current) -> Int {
        calendar.isDate(day, inSameDayAs: date) ? max(0, requests) : 0
    }
}
struct DailyChallengeProgress: Codable {
    var day: Date
    var completed: [Int] = []
    var streak: Int = 0
    var lastCompletedDay: Date? = nil

    func forDay(_ date: Date, calendar: Calendar = .current) -> Self {
        if calendar.isDate(day, inSameDayAs: date) { return self }
        var next = self
        next.day = date
        next.completed = []
        if let lastCompletedDay, let yesterday = calendar.date(byAdding: .day, value: -1, to: date),
           !calendar.isDate(lastCompletedDay, inSameDayAs: yesterday) &&
           !calendar.isDate(lastCompletedDay, inSameDayAs: date) {
            next.streak = 0
        }
        return next
    }
    mutating func finish(_ index: Int, on date: Date, calendar: Calendar = .current) {
        self = forDay(date, calendar: calendar)
        guard (0..<3).contains(index), !completed.contains(index) else { return }
        completed.append(index)
        if completed.count == 3 {
            let yesterday = calendar.date(byAdding: .day, value: -1, to: date)
            let continued = lastCompletedDay.flatMap { last in yesterday.map { calendar.isDate(last, inSameDayAs: $0) } } ?? false
            streak = continued ? streak + 1 : 1
            lastCompletedDay = date
        }
    }
}
enum CircleWalkSpeed: String, Codable, CaseIterable, Identifiable {
    case slow = "Slow", normal = "Normal", fast = "Fast"
    var id: String { rawValue }
    var stepDuration: Double {
        switch self {
        case .slow: return 0.55
        case .normal: return 0.35
        case .fast: return 0.22
        }
    }
}
struct CircleWalkPreferences: Codable {
    var speed: CircleWalkSpeed = .normal
    var minutes: Int = 3 // 0 walks until it's turned off.
    var duration: TimeInterval { minutes == 0 ? .infinity : Double([1, 3, 5, 10, 15].contains(minutes) ? minutes : 3) * 60 }
    /// The time left, or the time walked so far when there is no end.
    func clock(at elapsed: TimeInterval) -> String {
        let seconds = Int(minutes == 0 ? elapsed : max(0, (duration - elapsed).rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
enum CircleWalkPath {
    // Standard macOS ANSI key codes for W, A, S and D.
    static let steps: [[UInt16]] = [[13], [13, 2], [2], [1, 2], [1], [1, 0], [0], [13, 0]]
    static func keys(elapsed: TimeInterval, stepDuration: TimeInterval) -> Set<UInt16> {
        guard elapsed.isFinite, stepDuration.isFinite, elapsed >= 0, stepDuration > 0,
              elapsed / stepDuration < Double(Int.max) else { return [] }
        return Set(steps[Int(elapsed / stepDuration) % steps.count])
    }
    static func changes(from old: Set<UInt16>, to new: Set<UInt16>) -> (up: [UInt16], down: [UInt16]) {
        (old.subtracting(new).sorted(), new.subtracting(old).sorted())
    }
}
enum GameShader: String, Codable, CaseIterable, Identifiable {
    case off = "Off", shadows = "Deep Shadows", glass = "Everything Glass", cinematic = "Cinematic"
    case golden = "Golden Hour", moonlight = "Moonlight", vivid = "Vivid"
    var id: String { rawValue }
    var index: Float { Float(Self.allCases.firstIndex(of: self)!) }
    var detail: String {
        switch self {
        case .off: return "Roblox as it is"
        case .shadows: return "Dark corners and edges"
        case .glass: return "Smooth and polished with bright edges"
        case .cinematic: return "Movie colors and contrast"
        case .golden: return "Warm sunset glow"
        case .moonlight: return "Cool, dark night"
        case .vivid: return "Sharper with stronger colors"
        }
    }
}
struct GameShaderPreferences: Codable, Equatable {
    var shader: GameShader = .off
    var strength: Double = 1
}
/// What Nova puts behind the games and friends in the Roblox app.
struct RobloxHomePreferences: Codable, Equatable {
    var style: RobloxLoadingStyle = .original
    var color = "#10121E", second = "#34245A"
    var image: Data? = nil
}
/// The pretend blue check next to your name.
struct FakeVerifyPreferences: Codable, Equatable {
    var on = false, name = ""
    /// What covers your name, and what covers your real Robux.
    var shownName: String? = nil, robux: String? = nil, shownRobux: String? = nil
    var swaps: [[String]] { [[name, shownName ?? ""], [robux ?? "", shownRobux ?? ""]].filter { $0[0].filter { $0.isLetter || $0.isNumber }.count >= 3 && !$0[1].isEmpty } }
}
/// A shader and crosshair that belong to one game.
struct GameLook: Codable, Equatable { var name: String, shader: GameShaderPreferences, crosshair: CrosshairPreferences? }
struct ExtrasPreferences: Codable, Equatable {
    var stats = false, fps = false, clicks = false, keys = false, clips = false, place = false, quiet = false
    var corner: HUDPosition = .topLeft
    var looks: [String: GameLook] = [:]
    var zoom: Double? = nil, season: Season? = nil, music: [String]? = nil, volume: Double? = nil
    var discord: Bool? = nil, discordApp: String? = nil, partyRoom: String? = nil, partyTell: Bool? = nil
    /// What you had before a game's own look came on.
    var normal: GameLook? = nil
}
struct LauncherState: Codable {
    var extras: ExtrasPreferences? = nil
    /// Seconds played, by the game's first place.
    var playTime: [String: Double]? = nil
    var opening: OpeningStyle? = nil // Nil is Warp.
    var fakeVerify: FakeVerifyPreferences? = nil
    var chatMarks: [String: ChatMark]? = nil
    var chatAlerts: Bool? = nil // Nil is on.
    /// People in Nova Chat see which public server you're in and can join you. Nil is on. `shareTold` is whether Nova said so.
    var shareGame: Bool? = nil, shareTold: Bool? = nil
    /// Looks for a newer Nova. Nil is on. `updateTold` is the version you got a notification about.
    var updateChecks: Bool? = nil, updateTold: String? = nil
    var crosshair: CrosshairPreferences? = nil
    var robloxHome: RobloxHomePreferences? = nil
    var gameShader: GameShaderPreferences? = nil
    var liveSky: Bool? = nil
    var aiGuess: AIGuessPreferences? = nil
    var localAIUsage: LocalAIUsage? = nil
    var circleWalk: CircleWalkPreferences? = nil
    var dailyChallenges: DailyChallengeProgress? = nil
    var gameHUD: GameHUDPreferences? = nil
    var appearance: LauncherAppearance? = nil
    /// Games in Roblox's log up to here are already in your list.
    var playedUntil: Date? = nil
    var lastServer: ServerBookmark? = nil
    var serverHistory: [ServerBookmark]? = nil
    var savedServers: [ServerBookmark]? = nil
    var hudNotes: [HUDNote]? = nil
    var socialOrigin: String? = nil
    var socialPublishableKey: String? = nil
    var homeAppearance: LauncherAppearance? = nil
    var serverRegion: String? = nil
    var regionLookupConsent: Bool? = nil
    var robloxFlags: FlagPreferences? = nil
    var robloxMods: RobloxModProfile? = nil
    var theme = LauncherTheme()
    var presets: [LauncherTheme] = []
    var games: [GameEntry] = GameEntry.starters
    var importedFonts: [String: String] = [:]
    var showThumbnails = true
    var schema = 1
    /// Puts a server on top of the recently joined ones.
    mutating func remember(_ server: ServerBookmark) {
        lastServer = server
        serverHistory = Array(([server] + (serverHistory ?? []).filter { $0.placeID != server.placeID || $0.serverID != server.serverID }).prefix(12))
    }
}

/// Things that fall over Nova's own window. Nothing is drawn over Roblox.
enum Season: String, Codable, CaseIterable, Identifiable {
    case auto = "By date", snow = "Snow", halloween = "Halloween", hearts = "Hearts", blossom = "Blossom"
    var id: String { rawValue }
    func shown(on date: Date = Date(), _ calendar: Calendar = .current) -> Season? {
        guard self == .auto else { return self }
        switch (calendar.component(.month, from: date), calendar.component(.day, from: date)) {
        case (12, _), (1, ...10): return .snow
        case (10, 10...): return .halloween
        case (2, 7...14): return .hearts
        case (4, _): return .blossom
        default: return nil
        }
    }
    var pieces: [String] { switch self { case .snow, .auto: return ["❄️", "•", "•"]; case .halloween: return ["🎃", "👻", "🦇"]; case .hearts: return ["💜", "🩷", "❤️"]; case .blossom: return ["🌸"] } }
}
