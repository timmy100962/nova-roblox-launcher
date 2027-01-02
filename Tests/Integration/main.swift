import simd
import AppKit
import Metal

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("NovaTests-\(UUID().uuidString)", isDirectory: true)
try fm.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: root) }
func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}
let file = root.appendingPathComponent("shared/ClientAppSettings.json")
let dataDir = root.appendingPathComponent("nova")
try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
let original = Data("{\"OtherSetting\":true}".utf8)
try original.write(to: file)
var flags = FlagPreferences()
flags.texture = 2; flags.msaa = 4
try RobloxFlags.apply(flags, directory: dataDir, file: file)
let applied = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
require(applied["OtherSetting"] as? Bool == true, "Preserve unrelated flags")
require(applied["DFIntTextureQualityOverride"] as? Int == 2, "Texture flag")
require(applied["FIntDebugForceMSAASamples"] as? Int == 4, "MSAA flag")
try RobloxFlags.restore(directory: dataDir, file: file)
let restored = try Data(contentsOf: file)
require(restored == original, "Restore exact original")
try RobloxFlags.apply(flags, directory: dataDir, file: file)
try Data("external edit".utf8).write(to: file)
do {
    try RobloxFlags.restore(directory: dataDir, file: file)
    fatalError("External edits must not be overwritten")
} catch { }
require(RobloxPacks.allowed("content/textures/ArrowCursor.png"), "Allowed texture")
require(!RobloxPacks.allowed("content/textures/../../MacOS/RobloxPlayer"), "Reject traversal")
require(!RobloxPacks.allowed("content/sounds/file.dylib"), "Reject executable")
let input = root.appendingPathComponent("pack/content/sounds", isDirectory: true)
try fm.createDirectory(at: input, withIntermediateDirectories: true)
try Data("OggS-test".utf8).write(to: input.appendingPathComponent("ouch.ogg"))
let pack = try RobloxPacks.importFolder(root.appendingPathComponent("pack"), directory: dataDir)
require(pack.files == ["content/sounds/ouch.ogg"], "Import pack")
let resources = root.appendingPathComponent("resources")
let destination = resources.appendingPathComponent("content/sounds/ouch.ogg")
try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
try Data("old".utf8).write(to: destination)
try RobloxPacks.apply([pack.id], directory: dataDir, resources: resources)
let replaced = try Data(contentsOf: destination)
require(replaced == Data("OggS-test".utf8), "Apply pack")
print("Passed flag backup, restore, conflict and mod-pack integration checks.")

let builds = root.appendingPathComponent("builds"), kept = UUID(), inUse = UUID(), old = [UUID(), UUID()]
for id in [kept, inUse] + old {
    let app = RobloxModBuilder.appURL(builds, id)
    try fm.createDirectory(at: app, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: app.appendingPathComponent("file"))
}
let outside = root.appendingPathComponent("outside"), link = RobloxModBuilder.root(builds).appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: outside, withIntermediateDirectories: true)
try fm.createSymbolicLink(at: link, withDestinationURL: outside)
try fm.createDirectory(at: RobloxModBuilder.root(builds).appendingPathComponent("My notes"), withIntermediateDirectories: true)
try Data("{}".utf8).write(to: RobloxModBuilder.recordURL(builds))
RobloxModBuilder.removeOldBuilds(builds, keeping: kept, running: [RobloxModBuilder.appURL(builds, inUse)])
let left = Set(try fm.contentsOfDirectory(atPath: RobloxModBuilder.root(builds).path))
require(left == [kept.uuidString, inUse.uuidString, "My notes", "current.json"], "Only old, closed builds are deleted: \(left)")
require(fm.fileExists(atPath: RobloxModBuilder.appURL(builds, kept).appendingPathComponent("file").path), "The new build is untouched")
require(fm.fileExists(atPath: outside.path), "Nothing outside the builds folder is deleted")
RobloxModBuilder.removeOldBuilds(builds, keeping: kept, running: [])
require(!fm.fileExists(atPath: RobloxModBuilder.appURL(builds, inUse).path), "A build that was open goes next time")
print("Passed old-build cleanup checks.")

// Roblox's own log says whether a game or the home page is showing.
require(RobloxStage.latest(in: "x [FLog::SingleSurfaceApp] setStage: (stage:LuaApp)\ny setStage: (stage:UGCGame)\nz") == "UGCGame", "The last stage counts")
require(RobloxStage.latest(in: "updateSurfaceLuaApp: (stage:LuaApp)") == nil, "Only stage changes count")
let logs = root.appendingPathComponent("roblox-logs", isDirectory: true)
try fm.createDirectory(at: logs, withIntermediateDirectories: true)
var stage = RobloxStage(folder: logs)
require(stage.read() == nil, "No log, no answer")
let log = logs.appendingPathComponent("0.1_20260101T000000Z_Player_AAAAA_last.log")
try Data("setStage: (stage:LuaApp)\n".utf8).write(to: log)
try Data("setStage: (stage:UGCGame)\n".utf8).write(to: logs.appendingPathComponent("0.1_20260101T000000Z_Player_AAAAA_CrashHandler_last.log"))
require(stage.read() == "LuaApp", "Starts on the home page")
func addLog(_ text: String) throws { let h = try FileHandle(forWritingTo: log); h.seekToEndOfFile(); h.write(Data(text.utf8)); try h.close() }
try addLog("joining setStage: (sta"); require(stage.read() == "LuaApp", "Half a line is not a change")
try addLog("ge:UGCGame)\n"); require(stage.read() == "UGCGame", "A line written in two parts still counts")
try addLog("nothing new\n"); require(stage.read() == "UGCGame", "Other lines change nothing")
let newer = logs.appendingPathComponent("0.1_20260101T010000Z_Player_BBBBB_last.log")
try Data("setStage: (stage:Native)\n".utf8).write(to: newer)
try fm.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: newer.path)
stage.look(); require(stage.read() == "Native", "Roblox was opened again")
print("Passed Roblox stage checks.")

