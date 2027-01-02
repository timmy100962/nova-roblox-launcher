import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension LauncherStore {
    /// Changes the mod choices and says what to do next.
    private func choose(_ text: String, next: String = "Build the copy to use it.", _ change: (inout RobloxModProfile) -> Void) {
        var p = mods; change(&p); state.robloxMods = p
        modBuildMessage = p.hasEnabledMods ? "\(text) \(next)" : text; modBuildFailed = false
        gameShaders.refresh(askForPermission: liveSky && LiveSky(p, directory: directory) != nil) // It draws the sky.
    }
    func setMany(_ on: Bool) { choose(on ? "Your next copy can open more than once." : "Your next copy opens once, like normal.") { $0.many = on ? true : nil } }
    func setSky(_ sky: RobloxSky?) {
        if sky != nil { state.liveSky = true } // Whoever picks a sky wants to see it, also when painting was switched off before.
        choose(sky.map { "\($0.name) sky selected." } ?? "Roblox's own sky selected.") { $0.sky = sky?.rawValue }
    }
    /// Whether the picked sky is also painted over games that bring their own. The copy replaces only Roblox's built-in one.
    /// Until the player decides, it's on, except in FPS mode.
    var liveSky: Bool { state.liveSky ?? (mods.fpsMode != true) }
    /// Whether a downloaded mod brings the sky.
    var packSky: Bool { mods.sky == nil && RobloxPacks.list(directory).contains { mods.packIDs.contains($0.id) && $0.files.contains { $0.contains("/sky512_") } } }
    func setLiveSky(_ on: Bool) { state.liveSky = on; gameShaders.refresh(askForPermission: on) }
    func setFPSMode(_ on: Bool) {
        // Shaders cost frames, and so does drawing the sky.
        if on, gameShader.shader != .off { setGameShader { $0.shader = .off } }
        if on, liveSky { state.liveSky = nil } // So it comes back when FPS mode is turned off.
        choose(on ? "FPS mode selected." : "FPS mode turned off.") { $0.fpsMode = on ? true : nil }
    }
    func setShiftLock(_ look: Crosshair?) { choose(look == nil ? "Roblox's own Shift Lock crosshair selected." : "Shift Lock crosshair selected.") { $0.shiftLock = look } }
    /// A picture for Roblox's cursor. Nil goes back to the colored arrow.
    func setCursor(_ data: Data?, name: String? = nil, tip: Bool? = nil) {
        choose("\(name ?? "Colored arrow") selected.") { $0.cursorData = data; $0.cursorPresetName = name; $0.cursorTip = tip; $0.cursorEnabled = true }
    }
    var crosshair: CrosshairPreferences { state.crosshair ?? CrosshairPreferences() }
    func setCrosshair(_ change: (inout CrosshairPreferences) -> Void) {
        var c = crosshair; change(&c); state.crosshair = c
        crosshairs.refresh()
    }
    /// Turns a downloaded pack on, and turns off what would clash with it: the built-in choices that cover it, and any other downloaded sky.
    func use(_ pack: RobloxPack) {
        func isSky(_ files: [String]) -> Bool { files.allSatisfy { $0.contains("/sky/") } }
        let skies = isSky(pack.files) ? RobloxPacks.list(directory).filter { isSky($0.files) }.map(\.id) : []
        choose("\(pack.name) is on.") { p in
            p.packIDs.removeAll { $0 == pack.id || skies.contains($0) }
            p.packIDs.append(pack.id)
            if pack.files.contains(where: { $0.contains("/sky512_") }) { p.sky = nil }
            if pack.files.contains(where: { $0.hasSuffix("ArrowCursor.png") }) { p.cursorEnabled = false }
            if pack.files.contains(where: { $0.hasSuffix("MouseLockedCursor.png") }) { p.shiftLock = nil }
        }
    }
    func togglePack(_ id: String, enabled: Bool) {
        let pack = RobloxPacks.list(directory).first { $0.id == id }
        if enabled { if let pack { use(pack) } }
        else { choose("\(pack?.name ?? "The mod") is off.") { $0.packIDs.removeAll { $0 == id } } }
    }
    func removePack(_ id: String) {
        togglePack(id, enabled: false)
        do { try RobloxPacks.remove(id, directory: directory); notify("Mod deleted.") } catch { notify("Could not delete the mod: \(error.localizedDescription)") }
    }
}

