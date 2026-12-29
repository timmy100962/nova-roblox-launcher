import Foundation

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