if MTLCreateSystemDefaultDevice() != nil {
    guard let gpu = GameShaderGPU.shared else { fatalError("Game shaders do not compile") }
    func pixels(_ image: CGImage?) -> [Int] {
        guard let image else { fatalError("Shader made no picture") }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes.map(Int.init)
    }
    let scene = GameShaderScene.image(width: 320, height: 180)!, plain = pixels(scene)
    func change(_ look: GameShaderPreferences) -> (average: Double, brighter: Double) {
        let after = pixels(gpu.image(scene, look: look)), n = Double(plain.count)
        return (zip(plain, after).reduce(0) { $0 + Double(abs($1.0 - $1.1)) } / n, zip(plain, after).reduce(0) { $0 + Double($1.1 - $1.0) } / n)
    }
    require(change(.init(shader: .off)).average < 1, "Off leaves the game alone")
    for shader in GameShader.allCases where shader != .off {
        require(change(.init(shader: shader)).average > 4, "\(shader) is visible: \(change(.init(shader: shader)))")
        require(change(.init(shader: shader, strength: 0)).average < 1, "\(shader) fades to nothing")
    }
    require(change(.init(shader: .shadows)).brighter < -4, "Deep Shadows darkens")
    let clear = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    clear.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); clear.fill(CGRect(x: 32, y: 0, width: 32, height: 64))
    for shader in GameShader.allCases {
        require(pixels(gpu.image(clear.makeImage()!, look: .init(shader: shader))).prefix(4).allSatisfy { $0 == 0 }, "\(shader) keeps the window's rounded corners clear")
    }
    // Menus: the world scrolls past while the text stays put, like a game's buttons do.
    let wide = 320, high = 180, canvas = CGColorSpace(name: CGColorSpace.sRGB)!
    func picture(_ draw: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: canvas, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(c); return c.makeImage()!
    }
    func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor { CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
    let menu = CGRect(x: 20, y: 20, width: 90, height: 40)
    func letters(_ c: CGContext) {
        c.setFillColor(rgb(255, 255, 255))
        for x in stride(from: menu.minX, to: menu.maxX, by: 6) { for y in stride(from: menu.minY, to: menu.maxY, by: 12) { c.fill(CGRect(x: x, y: y, width: 3, height: 8)) } }
    }
    func world(_ step: Int, text: Bool = true) -> CGImage {
        picture { c in
            for x in 0..<30 { for y in 0..<10 {
                let shade = 40 + (x * 37 + y * 91) % 150
                c.setFillColor(rgb(shade, 200 - shade, 90)); c.fill(CGRect(x: x * 20 - step * 3 % 260, y: y * 20, width: 20, height: 20))
            } }
            if text { letters(c) }
        }
    }
    func moved(_ a: CGImage, _ b: CGImage?, in area: CGRect) -> Double {
        let a = pixels(a), b = pixels(b); var sum = 0, count = 0
        for y in (high - Int(area.maxY))..<(high - Int(area.minY)) { for x in Int(area.minX)..<Int(area.maxX) { for i in 0..<3 {
            sum += abs(a[(y * wide + x) * 4 + i] - b[(y * wide + x) * 4 + i]); count += 1
        } } }
        return Double(sum) / Double(count)
    }
    let open = CGRect(x: 180, y: 60, width: 120, height: 90)
    for shader in GameShader.allCases where shader != .off {
        let watch = gpu.watch(width: wide, height: high, scale: 1)!
        var shown: CGImage?
        for step in 0..<90 { shown = gpu.image(world(step), look: .init(shader: shader), watch: watch) }
        require(moved(world(89), shown, in: menu) < 2, "\(shader) leaves menu text alone: \(moved(world(89), shown, in: menu))")
        require(moved(world(89), shown, in: open) > 4, "\(shader) still changes the game: \(moved(world(89), shown, in: open))")
        for step in 90..<150 { shown = gpu.image(world(step, text: false), look: .init(shader: shader), watch: watch) }
        require(moved(world(149, text: false), shown, in: menu) > 3, "\(shader) comes back when a menu closes")
    }
    // Everything counts as a menu until it has moved, then panels and popups stay protected too, not only text.
    let panel = CGRect(x: 200, y: 20, width: 100, height: 70)
    func shop(_ c: CGContext) {
        c.setFillColor(rgb(34, 38, 60)); c.fill(panel)
        c.setFillColor(rgb(230, 140, 40)); c.fillEllipse(in: CGRect(x: 212, y: 45, width: 30, height: 30)); c.setFillColor(rgb(60, 170, 90)); c.fill(CGRect(x: 252, y: 30, width: 38, height: 14))
    }
    func view(_ step: Int, shop open: Bool = false, person: CGFloat? = nil) -> CGImage {
        picture { c in
            c.draw(world(step), in: CGRect(x: 0, y: 0, width: wide, height: high))
            if let person { c.setFillColor(rgb(20, 20, 20)); c.fill(CGRect(x: person, y: 110, width: 24, height: 50)) }
            if open { shop(c) }
        }
    }
    let path = CGRect(x: 130, y: 105, width: 180, height: 60)
    for shader in GameShader.allCases where shader != .off {
        let look = GameShaderPreferences(shader: shader), whole = CGRect(x: 0, y: 0, width: wide, height: high)
        let first = gpu.watch(width: wide, height: high, scale: 1)!
        var shown: CGImage?
        for _ in 0..<5 { shown = gpu.image(view(0), look: look, watch: first) }
        require(moved(view(0), shown, in: whole) < 1, "\(shader) waits until the game moves: \(moved(view(0), shown, in: whole))")
        for step in 0..<90 { shown = gpu.image(view(step, shop: true), look: look, watch: first) }
        require(moved(view(89, shop: true), shown, in: panel) < 2, "\(shader) leaves a whole panel alone: \(moved(view(89, shop: true), shown, in: panel))")

        let second = gpu.watch(width: wide, height: high, scale: 1)!
        for step in 0..<60 { shown = gpu.image(view(step), look: look, watch: second) }
        let full = moved(view(59), gpu.image(view(59), look: look), in: path)
        for _ in 0..<10 { shown = gpu.image(view(59), look: look, watch: second) }
        for step in 0..<40 { shown = gpu.image(view(59, person: CGFloat(120 + step * 5)), look: look, watch: second) }
        for _ in 0..<10 { shown = gpu.image(view(59), look: look, watch: second) }
        require(moved(view(59), shown, in: path) > full * 0.8, "\(shader) stays on where someone walked: \(moved(view(59), shown, in: path)) of \(full)")
        for step in 60..<65 { shown = gpu.image(view(step), look: look, watch: second) }
        for _ in 0..<20 { shown = gpu.image(view(64), look: look, watch: second) }
        require(moved(view(64), shown, in: path) > full * 0.7, "\(shader) stays on after a quick look around: \(moved(view(64), shown, in: path)) of \(full)")
        for _ in 0..<8 { shown = gpu.image(view(64, shop: true), look: look, watch: second) }
        require(moved(view(64, shop: true), shown, in: panel) < 2, "\(shader) leaves a popup alone while you stand still: \(moved(view(64, shop: true), shown, in: panel))")
    }

    // The Roblox home page: a flat color with text, a see-through card, a picture and a darker strip on the left.
    let photo = CGRect(x: 200, y: 60, width: 90, height: 80), card = CGRect(x: 20, y: 100, width: 60, height: 60)
    func page(_ back: CGColor, _ lifted: CGColor, _ strip: CGColor) -> CGImage {
        picture { c in
            c.setFillColor(back); c.fill(CGRect(x: 0, y: 0, width: wide, height: high))
            c.setFillColor(strip); c.fill(CGRect(x: 0, y: 0, width: 14, height: high))
            c.setFillColor(lifted); c.fill(card); letters(c)
            for x in 0..<9 { for y in 0..<8 { c.setFillColor(rgb(120 + x * 14, 60 + y * 20, 200 - x * 9)); c.fill(CGRect(x: 200 + x * 10, y: 60 + y * 10, width: 10, height: 10)) } }
        }
    }
    func at(_ image: CGImage?, _ x: Int, _ y: Int) -> [Int] { let p = pixels(image); let i = ((high - 1 - y) * wide + x) * 4; return Array(p[i..<(i + 3)]) }
    let art = picture { c in c.setFillColor(rgb(10, 60, 140)); c.fill(CGRect(x: 0, y: 0, width: wide, height: high)) }
    for (name, before) in [("red", page(rgb(65, 10, 6), rgb(87, 36, 32), rgb(49, 4, 2))), ("dark", page(rgb(18, 18, 21), rgb(39, 39, 42), rgb(10, 10, 12)))] {
        let after = gpu.image(before, look: .init(shader: .shadows), home: art)
        let empty = at(after, 150, 30), lifted = at(after, 50, 130)
        require(zip(empty, [10, 60, 140]).allSatisfy { abs($0 - $1) <= 2 }, "The \(name) page gets the new background: \(empty)")
        require(zip(lifted, empty).allSatisfy { $0 > $1 + 8 && $0 < $1 + 30 }, "Cards on the \(name) page stay a little lighter: \(lifted)")
        require(zip(at(after, 6, 90), [10, 60, 140]).allSatisfy { abs($0 - $1) <= 24 }, "The strip beside the \(name) page gets it too: \(at(after, 6, 90))")
        require(moved(before, after, in: photo.insetBy(dx: 3, dy: 3)) < 1, "Pictures on the \(name) page stay the same")
        require(at(after, 21, 24).allSatisfy { $0 > 245 }, "Text on the \(name) page stays white: \(at(after, 21, 24))")
    }
    // A dark photo is never perfectly flat, which is how Nova tells it from a card.
    let night = picture { c in
        c.setFillColor(rgb(18, 18, 21)); c.fill(CGRect(x: 0, y: 0, width: wide, height: high))
        for x in 0..<90 { for y in 0..<80 { c.setFillColor(rgb(22 + (x * 7 + y * 13) % 11, 20 + (x * 5 + y * 3) % 7, 24 + (x + y * 9) % 9)); c.fill(CGRect(x: 200 + x, y: 60 + y, width: 1, height: 1)) } }
    }
    require(moved(night, gpu.image(night, look: .init(), home: art), in: photo.insetBy(dx: 8, dy: 8)) < 1, "Dark pictures stay the same")
    func flat(_ color: CGColor) -> CGImage { picture { c in c.setFillColor(color); c.fill(CGRect(x: 0, y: 0, width: wide, height: high)) } }
    func bright(_ p: [Int]) -> Double { 0.2126 * Double(p[0]) + 0.7152 * Double(p[1]) + 0.0722 * Double(p[2]) }
    require(bright(at(gpu.image(flat(rgb(18, 18, 21)), look: .init(), home: flat(rgb(255, 240, 120))), 150, 90)) < 125, "White text stays readable on a bright background")
    require(bright(at(gpu.image(flat(rgb(247, 247, 248)), look: .init(), home: art), 150, 90)) > 175, "Black text stays readable in Roblox's light theme")
    print("Passed game shader checks.")
}

