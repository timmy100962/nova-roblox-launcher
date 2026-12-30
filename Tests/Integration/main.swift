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
    }
    for cursor in BuiltInAssets.cursors {
        let data = try BuiltInAssets.data(cursor.file, root: assets)
        require(RobloxModBuilder.pngIsValid(data), "Valid cursor PNG")
    }
    for sound in BuiltInAssets.sounds {
        let data = try BuiltInAssets.data(sound.file, root: assets)
        require(data.starts(with: Data("OggS".utf8)), "Valid OGG header")
    }
    let mock = root.appendingPathComponent("preset-resources")
    let paths = ["content/textures/ui/LoadingBKG.png", "content/textures/ui/GuiImagePlaceholder.png",
                 "content/textures/grid2.png", "content/textures/grid4.png", "content/textures/grid16.png"]
    for path in paths {
        let dest = mock.appendingPathComponent(path)
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("original".utf8).write(to: dest)
    }
    for texture in BuiltInAssets.textures {
        try BuiltInAssets.applyTexture(texture.id, resources: mock, root: assets)
        let image = try Data(contentsOf: mock.appendingPathComponent(paths[0]))
        require(RobloxModBuilder.pngIsValid(image), "Valid loading texture")
    }
    print("Passed bundled font, cursor, sound and texture preset checks.")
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