// MARK: - Mods from GameBanana

@MainActor
final class ModDownloader: ObservableObject {
    struct Choice: Identifiable {
        enum Kind { case file(ModFile), part(ModFile, ZipEntry), look(ModLook) }
        let id = UUID()
        let name: String, detail: String, kind: Kind
    }
    @Published private(set) var page: ModPage?
    @Published private(set) var choices: [Choice] = []
    @Published private(set) var message = ""
    @Published private(set) var failed = false
    @Published private(set) var busy = false
    @Published private(set) var progress: Double?
    /// True after something was installed, until the next search.
    @Published private(set) var installed = false
    private weak var store: LauncherStore?
    private var task: Task<Void, Never>?, folder: URL?
    private let transfer = ModTransfer(), fontSite = ModTransfer(site: "dafont.com", name: "DaFont")
    init(store: LauncherStore) { self.store = store }

    func get(_ link: String) {
        guard let id = GameBanana.modID(link) else { say("Paste the link of a mod page, like gamebanana.com/mods/566572.", failed: true); return }
        get(id: id)
    }
    func get(id: Int) {
        reset()
        work("Looking at the mod…") { [transfer] in
            let page = try GameBanana.page(await transfer.data(GameBanana.pageURL(id)), id: id)
            self.page = page
            if page.files.count == 1 { try await self.open(page.files[0]) }
            else { self.offer(page.files.map { Choice(name: $0.name, detail: Self.size($0.size), kind: .file($0)) }, "This mod has more than one download. Pick one.") }
        }
    }
    /// A mod or sky that is already on this Mac.
    func openFile() {
        let panel = NSOpenPanel()
        panel.message = "Pick a mod, a sky or a font. A .zip is fine."
        panel.allowedContentTypes = LauncherStore.fontTypes
        guard panel.runModal() == .OK, let file = panel.url else { return }
        openLocal(file)
    }
    func openLocal(_ file: URL) {
        reset()
        work("Opening \(file.lastPathComponent)…") {
            if ModFiles.isFont(file.lastPathComponent) { try self.use(font: file) }
            else { try await self.unpack(file, title: ModFiles.title(file.lastPathComponent), in: self.newFolder()) }
        }
    }
    func get(_ tip: FontTip) {
        reset()
        work("Getting \(tip.name)…") {
            let file = try self.newFolder().appendingPathComponent("font.zip")
            try await self.download(tip, to: file)
            try self.use(font: file)
        }
    }
    private func download(_ tip: FontTip, to file: URL) async throws {
        try await fontSite.file(URL(string: "https://dl.dafont.com/dl/?f=\(tip.id)")!, to: file) { _ in }
    }
    /// Gets the fonts from DaFont that aren't here yet, without touching your picks. What doesn't work is tried again the next time Nova opens.
    func getFonts(from site: ((FontTip, URL) async throws -> Void)? = nil) async {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("NovaFonts-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        for tip in FontTip.all where store?.state.importedFonts[tip.font] == nil {
            let file = place.appendingPathComponent(tip.id + ".zip")
            do { try await (site ?? download)(tip, file); _ = try store?.addFont(file) } catch { continue }
        }
    }
    private func use(font file: URL) throws {
        guard let store else { return }
        let font = try store.addFont(file)
        store.chooseBuiltIn("Fonts", font.id); installed = true
        say("\(font.name) is in your fonts now and picked for Roblox. One step left: put it in your Roblox copy.", failed: false)
    }
    func pick(_ choice: Choice) {
        work("Getting \(choice.name)…") {
            switch choice.kind {
            case .file(let file): try await self.open(file)
            case .look(let look): try await self.install(look)
            case .part(let file, let entry):
                let place = try self.newFolder()
                try await self.download(file.url, range: entry.range.clamped(to: 0..<file.size), to: place.appendingPathComponent("part"))
                let archive = place.appendingPathComponent("inner." + (entry.name as NSString).pathExtension.lowercased())
                try await Task.detached { try entry.content(Data(contentsOf: place.appendingPathComponent("part"), options: .mappedIfSafe)).write(to: archive) }.value
                try await self.unpack(archive, title: choice.name, in: place)
            }
        }
    }
    func cancel() { task?.cancel(); task = nil; busy = false; progress = nil; say(choices.isEmpty ? "Stopped." : "Stopped. Pick another one.", failed: false) }
    func reset() {
        task?.cancel(); page = nil; choices = []; installed = false; say("", failed: false); clean()
    }