if CommandLine.arguments.count > 1 {
    let assets = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    for font in BuiltInAssets.fonts {
        let data = try BuiltInAssets.data(font.file, root: assets)
        require(data.starts(with: [0, 1, 0, 0]), "Valid TrueType header")
        // The gallery asks for a font by its file's name, and macOS shows a plain one instead when that isn't what the font calls itself.
        let own = CTFontManagerCreateFontDescriptorFromData(data as CFData).map { CTFontCopyPostScriptName(CTFontCreateWithFontDescriptor($0, 12, nil)) as String }
        require(own == ((font.file as NSString).lastPathComponent as NSString).deletingPathExtension, "\(font.name) is found by its name: \(own ?? "none")")
    }
    for cursor in BuiltInAssets.cursors {
        let data = try BuiltInAssets.data(cursor.file, root: assets)
        require(RobloxModBuilder.pngIsValid(data), "Valid cursor PNG")
    }
    for sound in BuiltInAssets.sounds {
        let data = try BuiltInAssets.data(sound.file, root: assets)
        require(data.starts(with: Data("OggS".utf8)), "Valid OGG header")
    }
    // Settings saved when Nova still had textures keep everything else.
    var saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(RobloxModProfile())) as! [String: Any]; saved["texturePreset"] = "Amber"
    let old = try JSONDecoder().decode(RobloxModProfile.self, from: JSONSerialization.data(withJSONObject: saved))
    require(!old.hasEnabledMods, "An old texture choice doesn't count as a mod")
    print("Passed bundled font, cursor and sound preset checks.")
}

var art = RobloxModProfile()
art.loadingStyle = .gradient
art.loadingColor = "#102030"; art.loadingAccent = "#8090A0"
let gradient = try RobloxLoadingArt.render(art)
require(RobloxModBuilder.pngIsValid(gradient), "Rendered loading artwork is valid PNG")
require(!RobloxLoadingArt.validImage(Data("not an image".utf8)), "Reject invalid loading image")
art.loadingStyle = .image
do {
    _ = try RobloxLoadingArt.render(art)
    fatalError("Missing loading image must fail")
} catch { }
art.loadingImage = gradient
let image = try RobloxLoadingArt.render(art)
require(RobloxModBuilder.pngIsValid(image), "Rendered image loading artwork")
print("Passed loading artwork checks.")

