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