    private func say(_ text: String, failed: Bool) { message = text; self.failed = failed }
    private func work(_ text: String, _ job: @escaping @MainActor () async throws -> Void) {
        task?.cancel(); busy = true; progress = nil; installed = false; say(text, failed: false)
        task = Task {
            do { try await job(); try Task.checkCancellation() }
            catch { if Task.isCancelled { return }; say(error.localizedDescription, failed: true) }
            busy = false; progress = nil
        }
    }
    private func offer(_ list: [Choice], _ text: String) { choices = list; say(text, failed: false) }
    private func open(_ file: ModFile) async throws {
        if let parts = await transfer.parts(of: file) {
            try Task.checkCancellation()
            offer(parts.map { Choice(name: ModFiles.title($0.name), detail: Self.size($0.packed), kind: .part(file, $0)) }, "This is a big collection. Pick one, and Nova downloads only that one.")
            return
        }
        let place = try newFolder(), archive = place.appendingPathComponent("mod." + (file.name as NSString).pathExtension.lowercased())
        guard file.size < 800_000_000 else { throw RobloxModError.message("This mod is too big.") }
        try ModFiles.needRoom(file.size, at: place)
        try await download(file.url, range: nil, to: archive)
        guard await Task.detached(operation: { ModTransfer.matches(archive, md5: file.md5) }).value else { throw RobloxModError.message("The download was damaged on the way. Try again.") }
        try await unpack(archive, title: page?.name ?? ModFiles.title(file.name), in: place)
    }
    private func download(_ url: URL, range: Range<Int>?, to target: URL) async throws {
        progress = 0
        try await transfer.file(url, range: range, to: target) { value in Task { @MainActor in if self.progress != nil { self.progress = value } } }
        progress = nil; try Task.checkCancellation()
    }
    private func unpack(_ archive: URL, title: String, in place: URL) async throws {
        say("Opening the mod…", failed: false)
        let out = place.appendingPathComponent("out", isDirectory: true)
        let looks = try await Task.detached {
            try ModFiles.unpack(archive, to: out)
            return try ModFiles.looks(in: out, title: title)
        }.value
        try Task.checkCancellation()
        guard let first = looks.first else {
            if let font = ModFiles.font(in: out) { return try use(font: font) }
            throw RobloxModError.message("Nova found nothing in here that it can install. It can install skies, cursors, pictures, sounds and fonts.")
        }
        if looks.count == 1 { try await install(first) }
        else { offer(looks.map { Choice(name: $0.name, detail: Self.kinds($0.files.map(\.path)), kind: .look($0)) }, "There's more than one look in this mod. Pick one.") }
    }
    private func install(_ look: ModLook) async throws {
        guard let store else { return }
        let credit = page?.credit, directory = store.directory
        let pack = try await Task.detached { try ModFiles.install(look, credit: credit, directory: directory, roblox: RobloxModBuilder.installed.appendingPathComponent("Contents/Resources")) }.value
        store.use(pack); installed = true
        say("\(pack.name) is in the right place and turned on (\(Self.kinds(pack.files))). One step left: put it in your Roblox copy.", failed: false)
    }
    private func newFolder() throws -> URL {
        clean()
        let new = FileManager.default.temporaryDirectory.appendingPathComponent("NovaDownload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        folder = new; return new
    }
    func clean() { if let folder { try? FileManager.default.removeItem(at: folder) }; folder = nil }
    static func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
    static func kinds(_ paths: [String]) -> String {
        let found = [("sky", "/sky"), ("cursor", "ArrowCursor.png"), ("Shift Lock", "MouseLockedCursor.png"), ("sounds", "content/sounds/")].filter { kind in paths.contains { $0.contains(kind.1) } }.map(\.0)
        return found.isEmpty ? "\(paths.count) files" : found.joined(separator: ", ")
    }
}

/// Fonts that many players use, but that nobody may hand out inside an app. Each copy of Nova gets them from DaFont, where their makers put them.
struct FontTip: Identifiable {
    /// DaFont's own name for it, and the macOS name of the font.
    let id: String, font: String, name: String, author: String, detail: String
    static let all: [FontTip] = [
        .init(id: "starborn", font: "Starborn", name: "Starborn", author: "Hawtpixel", detail: "Bubbly, with stars"),
        .init(id: "minecraftia", font: "Minecraftia-Regular", name: "Minecraftia", author: "Andrew Tyler", detail: "Like Minecraft"),
        .init(id: "bubblegum", font: "BubbleGum", name: "BubbleGum", author: "Big Typephoon", detail: "Fat cartoon letters"),
        .init(id: "sundori", font: "Sundori-Regular", name: "Sundori", author: "Achmad Yani", detail: "Retro. No numbers"),
        .init(id: "sundries_script", font: "Sundries-Script", name: "Sundries Script", author: "Angin Studio", detail: "Old-school script"),
        .init(id: "daydream", font: "Daydream", name: "Daydream", author: "NendesKombet", detail: "Handwritten. No numbers"),
        .init(id: "advero", font: "Advero-Regular", name: "Advero", author: "Rantautype Studio", detail: "Futuristic blocks")
    ]
}
/// The fonts from DaFont that you don't have yet.
struct FontTips: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var downloader: ModDownloader
    @State private var asked = false
    private var left: [FontTip] { FontTip.all.filter { store.state.importedFonts[$0.font] == nil } }
    var body: some View {
        if !left.isEmpty || asked {
            VStack(alignment: .leading, spacing: 10) {
                Text("Popular fonts from DaFont").font(store.font(14, .bold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 280), spacing: 8)], spacing: 8) {
                    ForEach(left) { tip in ModTile(name: tip.name, detail: "\(tip.detail)\nby \(tip.author)", icon: "arrow.down.circle", busy: downloader.busy) { asked = true; downloader.get(tip) } }
                }
                if asked, !downloader.message.isEmpty { Text(downloader.message).font(store.font(12, .medium)).foregroundStyle(downloader.failed ? Color(hex: "#FFB4A8") : store.accent) }
                if asked, downloader.installed { HUDBuildCopy(done: "This font is in your copy.") }
                Text("Nova gets these from DaFont by itself when it opens. If one is still here, press it to try again. They are free for personal use only, so if you make money with what you do, ask the maker first.")
                    .fixedSize(horizontal: false, vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}

/// Mods to start with. Nova downloads them from their own pages, so the makers get the credit and the download counts.
private struct ModTip: Identifiable {
    let id: Int, name: String, author: String, icon: String
    static let all: [ModTip] = [
        .init(id: 566572, name: "50+ skies", author: "Nirvloyd", icon: "sparkles"),
        .init(id: 519504, name: "Pink sky", author: "Ghost3445628", icon: "cloud.sun"),
        .init(id: 499686, name: "Realistic sky", author: "Volkswagen Beetle", icon: "cloud.sun"),
        .init(id: 404106, name: "SFOTH sky", author: "Sid1069", icon: "cloud.sun"),
        .init(id: 562297, name: "TF2 skies", author: "dynai", icon: "cloud.sun"),
        .init(id: 301305, name: "Old Roblox cursors", author: "BeingBloxy", icon: "cursorarrow"),
        .init(id: 372589, name: "2006 cursor", author: "MatveGAME", icon: "cursorarrow"),
        .init(id: 616177, name: "FPS cursors", author: "Heliamo", icon: "cursorarrow"),
        .init(id: 673076, name: "Retro cursors", author: "eldincanyon", icon: "cursorarrow"),
        .init(id: 591220, name: "Inverted cursors", author: "Bandy :3", icon: "cursorarrow"),
        .init(id: 309666, name: "Wii cursor", author: "Ghost1801131", icon: "cursorarrow"),
        .init(id: 500053, name: "Delta cursors", author: "epicc.exe", icon: "cursorarrow"),
        .init(id: 477553, name: "Better Shift Lock", author: "Astar114", icon: "scope"),
        .init(id: 418984, name: "Shift Lock pack", author: "spider-man (shandler)", icon: "scope"),
        .init(id: 565338, name: "Small Shift Lock", author: "Overr156", icon: "scope")
    ]
}

struct GetModsPanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var downloader: ModDownloader
    var build: () -> Void
    @State private var link = ""
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Get mods", systemImage: "arrow.down.circle").font(store.font(20, .bold))
                    Spacer()
                    NovaButton(title: "Find mods on GameBanana", icon: "safari") { NSWorkspace.shared.open(GameBanana.site) }
                }
                Text("Find a Roblox mod on GameBanana, copy its link and paste it here. Nova downloads it, unpacks it and puts the files in the right place. Do you already have a mod, a sky or a font as a .zip? Press Open a file.")
                    .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                HStack {
                    TextField("gamebanana.com/mods/566572", text: $link).textFieldStyle(.nova).onSubmit { downloader.get(link) }.accessibilityLabel("Mod link")
                    NovaButton(title: "Install", icon: "arrow.down", primary: true) { downloader.get(link) }.disabled(downloader.busy || link.isEmpty)
                    NovaButton(title: "Open a file", icon: "doc.zipper") { downloader.openFile() }.disabled(downloader.busy)
                }
                if downloader.busy {
                    HStack(spacing: 10) {
                        if let part = downloader.progress { ProgressView(value: part).tint(store.accent); Text("\(Int(part * 100))%").font(store.font(12, .semibold)).monospacedDigit() }
                        else { ProgressView().controlSize(.small) }
                        NovaButton(title: "Stop", icon: "xmark") { downloader.cancel() }
                    }
                }
                if !downloader.message.isEmpty {
                    if let page = downloader.page { Text("\(page.name) by \(page.author)").font(store.font(14, .bold)) }
                    Text(downloader.message).font(store.font(13, .medium)).foregroundStyle(Color(hex: downloader.failed ? "#FF9999" : "#52E3AE")).fixedSize(horizontal: false, vertical: true)
                }
                if downloader.installed {
                    if store.managedReady { NovaButton(title: "Launch Roblox", icon: "play.fill", primary: true) { store.openManaged() }.disabled(store.modBusy) }
                    // The first copy asks first. Later ones only need this one press.
                    else if store.managedRecord == nil { NovaButton(title: "Build modded copy", icon: "shippingbox", primary: true, action: build).disabled(store.modBusy) }
                    else {
                        NovaButton(title: store.modBusy ? "Building…" : "Build and open Roblox", icon: "play.fill", primary: true) { store.buildManagedRoblox(open: true) }.disabled(store.modBusy)
                        Text("This closes Roblox if it's open.").font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                    }
                    if let text = store.modBuildMessage {
                        Text(text).font(store.font(12)).foregroundStyle(Color(hex: store.modBuildFailed ? "#FF9999" : "#52E3AE")).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !downloader.choices.isEmpty {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 300), spacing: 8)], spacing: 8) {
                            ForEach(downloader.choices) { choice in tile(choice.name, choice.detail, "arrow.down.circle") { downloader.pick(choice) } }
                        }
                    }.frame(maxHeight: 260)
                }
                Text("Good ones to start with").font(store.font(14, .bold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 300), spacing: 8)], spacing: 8) {
                    ForEach(ModTip.all) { tip in tile(tip.name, "by \(tip.author)", tip.icon) { downloader.get(id: tip.id) } }
                }
                Text("These mods are made by other people, not by Nova. Nova only downloads files that GameBanana's virus scan marked as clean, only keeps pictures and sounds, and never runs anything from them.")
                    .fixedSize(horizontal: false, vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
    private func tile(_ name: String, _ detail: String, _ icon: String, action: @escaping () -> Void) -> some View {
        ModTile(name: name, detail: detail, icon: icon, busy: downloader.busy, action: action)
    }
}
private struct ModTile: View {
    @EnvironmentObject var store: LauncherStore
    let name: String, detail: String, icon: String, busy: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(store.accent).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(store.font(13, .semibold)).lineLimit(1)
                    Text(detail).font(store.font(11)).foregroundStyle(.white.opacity(0.74)).lineLimit(detail.contains("\n") ? 2 : 1)
                }
                Spacer(minLength: 0)
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).disabled(busy).opacity(busy ? 0.5 : 1)
    }
}