// Mod links and pages.
for (text, id) in [("https://gamebanana.com/mods/566572", 566572), ("gamebanana.com/mods/566572?tab=files", 566572), (" https://www.gamebanana.com/mods/download/12#x ", 12)] as [(String, Int)] {
    require(GameBanana.modID(text) == id, "Reads \(text)")
}
for text in ["", "566572", "https://gamebanana.com/games/2879", "https://gamebanana.com.evil.com/mods/1", "https://evil.com/gamebanana.com/mods/1", "file:///mods/1", "https://gamebanana.com/mods/-4"] {
    require(GameBanana.modID(text) == nil, "Refuses \(text)")
}
func modPage(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> ModPage {
    var json: [String: Any] = ["_sName": "Sky", "_aGame": ["_idRow": 2879], "_aSubmitter": ["_sName": "Ann"],
                               "_aFiles": [["_idRow": 5, "_sFile": "a.zip", "_nFilesize": 10, "_sMd5Checksum": "x", "_sAvResult": "clean", "_sAnalysisResult": "ok"]]]
    change(&json); return try GameBanana.page(JSONSerialization.data(withJSONObject: json), id: 9)
}
func fails(_ message: String, _ job: () throws -> Void) { do { try job() } catch { return }; fatalError(message) }
require(try! modPage().files.first?.url.absoluteString == "https://gamebanana.com/dl/5", "Finds the file")
fails("Other games are refused") { _ = try modPage { $0["_aGame"] = ["_idRow": 1] } }
fails("Mods marked for older people are refused") { _ = try modPage { $0["_aContentRatings"] = ["st": "x"] } }
fails("Files that aren't clean are refused") { _ = try modPage { $0["_aFiles"] = [["_idRow": 5, "_sFile": "a.zip", "_nFilesize": 10, "_sAvResult": "infected", "_sAnalysisResult": "ok"]] } }

// Where a mod's files go.
let sky = "PlatformContent/pc/textures/sky/", mouse = "content/textures/Cursors/KeyboardMouse/"
for (path, target) in [
    ("PlatformContent/pc/textures/sky/sky512_ft.tex", sky + "sky512_ft.tex"), ("My Sky/Modifications/platformcontent/PC/Textures/Sky/SKY512_UP.tex", sky + "sky512_up.tex"),
    ("sky512_bk.tex", sky + "sky512_bk.tex"), ("sky/indoor512_dn.tex", sky + "indoor512_dn.tex"), ("x/sky512_lf.png", sky + "sky512_lf.tex"),
    ("content/textures/MouseLockedCursor.png", "content/textures/MouseLockedCursor.png"), ("a/b/content/sounds/ouch.ogg", "content/sounds/ouch.ogg"),
    ("my sky/bk.tex", sky + "sky512_bk.tex"), ("mysky_up.TEX", sky + "sky512_up.tex"), ("My-Sky-lf.dds", sky + "sky512_lf.tex"), ("dn.png", sky + "sky512_dn.tex"),
    ("textures/Cursors/KeyboardMouse/ArrowCursor.png", mouse + "ArrowCursor.png"), ("mine/MouseLockedCursor (3).png", "content/textures/MouseLockedCursor.png")
] { require(ModFiles.place(path)?.paths == [target], "\(path) goes to \(target), not \(String(describing: ModFiles.place(path)))") }
for path in ["read me.txt", "run.exe", "content/../../MacOS/RobloxPlayer", "content/textures/x.dylib", "__MACOSX/content/textures/a.png", "preview.png", "arrow_up.png", "backup.tex", "PlatformContent/pc/shaders/a.tex"] {
    require(ModFiles.place(path) == nil, "Leaves out \(path)")
}
require(ModFiles.place("a/sky512_bk2.tex")?.paths == [sky + "sky512_bk.tex"] && ModFiles.place("a/sky512_bk2.tex")?.look != ModFiles.place("a/sky512_bk.tex")?.look, "A numbered set is a sky of its own")
require(ModFiles.place("p/MouseLockedCursor (2).png")?.look != ModFiles.place("p/MouseLockedCursor (3).png")?.look, "Numbered copies are different looks")

// A collection with archives inside, the way big sky packs are made.
func paint(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c); return c.makeImage()!
}
func png(_ image: CGImage) -> Data { NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])! }
func put(_ data: Data, _ path: String, in folder: URL) throws {
    let file = folder.appendingPathComponent(path)
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try data.write(to: file)
}
let red = png(paint(64, 64) { $0.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) })
let mod = root.appendingPathComponent("mod"), roblox = root.appendingPathComponent("Roblox.app"), inside = roblox.appendingPathComponent("Contents/Resources")
for face in RobloxSky.faces { try put(red, "one/wrong name/PlatformContent/pc/textures/sky/sky512_\(face).tex", in: mod) }
try put(red, "one/wrong name/sky512_ft.png", in: mod) // A leftover that shouldn't become a second sky.
try put(red, "two/ArrowCursor.png", in: mod); try put(Data("MZ".utf8), "two/setup.exe", in: mod); try put(Data("not a picture".utf8), "two/MouseLockedCursor.png", in: mod)
for (folder, name) in [("one", "Red_sky.zip"), ("two", "Old cursor.zip")] { _ = try RobloxModBuilder.run("/usr/bin/ditto", ["-c", "-k", mod.appendingPathComponent(folder).path, mod.appendingPathComponent("all/Skyboxes/" + name).path]) }
try fm.createSymbolicLink(at: mod.appendingPathComponent("all/ArrowCursor.png"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
let outer = mod.appendingPathComponent("outer.zip")
_ = try RobloxModBuilder.run("/usr/bin/ditto", ["-c", "-k", mod.appendingPathComponent("all").path, outer.path])
let whole = try Data(contentsOf: outer), entries = ZipEntry.read(whole[ZipEntry.list(tail: whole.suffix(4000), total: whole.count)!])
require(entries.filter { ModFiles.isArchive($0.name) }.map(\.name).sorted() == ["Skyboxes/Old cursor.zip", "Skyboxes/Red_sky.zip"], "Lists what is inside without unpacking: \(entries.map(\.name))")
let one = entries.first { $0.name.contains("Red") }!, taken = try one.content(whole[one.range.clamped(to: 0..<whole.count)])
require(taken == (try! Data(contentsOf: mod.appendingPathComponent("all/Skyboxes/Red_sky.zip"))), "Takes one file out of the collection")
fails("Cut-off downloads are noticed") { _ = try one.content(whole[one.offset..<(one.offset + 60)]) }
require(ZipEntry.list(tail: Data(repeating: 7, count: 500), total: 500) == nil && ZipEntry.read(Data(repeating: 0x50, count: 90)).isEmpty, "Junk isn't a zip")
let out = mod.appendingPathComponent("out")
try ModFiles.unpack(outer, to: out)
let looks = try ModFiles.looks(in: out, title: "Pack")
require(looks.map(\.name) == ["Old cursor", "Red sky"], "Each archive is one look, named after it: \(looks.map(\.name))")
require(looks[0].files.map(\.path).sorted() == [mouse + "ArrowCursor.png", "content/textures/ArrowCursor.png", "content/textures/MouseLockedCursor.png"].sorted(), "Old cursors reach the newer folder: \(looks[0].files.map(\.path))")
let mixed = mod.appendingPathComponent("mixed")
for face in RobloxSky.faces { try put(face == "dn" ? png(paint(16, 8) { $0.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 16, height: 8)) }) : red, "sky512_\(face)2.tex", in: mixed) }
// A sky as six loose files is one look, and with a side missing it's nothing.
for face in RobloxSky.faces { try put(red, "My sky/night_\(face).tex", in: mod.appendingPathComponent("loose")); if face != "up" { try put(red, "\(face).tex", in: mod.appendingPathComponent("short")) } }
let loose = try ModFiles.looks(in: mod.appendingPathComponent("loose"), title: "Night")
require(loose.map(\.name) == ["Night"] && loose[0].files.map(\.path).sorted() == RobloxSky.faces.map(RobloxSky.path).sorted(), "Six loose files are a sky: \(loose)")
require(try! ModFiles.looks(in: mod.appendingPathComponent("short"), title: "Short").isEmpty, "Five sides are no sky")
fails("Damaged archives are refused") { try ModFiles.unpack(mod.appendingPathComponent("two/setup.exe"), to: mod.appendingPathComponent("bad")) }
// A font has no place in a mod, so it is looked for by itself. The plain one wins, and the hidden files macOS adds don't count.
for name in ["__MACOSX/._Star.ttf", "Star-Bold.ttf", "Star-Regular.otf", "Star-Regular.ttf", "license.txt"] { try put(Data([0, 1, 0, 0]), "font/" + name, in: mod) }
require(ModFiles.font(in: mod.appendingPathComponent("font"))?.lastPathComponent == "Star-Regular.ttf" && ModFiles.font(in: mod.appendingPathComponent("two")) == nil, "Finds the plain font")

// A stand-in Roblox gets everything at once.
func dds(_ kind: String, _ blocks: Int, last: [UInt8]) -> Data {
    var d = Data("DDS ".utf8) + Data(count: 80) + Data(kind.utf8) + Data(count: 40); for i in 0..<(blocks - 1) * last.count { d.append(UInt8(truncatingIfNeeded: i * 7)) }; return d + Data(last)
}
let plain: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8]
for face in RobloxSky.faces { try put(Data("sky".utf8), RobloxSky.path(face), in: inside) }
for name in ["ArrowCursor.png", "ArrowFarCursor.png"] { try put(Data("old".utf8), "content/textures/\(name)", in: inside); try put(Data("old".utf8), mouse + name, in: inside) }
try put(Data("old".utf8), "content/textures/MouseLockedCursor.png", in: inside)
try put(dds("DXT1", 9, last: plain), "PlatformContent/pc/textures/studs.dds", in: inside)
try put(dds("DXT5", 5, last: plain + plain), "PlatformContent/pc/textures/plastic/normal.dds", in: inside)
try put(Data("not a texture".utf8), "PlatformContent/pc/textures/plastic/diffuse.dds", in: inside)
for name in ["content/sounds/action_jump.mp3", "content/sounds/action_swim.mp3"] { try put(Data(name.utf8), name, in: inside) }
// shortcut: takes the emojis from the Roblox on this Mac. Bring a tiny emoji font when the tests have to run without it.
try put(try Data(contentsOf: RobloxModBuilder.installed.appendingPathComponent("Contents/Resources/content/fonts/TwemojiMozilla.ttf")), "content/fonts/TwemojiMozilla.ttf", in: inside)
try put(try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "nova.test", "CFBundleExecutable": "RobloxPlayer", "CFBundlePackageType": "APPL", "CFBundleVersion": "1"], format: .xml, options: 0), "Contents/Info.plist", in: roblox)
try fm.createDirectory(at: roblox.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
try fm.copyItem(atPath: "/usr/bin/true", toPath: roblox.appendingPathComponent("Contents/MacOS/RobloxPlayer").path)
_ = try RobloxModBuilder.run("/usr/bin/codesign", ["--force", "--sign", "-", roblox.path])

let modded = root.appendingPathComponent("modded"), redSky = try ModFiles.install(looks[1], credit: "Red by Ann", directory: modded, roblox: inside)
require(redSky.name == "Red sky" && redSky.credit == "Red by Ann" && redSky.files.count == 6, "The sky becomes a pack")
let cursors = try ModFiles.install(looks[0], credit: nil, directory: modded, roblox: inside)
require(!cursors.files.contains("content/textures/MouseLockedCursor.png") && cursors.files.count == 2, "A file that isn't really a picture is left out")
fails("Mods for files Roblox doesn't have are refused") { _ = try ModFiles.install(ModLook(name: "x", files: [("content/textures/none.png", mod.appendingPathComponent("two/ArrowCursor.png"))]), credit: nil, directory: modded, roblox: inside) }

func pixelsOf(_ image: CGImage) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: 64 * 64 * 4)
    CGContext(data: &b, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64)); return b
}
func cursorDots(_ data: Data) -> (first: (x: Int, y: Int), all: Int) {
    let bytes = pixelsOf(NSBitmapImageRep(data: data)!.cgImage!)
    let on = (0..<4096).filter { bytes[$0 * 4 + 3] > 100 }
    return ((on[0] % 64, on[0] / 64), on.count)
}
func built(_ change: (inout RobloxModProfile) -> Void) throws -> URL {
    var p = RobloxModProfile(); change(&p)
    return RobloxModBuilder.appURL(modded, try RobloxModBuilder.build(profile: p, directory: modded, source: roblox).versionID)
}
func read(_ app: URL, _ path: String) -> Data { try! Data(contentsOf: app.appendingPathComponent("Contents/Resources/" + path)) }
let hasGPU = MTLCreateSystemDefaultDevice() != nil
if hasGPU {
    let withPack = try built { $0.packIDs = [redSky.id, cursors.id] }
    let face = read(withPack, RobloxSky.path("ft"))
    require(face.count == 128 + 2048 + 512 + 128 + 32 + 8 + 8 + 8 && face.starts(with: Data("DDS ".utf8)), "A PNG sky becomes Roblox's own format with every size: \(face.count)")
    require(face[128] == 0 && face[129] == 0xF8, "It is still red")
    require(read(withPack, mouse + "ArrowCursor.png") == red, "The mod's cursor is in")
    let even = try ModFiles.install(ModFiles.looks(in: mixed, title: "Mixed")[0], credit: nil, directory: modded, roblox: inside)
    let sizes = try even.files.map { try Data(contentsOf: RobloxPacks.folder(modded, even.id).appendingPathComponent("files/" + $0)).count }
    require(even.files.count == 6 && Set(sizes) == [face.count], "All six sides get the same size: \(sizes)")
    // Many cursor mods have the tip in the corner. Roblox clicks with the middle of the picture.
    let corner = png(paint(64, 64) { c in c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.addLines(between: [CGPoint(x: 2, y: 62), CGPoint(x: 2, y: 22), CGPoint(x: 30, y: 34)]); c.fillPath() })
    try put(corner, "corner.png", in: mod)
    let cornered = try ModFiles.install(ModLook(name: "Corner", files: [("content/textures/ArrowCursor.png", mod.appendingPathComponent("corner.png")), (mouse + "ArrowFarCursor.png", mod.appendingPathComponent("corner.png"))]), credit: nil, directory: modded, roblox: inside)
    let pointed = try built { $0.packIDs = [cornered.id] }
    for file in ["content/textures/ArrowCursor.png", mouse + "ArrowFarCursor.png"] { let tip = cursorDots(read(pointed, file)).first; require(abs(tip.x - 32) <= 3 && abs(tip.y - 32) <= 2, "A mod's cursor clicks with its tip: \(tip)") }
    let skyCopy = try built { $0.sky = "galaxy" }
    for face in RobloxSky.faces { require(read(skyCopy, RobloxSky.path(face)).count == 2_796_344, "The copy's own \(face) sky file is replaced") }
    require(!fm.fileExists(atPath: RobloxFPS.flagFile(skyCopy).path), "A sky alone changes no Roblox settings")
    let app = try built { $0.sky = "planet"; $0.packIDs = [redSky.id]; $0.fpsMode = true; $0.shiftLock = Crosshair() }
    for face in RobloxSky.faces { require(read(app, RobloxSky.path(face)).count == 2_796_344, "\(face) is a full sky picture: \(read(app, RobloxSky.path(face)).count)") }
    require(RobloxModBuilder.pngIsValid(read(app, "content/textures/MouseLockedCursor.png")), "Shift Lock crosshair")
    require(read(app, "PlatformContent/pc/textures/studs.dds").suffix(72) == Data((0..<9).flatMap { _ in plain }), "Studs are one color")
    require(read(app, "PlatformContent/pc/textures/plastic/normal.dds").count == 128 + 80, "Sizes stay the same")
    require(read(app, "PlatformContent/pc/textures/plastic/diffuse.dds") == Data("not a texture".utf8), "Unknown files are left alone")
    let settings = try JSONSerialization.jsonObject(with: Data(contentsOf: app.appendingPathComponent("Contents/MacOS/ClientSettings/ClientAppSettings.json"))) as! [String: Any]
    require(settings["DFIntDebugFRMQualityLevelOverride"] as? Int == 1 && settings["DFFlagTextureQualityOverrideEnabled"] as? Bool == true, "FPS settings are in the copy")
    require(read(roblox, RobloxSky.path("ft")) == Data("sky".utf8) && !fm.fileExists(atPath: roblox.appendingPathComponent("Contents/MacOS/ClientSettings").path), "The installed Roblox isn't changed")
    let twice = { var p = RobloxModProfile(); p.many = true; return p }(), copy = RobloxModBuilder.appURL(modded, try RobloxModBuilder.build(profile: twice, directory: modded, source: roblox).versionID)
    func once(_ app: URL) -> Bool? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["LSMultipleInstancesProhibited"] as? Bool }
    guard once(copy) == false, once(roblox) != false else { fatalError("Only the copy may open more than once") }
    let noise = ModSound(name: "x", data: Data([0xFF, 0xFB, 0x90, 0x44]) + Data(count: 50)), more = { var p = RobloxModProfile(); p.emoji = .gray; p.plainTextures = true; p.sounds = [SoundSpot.jump.rawValue: noise]; return p }()
    let changed = RobloxModBuilder.appURL(modded, try RobloxModBuilder.build(profile: more, directory: modded, source: roblox).versionID).appendingPathComponent("Contents/Resources"), own = roblox.appendingPathComponent("Contents/Resources")
    func bytes(_ root: URL, _ name: String) -> Data { try! Data(contentsOf: root.appendingPathComponent(name)) }
    guard bytes(changed, "content/sounds/action_jump.mp3") == noise.data, bytes(changed, "content/sounds/action_swim.mp3") == bytes(own, "content/sounds/action_swim.mp3"),
          bytes(changed, "PlatformContent/pc/textures/studs.dds") == RobloxFPS.flat(bytes(own, "PlatformContent/pc/textures/studs.dds")), !FileManager.default.fileExists(atPath: RobloxFPS.flagFile(changed.deletingLastPathComponent().deletingLastPathComponent()).path) else { fatalError("Sounds or plain textures went wrong") }
    // The gray emojis really are gray, and the font still works.
    func colors(_ font: Data) -> (all: Int, colored: Int) {
        let f = CTFontCreateWithFontDescriptor(CTFontManagerCreateFontDescriptorFromData(font as CFData)!, 60, nil)
        let c = CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 320, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var letters = Array("\u{1F600}".utf16), glyphs = [CGGlyph](repeating: 0, count: 2); CTFontGetGlyphsForCharacters(f, &letters, &glyphs, 2); var at = CGPoint(x: 5, y: 15); CTFontDrawGlyphs(f, glyphs, &at, 1, c)
        let b = c.data!.assumingMemoryBound(to: UInt8.self), solid = (0..<6400).filter { b[$0 * 4 + 3] > 200 }
        return (solid.count, solid.filter { abs(Int(b[$0 * 4]) - Int(b[$0 * 4 + 2])) > 30 }.count)
    }
    let emoji = "content/fonts/TwemojiMozilla.ttf", before = colors(bytes(own, emoji)), after = colors(bytes(changed, emoji))
    guard before.colored > 500, after.all == before.all, after.colored == 0, EmojiFont.recolor(Data("no font".utf8), .gold) == nil else { fatalError("The emojis weren't recolored: \(before), \(after)") }
    print("Passed sounds, emoji and plain texture checks.")
    fails("An app signed by someone else is refused") { _ = try RobloxModBuilder.build(profile: { var p = RobloxModProfile(); p.sky = "planet"; return p }(), directory: modded, source: URL(fileURLWithPath: "/System/Applications/Calculator.app")) }
    require(RobloxModBuilder.isCurrent(app, source: roblox), "A new copy can be opened")
    try put(try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "nova.test", "CFBundleExecutable": "RobloxPlayer", "CFBundlePackageType": "APPL", "CFBundleVersion": "2"], format: .xml, options: 0), "Contents/Info.plist", in: roblox)
    require(!RobloxModBuilder.isCurrent(app, source: roblox), "After a Roblox update the old copy has to be built again")
    fails("An unknown sky is refused") { _ = try built { $0.sky = "nope" } }

    // The six sides have to meet without a line, or you'd see a box around you.
    func pixel(_ d: Data, _ x: Int, _ y: Int, _ size: Int) -> [Double] {
        let at = 128 + (y / 4 * (size / 4) + x / 4) * 8, a = Int(d[at]) | Int(d[at + 1]) << 8, b = Int(d[at + 2]) | Int(d[at + 3]) << 8
        func rgb(_ c: Int) -> [Double] { [Double(c >> 11 & 31) * 255 / 31, Double(c >> 5 & 63) * 255 / 63, Double(c & 31) * 255 / 31] }
        let mix = [0, 1, 1.0 / 3, 2.0 / 3][Int(d[at + 4 + y % 4]) >> (x % 4 * 2) & 3]
        return zip(rgb(a), rgb(b)).map { $0 + ($1 - $0) * mix }
    }
    let side = 512, last = side - 1
    for look in RobloxSky.allCases {
        let f = try (0..<6).map { try RobloxSkyGPU.shared!.face(look, UInt32($0), size: side) }
        func gap(_ a: (Int, (Int) -> (Int, Int)), _ b: (Int, (Int) -> (Int, Int))) -> Double {
            (0..<side).reduce(0.0) { sum, i in
                let p = a.1(i), q = b.1(i), x = pixel(f[a.0], p.0, p.1, side), y = pixel(f[b.0], q.0, q.1, side)
                return sum + (abs(x[0] - y[0]) + abs(x[1] - y[1]) + abs(x[2] - y[2])) / 3
            } / Double(side)
        }
        for i in 0..<4 { let g = gap((i, { (last, $0) }), ((i + 1) % 4, { (0, $0) })); require(g < 9, "\(look): side \(i) meets the next one: \(g)") }
        let g = gap((4, { ($0, 0) }), (1, { (last - $0, 0) })), h = gap((5, { ($0, last) }), (1, { (last - $0, last) }))
        require(g < 9 && h < 9, "\(look): top and bottom meet the sides: \(g) \(h)")
    }
}
// Roblox in the menu bar has no window. A game that is open, minimized or on another desktop does.
func window(_ pid: Int, _ layer: Int) -> [String: Any] { [kCGWindowOwnerPID as String: NSNumber(value: pid), kCGWindowLayer as String: NSNumber(value: layer)] }
require(RobloxModBuilder.onlyInMenuBar([7], windows: [window(7, 101), window(8, 0)]), "A Roblox without a window may be closed")
require(!RobloxModBuilder.onlyInMenuBar([7], windows: [window(7, 0)]) && !RobloxModBuilder.onlyInMenuBar([], windows: []), "One with a window is never closed")
print("Passed sky, FPS mode and mod link checks.")