// MARK: - Sky

struct SkyPanel: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: GameShaderController
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) { Label("Sky changer", systemImage: "moon.stars").font(store.font(20, .bold)); UnderWorks() }
                Text("Pick a sky, then press Build and open Roblox at the top.").font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                SkyChoices()
                Toggle("Also cover the sky in games that bring their own", isOn: Binding(get: { store.liveSky }, set: { store.setLiveSky($0) })).tint(store.accent).font(store.font(13))
                if store.liveSky, store.mods.sky != nil || store.packSky, !controller.message.isEmpty { Text(controller.message).font(store.font(12, .semibold)).foregroundStyle(store.accent) }
                Text("Games with Roblox's built-in sky get yours from the copy, so build again after you change it. Many games, like RIVALS, download a sky of their own, and only the game can really replace that. For those, Nova finds the game's sky pictures on your Mac and paints yours exactly where they show, clouds included. This part isn't finished: the old sky can flash while you move, and in some games yours doesn't show at all. It needs Screen Recording permission.")
                    .fixedSize(horizontal: false, vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}

/// Marks a part of Nova that isn't finished.
struct UnderWorks: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        Label("Under works", systemImage: "hammer.fill").font(store.font(11, .bold)).foregroundStyle(.black).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4).background(.yellow, in: Capsule())
    }
}