// The live sky: a spot and its direction lead back to the same camera, and the sky in a picture is found, swapped and followed.
let camera = SkyCamera(yaw: 0.7, pitch: -0.3), back = SkyCamera.showing(camera.direction(0.5, 0.2), 0.5, 0.2)
require(abs(back.yaw - 0.7) < 1e-9 && abs(back.pitch + 0.3) < 1e-9, "The camera can be worked out from a spot")
// Turning swings the camera around the player, so close things shift less than the sky. That must not slow the sky down.
do {
    let turn = 0.06, slope = SkyCamera.slope
    func eye(_ yaw: Double) -> SIMD3<Double> { SIMD3(-sin(yaw), 0, cos(yaw)) * 12.5 }
    func seen(_ p: SIMD3<Double>, _ yaw: Double) -> (x: Double, y: Double) { let d = p - eye(yaw), ahead = d.x * sin(yaw) - d.z * cos(yaw); return ((d.x * cos(yaw) + d.z * sin(yaw)) / ahead, d.y / ahead) }
    let moves = (0..<30).map { i -> SkyFinder.Move in
        let side = (Double(i * 7 % 30) / 15 - 0.97) * 1.1, far = 30.0 + Double(i * i % 17) * 22, p = SIMD3(side * far, (Double(i * 11 % 30) / 15 - 0.6) * slope * far, -far)
        let a = seen(p, 0), b = seen(p, turn), alone = SkyCamera.showing(SkyCamera().direction(a.x, a.y), b.x, b.y)
        return .init(yaw: alone.yaw, pitch: alone.pitch, x: a.x, y: a.y, toX: b.x, toY: b.y, spot: .init(x: 0, y: 0, sky: false, weight: 1))
    }
    let found = SkyFinder().turned(moves)
    require(found.map { abs($0.yaw - turn) < turn * 0.03 && abs($0.pitch) < 0.002 } == true, "The sky turns as fast as the camera when it circles the player: \(String(describing: found))")
}
var skyMods = RobloxModProfile(); let noPacks = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
require(LiveSky(skyMods, directory: noPacks) == nil, "No sky was picked"); skyMods.sky = "galaxy"
require(LiveSky(skyMods, directory: noPacks)?.sky == .galaxy, "The picked sky is drawn"); skyMods.packIDs = ["../escape"]; skyMods.sky = nil
require(LiveSky(skyMods, directory: noPacks) == nil, "A mod that isn't there has no sky")
if let gpu = GameShaderGPU.shared, let red = SkyPainter.texture((0..<6).map { _ in
    let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return RobloxSkyGPU.shared!.texture(NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!)!
}, device: gpu.device) {
    let wide = 640, high = 360
    func game(wall: Bool = false, gray: Double? = nil) -> CGImage {
        let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func fill(_ r: Double, _ g: Double, _ b: Double, _ x: Int, _ y: Int, _ w: Int, _ h: Int) { c.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1)); c.fill(CGRect(x: x, y: y, width: w, height: h)) }
        for y in 160..<high { let t = wall ? 0 : Double(high - y) / 200; if let gray { fill(gray, gray, gray, 0, y, wide, 1) } else { fill(0.2 + 0.5 * t, 0.42 + 0.4 * t, 0.84 + 0.1 * t, 0, y, wide, 1) } }
        for x in 0..<80 { for y in 0..<8 { let s = Double((x * 37 + y * 91) % 10) / 10; fill(0.3 + 0.4 * s, 0.6 - 0.3 * s, 0.1, x * 20 - 400, y * 20, 20, 20) } }
        for n in 0..<14 { let h = 20 + n * 29 % 50; for k in 0..<h / 10 { fill(0.5 + Double(n % 5) * 0.09, 0.3, k % 2 == 0 ? 0.2 : 0.05, n * 71 - 100, 160 + k * 10, 26, 10) } } // Towers
        fill(0.1, 0.3, 0.95, 260, 300, 120, 30); fill(1, 1, 1, 300, 310, 40, 10) // A blue button
        return c.makeImage()!
    }
    func color(_ image: CGImage?, _ x: Int, _ y: Int) -> [Int] { let c = NSBitmapImageRep(cgImage: image!).colorAt(x: x, y: y)!; return [c.redComponent, c.greenComponent, c.blueComponent].map { Int($0 * 255 + 0.5) } }
    // Without a sky it knows, Nova paints nothing, however blue it is. In RIVALS that covered floors and lights.
    for (name, image) in [("blue sky", game()), ("blue wall", game(wall: true))] + [0.3, 0.5, 0.64, 0.8].map({ ("gray \($0)", game(gray: $0)) }) {
        let painter = SkyPainter(faces: red), done = gpu.image(image, look: .init(), sky: painter)
        for spot in [(40, 30), (600, 20), (450, 90), (330, 120), (320, 45), (100, 300), (500, 250)] { require(zip(color(done, spot.0, spot.1), color(image, spot.0, spot.1)).allSatisfy { abs($0 - $1) < 4 }, "A \(name) that Nova doesn't know stays at \(spot)") }
    }
    // The same picture after the camera turned right. A real turn also bends the picture a little, and a step sideways doesn't.
    func turned(_ image: CGImage, by angle: Double) -> CGImage {
        func canvas() -> CGContext { CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)! }
        let a = canvas(), b = canvas(), size = Double(high) / 2 / SkyCamera.slope; a.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
        let from = a.data!.assumingMemoryBound(to: UInt8.self), to = b.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<high { for x in 0..<wide {
            let u = (Double(x) + 0.5 - Double(wide) / 2) / size, v = (Double(y) + 0.5 - Double(high) / 2) / size, ahead = cos(angle) - u * sin(angle)
            let sx = min(Double(wide) - 1.001, max(0, (u * cos(angle) + sin(angle)) / ahead * size + Double(wide) / 2 - 0.5)), sy = min(Double(high) - 1.001, max(0, v / ahead * size + Double(high) / 2 - 0.5))
            let i = Int(sx), j = Int(sy), f = sx - Double(i), g = sy - Double(j), at = (j * wide + i) * 4
            for k in 0..<4 { to[(y * wide + x) * 4 + k] = UInt8((Double(from[at + k]) * (1 - f) + Double(from[at + 4 + k]) * f) * (1 - g) + (Double(from[at + wide * 4 + k]) * (1 - f) + Double(from[at + wide * 4 + 4 + k]) * f) * g + 0.5) }
        } }
        return b.makeImage()!
    }
    // A game that downloads its own sky: Nova finds the six pictures between others, lines them up, and swaps the clouds too, but not a gray floor.
    func cloudy(_ d: SIMD3<Double>) -> SIMD3<Double> {
        let n = simd_normalize(d), v = sin(n.x * 5 + 1.3 * sin(n.z * 4 + 1)) + sin(n.y * 6 - 1.7 * cos(n.x * 3)) + sin(n.z * 5.5 + 2 * n.y), t = min(1, max(0, v * 1.6))
        return SIMD3(0.22, 0.45, 0.75) * (1 - t) + SIMD3(0.88, 0.8, 0.82) * t
    }
    func picture(_ w: Int, _ h: Int, _ color: (Int, Int) -> SIMD3<Double>) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let c = color(x, y); for k in 0..<3 { bytes[(y * w + x) * 4 + k] = UInt8(min(1, max(0, c[k])) * 255) } } }
        return CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }
    let sides = (0..<6).map { face in picture(256, 256) { x, y in cloudy(SIMD3<Double>(GameSky.direction(face, SIMD2(Float(x) + 0.5, Float(y) + 0.5) / 128 - 1))) } }
    let decoys = (0..<3).map { n in picture(256, 256) { x, y in SIMD3(Double((x / 16 + n) % 5), Double(y / 9 % 7), Double((x + y) / 20 % 4)) / 6 } }
    let mixed = [decoys[0], sides[4], sides[1], sides[5], decoys[1], sides[0], sides[3], decoys[2], sides[2]]
    require(GameSky.box(mixed.compactMap(GameSky.rim))?.order == [5, 2, 8, 6, 1, 3], "The six pictures of a sky are found and put in order")
    require(GameSky.box((decoys + decoys).compactMap(GameSky.rim)) == nil, "Other pictures are not a sky")
    let bottomless = GameSky.box([decoys[0], sides[4], sides[1], sides[0], decoys[1], sides[3], sides[2]].compactMap(GameSky.rim))
    require(bottomless?.order == [3, 2, 6, 5, 1, -1], "A sky without a picture below still counts: \(String(describing: bottomless))")
    require(GameSky.rim(NSImage(size: NSSize(width: 256, height: 256), flipped: false) { _ in NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 128, height: 256).fill(); return true }.cgImage(forProposedRect: nil, context: nil, hints: nil)!) == nil, "A see-through picture is an effect, not a sky")
    let downloads = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: downloads.appendingPathComponent("aa"), withIntermediateDirectories: true); defer { try? fm.removeItem(at: downloads) }
    for (n, image) in mixed.enumerated() { try (Data("RBXH some lines first".utf8) + NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!).write(to: downloads.appendingPathComponent("aa/\(n)")) }
    try Data("not a picture, but long enough to be looked at".utf8 + [UInt8](repeating: 65, count: 9000)).write(to: downloads.appendingPathComponent("aa/text"))
    // Opened and saved long ago, like in a game that was played before.
    for n in mixed.indices { try (downloads.appendingPathComponent("aa/\(n)") as NSURL).setResourceValues([.contentAccessDateKey: Date(timeIntervalSinceNow: -80_000), .contentModificationDateKey: Date(timeIntervalSinceNow: -90_000)]) }
    let skies = GameSkies(folder: downloads); skies.find(device: gpu.device)
    require(skies.all.map(\.names) == [["5", "2", "8", "6", "1", "3"]], "The game's sky is found in the downloads: \(skies.all.map(\.names))")
    // What the game shows: that sky a bit paler than its pictures, a gray floor and a gray wall.
    let looking = SkyCamera(yaw: 0.8, pitch: 0.2), slope = SkyCamera.slope
    let scene = picture(wide, high) { x, y in
        let px = (Double(x) + 0.5 - Double(wide) / 2) / Double(high / 2) * slope, py = (1 - (Double(y) + 0.5) / Double(high / 2)) * slope, ahead = cos(looking.pitch) - py * sin(looking.pitch)
        let d = SIMD3(px * cos(looking.yaw) + ahead * sin(looking.yaw), py * cos(looking.pitch) + sin(looking.pitch), px * sin(looking.yaw) - ahead * cos(looking.yaw)), grain = Double((x / 7 * 31 + y / 5 * 17) % 5) * 0.004
        if x > 520 && y > 60 { return SIMD3(repeating: 0.62 + grain) }
        return d.y < 0 ? SIMD3(0.55, 0.55, 0.57) + grain : cloudy(d) * 0.92 + 0.05
    }
    let knowing = SkyPainter(faces: red); knowing.finder.known = skies.all; knowing.finder.waits = true
    let swapped = gpu.image(scene, look: .init(), sky: knowing), spot = knowing.finder.camera
    require(knowing.finder.match != nil && abs(remainder(spot.yaw - 0.8, 2 * .pi)) < 0.02 && abs(spot.pitch - 0.2) < 0.02, "The camera is found from the sky's pictures: \(spot)")
    // In a game nothing waits for the search, so its answer has to be there for the next picture. It used to be thrown away.
    let playing = SkyPainter(faces: red); playing.finder.known = skies.all
    _ = gpu.image(scene, look: .init(), sky: playing); while playing.finder.searching { usleep(2000) }
    _ = gpu.image(scene, look: .init(), sky: playing)
    require(playing.finder.match != nil, "A sky that was found shows in the next picture.")
    var swaps = 0, seen = 0, grays = 0
    for y in stride(from: 10, to: high, by: 12) { for x in stride(from: 10, to: 640, by: 16) {
        let a = color(scene, x, y), b = color(swapped, x, y), changed = b[0] > 230 && b[1] < 30, floor = (x > 526 && y > 66) || y > 295
        if floor { if zip(a, b).contains(where: { abs($0 - $1) > 6 }) { grays += 1 } } else if y < 250 && (x < 512 || y < 50) { seen += 1; if changed { swaps += 1 } }
    } }
    require(swaps * 100 > seen * 95, "The whole sky is swapped, clouds too: \(swaps) of \(seen)"); require(grays == 0, "The gray floor and wall stay: \(grays) spots changed")
    for angle in [0.03, 0.06] {
        let follower = SkyPainter(faces: red); follower.finder.known = skies.all; follower.finder.waits = true
        _ = gpu.image(scene, look: .init(), sky: follower); let start = follower.finder.camera.yaw; _ = gpu.image(turned(scene, by: angle), look: .init(), sky: follower)
        let turn = remainder(follower.finder.camera.yaw - start, 2 * .pi)
        require(follower.finder.match != nil && abs(turn - angle) < angle * 0.12, "The sky turns with the game: \(turn) for \(angle)")
    }
    // A sudden turn is more than it can follow. It has to be back in the same picture, without the long search, or the old sky flashes.
    for angle in [0.2, -0.3] {
        let sudden = SkyPainter(faces: red); sudden.finder.known = skies.all; sudden.finder.waits = true
        _ = gpu.image(scene, look: .init(), sky: sudden); let start = sudden.finder.camera.yaw
        sudden.finder.waits = false; _ = gpu.image(turned(scene, by: angle), look: .init(), sky: sudden)
        let turn = remainder(sudden.finder.camera.yaw - start, 2 * .pi)
        require(sudden.finder.match != nil && abs(turn - angle) < abs(angle) * 0.12, "The sky stays after a sudden turn: \(turn) for \(angle)")
    }
    let shading = SkyPainter(faces: red); shading.finder.known = skies.all; shading.finder.waits = true
    let shaded = color(gpu.image(scene, look: .init(shader: .shadows), sky: shading), 300, 60)
    require(shaded[0] > 120 && shaded[2] < 40, "A shader goes over the new sky: \(shaded)")
    // RIVALS sees very far around and shows only a little sky between gray walls. That little has to be enough, and with another game's sky nothing may change.
    let room = SkyCamera(yaw: 0.5, pitch: 0.3), roomWide = 1440, roomHigh = 780, roomSlope = tan(58 * Double.pi / 180); var skyShown = Set<Int>()
    let range = picture(roomWide, roomHigh) { x, y in
        let px = (Double(x) + 0.5 - Double(roomWide) / 2) / Double(roomHigh / 2) * roomSlope, py = (1 - (Double(y) + 0.5) / Double(roomHigh / 2)) * roomSlope, ahead = cos(room.pitch) - py * sin(room.pitch), up = py * cos(room.pitch) + sin(room.pitch)
        // A long room without a roof: 44 wide, 40 high, and 160 to the end.
        let side = 22 / max(1e-6, abs(px)), end = 160 / max(1e-6, ahead), ground = up < 0 ? -5 / up : .infinity, t = min(side, end, ground), at = SIMD3(px, up, ahead) * t
        if t == ground { return Int(at.z / 25) % 2 == 0 ? SIMD3(0.9, 0.55, 0.3) : SIMD3(0.35, 0.6, 0.85) }
        if at.y < 35 { return SIMD3(0.6, 0.6, 0.66) * (t == side ? (px > 0 ? 1.05 : 0.93) : 1) * (Int(at.y + 100) % 8 == 0 ? 0.9 : 1) }
        skyShown.insert(y * roomWide + x)
        return cloudy(SIMD3(px * cos(room.yaw) + ahead * sin(room.yaw), up, px * sin(room.yaw) - ahead * cos(room.yaw))) * 0.78 + 0.13
    }
    let little = SkyPainter(faces: red); little.finder.known = skies.all; little.finder.waits = true
    let ranged = gpu.image(range, look: .init(), sky: little); var over = 0, off = 0, shows = 0
    for y in stride(from: 5, to: roomHigh, by: 26) { for x in stride(from: 5, to: roomWide, by: 30) {
        let c = color(ranged, x, y), changed = c[0] > 230 && c[1] < 30 && c[2] < 30
        if skyShown.contains(y * roomWide + x) { shows += 1; if changed { over += 1 } } else if changed { off += 1 }
    } }
    require(little.finder.match != nil && abs(remainder(little.finder.camera.yaw - 0.5, 2 * .pi)) < 0.03, "A little sky is enough (\(skyShown.count * 100 / roomWide / roomHigh) % of the picture): \(little.finder.camera)")
    require(over * 100 > shows * 85 && off * 200 < shows, "Only the little sky is swapped: \(over) of \(shows), and \(off) spots of the walls")
}
print("Passed live sky checks.")

// Roblox points with the middle of a cursor picture, so arrow tips have to be there.
if CommandLine.arguments.count > 1 {
    for cursor in BuiltInAssets.cursors {
        let raw = try BuiltInAssets.data(cursor.file, root: URL(fileURLWithPath: CommandLine.arguments[1])), tip = cursorDots(try RobloxModBuilder.cursorAt64(raw)).first
        if ["dot", "ring", "star", "heart"].contains(cursor.id) { require(cursorDots(raw).first == tip, "\(cursor.name) stays in the middle") }
        else { require(abs(tip.x - 32) <= 3 && abs(tip.y - 32) <= 2, "\(cursor.name) points with its tip: \(tip)") }
    }
}
let drawn = cursorDots(try RobloxModBuilder.cursorAt64(RobloxModBuilder.cursorPNG("#FF0000"))).first
require(abs(drawn.x - 32) <= 3 && abs(drawn.y - 32) <= 2, "The colored arrow points with its tip: \(drawn)")
let ready = png(paint(64, 64) { $0.fill(CGRect(x: 32, y: 10, width: 14, height: 22)) })
let corner64 = png(paint(64, 64) { $0.addLines(between: [CGPoint(x: 2, y: 62), CGPoint(x: 2, y: 22), CGPoint(x: 30, y: 34)]); $0.fillPath() })
let up = png(paint(64, 64) { c in c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)); c.addLines(between: [CGPoint(x: 32, y: 62), CGPoint(x: 12, y: 22), CGPoint(x: 52, y: 22)]); c.fillPath() })
let upTip = cursorDots(try RobloxModBuilder.cursorAt64(up, tip: true)).first, upAsIs = cursorDots(try RobloxModBuilder.cursorAt64(up)).first
require(abs(upTip.x - 32) <= 3 && abs(upTip.y - 32) <= 2 && upAsIs.y < 10 && !RobloxModBuilder.hasTip(up), "An arrow that points straight up can be told to click with its tip: \(upTip), \(upAsIs)")
let middle64 = cursorDots(try RobloxModBuilder.cursorAt64(corner64, tip: false)).first
require(middle64.y < 10, "An arrow can be told to click with its middle")
let unmoved = cursorDots(try RobloxModBuilder.cursorAt64(ready)).first
require(unmoved == (32, 32), "A cursor made for Roblox isn't moved")
for shape in CrosshairShape.allCases {
    for (size, thickness) in [(6.0, 1.0), (26, 2), (60, 8)] {
        let look = Crosshair(shape: shape, color: "#00FF00", size: size, thickness: thickness), image = look.image()!
        let p = pixelsOf(image), on = (0..<4096).filter { p[$0 * 4 + 3] > 40 }, x = on.map { $0 % 64 }
        require(on.count > 3, "\(shape) at \(size) is visible")
        require(abs(x.min()! + x.max()! - 63) <= 1, "\(shape) at \(size) is centered: \(x.min()!)–\(x.max()!)")
    }
}
print("Passed cursor and crosshair checks.")