/// The skies to pick from, on the Skies page and in the HUD.
struct SkyChoices: View {
    @EnvironmentObject var store: LauncherStore
    var small = false
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: small ? 120 : 165, maximum: 260), spacing: small ? 8 : 12, alignment: .top)], spacing: small ? 8 : 12) {
            tile(nil, on: store.mods.sky == nil)
            ForEach(RobloxSky.allCases) { sky in tile(sky, on: store.mods.sky == sky.rawValue) }
        }
    }
    private func tile(_ sky: RobloxSky?, on: Bool) -> some View {
        Button { store.setSky(sky) } label: {
            VStack(alignment: .leading, spacing: small ? 4 : 8) {
                SkyPreview(sky: sky, height: small ? 56 : 100)
                Text(sky?.name ?? (store.packSky ? "From your mod" : "Roblox's own")).font(store.font(small ? 12 : 14, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(small ? 6 : 10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? store.accent : .white.opacity(0.08), lineWidth: on ? 2 : 1))
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct SkyPreview: View {
    let sky: RobloxSky?, height: CGFloat
    @MainActor private static var made: [RobloxSky: CGImage] = [:]
    @State private var image: CGImage?
    var body: some View {
        LinearGradient(colors: [Color(hex: "#3E7FD6"), Color(hex: "#A9D8F5")], startPoint: .top, endPoint: .bottom).opacity(sky == nil ? 1 : 0.2).frame(height: height)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .task {
                guard let sky, image == nil else { return }
                if Self.made[sky] == nil { Self.made[sky] = await Task.detached { RobloxSkyGPU.shared?.preview(sky) }.value }
                image = Self.made[sky]
            }
    }
}

// MARK: - FPS mode

struct FPSPanel: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { store.mods.fpsMode == true }, set: { store.setFPSMode($0) })) {
                    Label("FPS mode", systemImage: "gauge.with.dots.needle.67percent").font(store.font(20, .bold))
                }.tint(store.accent)
                Text("Makes Roblox simpler so it can run faster: flat plastic, studs and water, blurry textures, no grass, less detail far away and the lowest graphics level. Then build the copy.")
                    .fixedSize(horizontal: false, vertical: true).font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                Text("Turning it on turns off game shaders and drawing the sky over the game, because they cost frames. Pictures that a game's maker added stay, just blurrier. Roblox decides which of these settings it follows, and it can change that in an update.")
                    .fixedSize(horizontal: false, vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
}

// MARK: - Crosshair

/// Keeps a crosshair on the middle of the game in a click-through window. It only draws. It never aims, clicks or reads the game.
@MainActor
final class CrosshairController {
    private weak var store: LauncherStore?
    private var timer: Timer?, panel: NSPanel?, drawn: (Crosshair, CGFloat)?
    private var stage = RobloxStage(), lastLook = Date.distantPast
    private static let side = 80
    init(store: LauncherStore) { self.store = store }
    func refresh() {
        guard store?.crosshair.enabled == true else { stop(); return }
        if timer == nil {
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            timer = t; RunLoop.main.add(t, forMode: .common)
        }
        tick()
    }
    func stop() { timer?.invalidate(); timer = nil; hide() }
    private func hide() { panel?.orderOut(nil); panel = nil; drawn = nil }
    private func tick() {
        guard timer != nil else { return }
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer", let window = RobloxWindow.largest(of: [app.processIdentifier]) else { hide(); return }
        if Date().timeIntervalSince(lastLook) > 3 { stage.look(); lastLook = Date() }
        let now = stage.read()
        guard now == nil || now == "UGCGame" else { hide(); return }
        show(over: window.bounds)
    }
    /// The middle of the game's picture, which starts below the title bar unless Roblox fills the screen.
    static func middle(of window: CGRect, screens: [CGRect]) -> CGPoint {
        CGPoint(x: window.midX, y: window.minY + (window.height - RobloxWindow.bar(window, screens: screens)) / 2)
    }
    func show(over window: CGRect) {
        guard let store else { return }
        let look = store.crosshair.look, side = CGFloat(Self.side), middle = Self.middle(of: window, screens: NSScreen.screens.map(\.frame))
        let scale = (NSScreen.screens.first { $0.frame.contains(middle) } ?? NSScreen.main)?.backingScaleFactor ?? 2
        let y = middle.y + store.crosshair.nudge
        let frame = CGRect(x: ((middle.x - side / 2) * scale).rounded() / scale, y: ((y - side / 2) * scale).rounded() / scale, width: side, height: side)
        if panel == nil {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let view = NSView(frame: CGRect(origin: .zero, size: frame.size)); view.wantsLayer = true; p.contentView = view
            p.orderFrontRegardless(); panel = p
        }
        if panel?.frame != frame { panel?.setFrame(frame, display: true) }
        if drawn?.0 != look || drawn?.1 != scale {
            panel?.contentView?.layer?.contentsScale = scale
            panel?.contentView?.layer?.contents = look.image(side: Self.side, scale: scale); drawn = (look, scale)
        }
    }
}

struct CrosshairPanel: View {
    @EnvironmentObject var store: LauncherStore
    private func look<T>(_ key: WritableKeyPath<Crosshair, T>) -> Binding<T> {
        Binding(get: { store.crosshair.look[keyPath: key] }, set: { value in store.setCrosshair { $0.look[keyPath: key] = value } })
    }
    var body: some View {
        let mine = store.crosshair.look
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(get: { store.crosshair.enabled }, set: { on in store.setCrosshair { $0.enabled = on } })) {
                    Label("Crosshair", systemImage: "scope").font(store.font(20, .bold))
                }.tint(store.accent)
                Text("Shows a crosshair in the middle of your game. It works right away in every game, and you don't need to build a copy.")
                    .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                CrosshairShapes()
                HexEditor(label: "Color", value: look(\.color))
                SettingSlider(label: "Size", value: look(\.size), range: 6...60, format: { "\(Int($0))" })
                SettingSlider(label: "Thickness", value: look(\.thickness), range: 1...8, format: { "\(Int($0.rounded()))" })
                SettingSlider(label: "Move up or down", value: Binding(get: { store.crosshair.nudge }, set: { value in store.setCrosshair { $0.nudge = value.rounded() } }), range: -40...40, format: { "\(Int($0))" })
                Toggle("Black outline", isOn: look(\.outline)).tint(store.accent)
                HStack {
                    NovaButton(title: "Use as cursor too", icon: "cursorarrow") { store.setCursor(mine.png, name: "\(mine.shape.rawValue) crosshair", tip: false) }
                    NovaButton(title: "Use for Shift Lock too", icon: "lock") { store.setShiftLock(mine) }
                    if let locked = store.mods.shiftLock {
                        picture(locked, 40)
                        NovaButton(title: "Undo") { store.setShiftLock(nil) }
                    }
                }
                Text("The cursor and Shift Lock need a built copy. If the crosshair isn't exactly in the middle, use Move up or down. It only shows where the middle is. It doesn't aim for you.")
                    .fixedSize(horizontal: false, vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
        }
    }
    @ViewBuilder private func picture(_ c: Crosshair, _ side: CGFloat) -> some View {
        if let image = c.image(side: 64, scale: 2) { Image(decorative: image, scale: 2).resizable().frame(width: side, height: side) }
    }
}

/// The crosshairs to pick from, on the Cursors page and in the HUD.
struct CrosshairShapes: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 130), spacing: 8)], spacing: 8) {
            ForEach(CrosshairShape.allCases) { shape in
                let on = store.crosshair.look.shape == shape, look = { var c = store.crosshair.look; c.shape = shape; return c }()
                Button { store.setCrosshair { $0.look.shape = shape } } label: {
                    VStack(spacing: 4) {
                        if let image = look.image(side: 64, scale: 2) { Image(decorative: image, scale: 2).resizable().frame(width: 64, height: 64) }
                        Text(shape.rawValue).font(store.font(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }.padding(6).frame(maxWidth: .infinity).background(Color(hex: "#55707C").opacity(0.55), in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(on ? store.accent : .white.opacity(0.08), lineWidth: on ? 2 : 1))
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: - Cursor

struct CursorPanel: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: store.modBinding(\.cursorEnabled)) { Label("Roblox cursor", systemImage: "cursorarrow").font(store.font(20, .bold)) }.tint(store.accent)
                Text("Pick a cursor, then press Build and open Roblox above.").font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                CursorChoices()
                HStack(spacing: 14) {
                    ColorPicker("Arrow color", selection: Binding(get: { Color(hex: store.mods.cursorColor) }, set: {
                        guard let hex = $0.hexString else { return }
                        store.modBinding(\.cursorColor).wrappedValue = hex; store.setCursor(nil)
                    }), supportsOpacity: false).fixedSize()
                    NovaButton(title: "Choose PNG", icon: "photo") { store.importRobloxAsset("cursor") }
                }
                HStack(spacing: 14) {
                    if let raw = try? store.mods.cursorData ?? RobloxModBuilder.cursorPNG(store.mods.cursorColor), let ready = try? RobloxModBuilder.cursorAt64(raw, tip: store.mods.cursorTip), let image = NSImage(data: ready) {
                        Image(nsImage: image).resizable().interpolation(.none).frame(width: 128, height: 128)
                            .overlay { Circle().fill(Color(hex: "#FF2D2D")).frame(width: 6, height: 6).padding(1.5).background(Color.white, in: Circle()) }
                            .background(Color(hex: "#55707C").opacity(0.55), in: RoundedRectangle(cornerRadius: 11)).accessibilityLabel("The cursor, with a red dot where it clicks")
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.mods.cursorPresetName ?? (store.mods.cursorData == nil ? "Colored arrow" : "Your PNG")).font(store.font(14, .bold))
                            Toggle("Click with the tip", isOn: Binding(get: { store.mods.cursorTip ?? RobloxModBuilder.hasTip(raw) }, set: { store.modBinding(\.cursorTip).wrappedValue = $0 })).tint(store.accent)
                            Text("The red dot is the spot that clicks. It isn't in the real cursor. Turn this off if your cursor should click with its middle.")
                                .fixedSize(horizontal: false, vertical: true).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
                        }
                    }
                }
            }
        }
    }
}

/// The cursors that come with Nova, on the Cursors page and in the HUD.
struct CursorChoices: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 130), spacing: 8)], spacing: 8) {
            tile("Colored arrow", try? RobloxModBuilder.cursorPNG(store.mods.cursorColor), on: store.mods.cursorData == nil) { store.setCursor(nil) }
            ForEach(BuiltInAssets.cursors) { item in
                tile(item.name, try? BuiltInAssets.data(item.file), on: store.mods.cursorPresetName == item.name) { store.chooseBuiltIn("Cursors", item.id) }
            }
        }
    }
    private func tile(_ name: String, _ data: Data?, on: Bool, action: @escaping () -> Void) -> some View {
        let on = on && store.mods.cursorEnabled
        return Button(action: action) {
            VStack(spacing: 4) {
                if let image = data.flatMap(NSImage.init(data:)) { Image(nsImage: image).resizable().frame(width: 48, height: 48) }
                Text(name).font(store.font(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(6).frame(maxWidth: .infinity).background(Color(hex: "#55707C").opacity(0.55), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(on ? store.accent : .white.opacity(0.08), lineWidth: on ? 2 : 1))
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
