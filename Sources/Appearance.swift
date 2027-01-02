import SwiftUI
import AppKit
import AVKit
import UniformTypeIdentifiers

extension LauncherStore {
    var mediaDirectory: URL { directory.appendingPathComponent("AppearanceMedia", isDirectory: true) }
    func mediaURL(_ name: String?) -> URL? {
        guard let name, name == (name as NSString).lastPathComponent,
              !name.contains(".."), !name.isEmpty else { return nil }
        return mediaDirectory.appendingPathComponent(name)
    }
    func importBackdrop(video: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = video ? [.mpeg4Movie, .quickTimeMovie] : [.png, .jpeg, .heic]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let source = panel.url else { return nil }
        do {
            let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= (video ? 150_000_000 : 20_000_000) else {
                notify(video ? "Choose a video under 150 MB." : "Choose an image under 20 MB."); return nil
            }
            if !video && NSImage(contentsOf: source) == nil { notify("Could not open that image."); return nil }
            try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
            let name = UUID().uuidString + "." + source.pathExtension.lowercased()
            try FileManager.default.copyItem(at: source, to: mediaDirectory.appendingPathComponent(name))
            return name
        } catch { notify("Could not copy the background file."); return nil }
    }
}

struct LoopingVideo: NSViewRepresentable {
    let url: URL
    final class Coordinator {
        var player: AVQueuePlayer?
        var loop: AVPlayerLooper?
        var url: URL?
        func stop() {
            player?.pause(); loop = nil; player?.removeAllItems(); player = nil; url = nil
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspectFill
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        let c = context.coordinator
        guard c.url != url else { return }
        c.stop()
        let player = AVQueuePlayer()
        player.isMuted = true
        c.loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        c.player = player; c.url = url; view.player = player; player.play()
    }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        coordinator.stop(); view.player = nil
    }
}

struct CustomBackdrop: View {
    @EnvironmentObject var store: LauncherStore
    let appearance: LauncherAppearance
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color(hex: appearance.color)
                switch appearance.backgroundKind {
                case .gradient:
                    LinearGradient(colors: [Color(hex: appearance.color), Color(hex: appearance.secondColor)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                case .image:
                    if let url = store.mediaURL(appearance.mediaFile), let image = NSImage(contentsOf: url) {
                        Image(nsImage: image).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height).clipped()
                    }
                case .video:
                    if let url = store.mediaURL(appearance.mediaFile) {
                        LoopingVideo(url: url).frame(width: g.size.width, height: g.size.height).clipped()
                    }
                default: EmptyView()
                }
                Color.black.opacity(appearance.dim)
            }.frame(width: g.size.width, height: g.size.height).clipped()
        }.allowsHitTesting(false)
    }
}

struct WorkspacePreview: View {
    let appearance: LauncherAppearance
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        GeometryReader { g in
            ZStack {
                if appearance.backgroundKind == .theme {
                    LinearGradient(colors: [store.background, store.accent.opacity(0.6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                } else { CustomBackdrop(appearance: appearance) }
                VStack(spacing: 9) {
                    if appearance.navigation == .top {
                        HStack(spacing: 7) {
                            Circle().fill(store.accent).frame(width: 15,height: 15)
                            ForEach(0..<5) { i in
                                Capsule().fill(i == 0 ? store.accent : .white.opacity(0.25)).frame(width: 34,height: 6)
                            }
                            Spacer()
                        }.padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                    }
                    HStack(spacing: 10) {
                        if appearance.navigation == .rail {
                            VStack(spacing: 7) {
                                Circle().fill(store.accent).frame(width: 12,height: 12)
                                ForEach(0..<4) { i in
                                    VStack(spacing: 3) {
                                        RoundedRectangle(cornerRadius: 2).fill(i == 0 ? store.accent : .white.opacity(0.3))
                                            .frame(width: 12,height: 8)
                                        Capsule().fill(.white.opacity(0.3)).frame(width: 21,height: 3)
                                    }
                                }
                                Spacer(minLength: 0)
                            }.padding(7).frame(width: 38).background(.regularMaterial,in: RoundedRectangle(cornerRadius: 7))
                        }
                        if appearance.navigation == .sidebar {
                            VStack(alignment: .leading, spacing: 10) {
                                Circle().fill(store.accent).frame(width: 18,height: 18)
                                ForEach(0..<5) { i in
                                    Capsule().fill(i == 0 ? store.accent : .white.opacity(0.26)).frame(width: 40,height: 5)
                                }
                                Spacer(minLength: 0)
                            }.padding(10).frame(width: 65)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                        }
                        VStack(alignment: .leading, spacing: 9) {
                            Capsule().fill(.white.opacity(0.85)).frame(width: 80,height: 9)
                            if appearance.collection == .cards {
                                HStack(spacing: appearance.compact ? 5 : 9) {
                                    ForEach(0..<3) { i in
                                        VStack(alignment: .leading,spacing: 5) {
                                            RoundedRectangle(cornerRadius: 5)
                                                .fill(LinearGradient(colors: [i == 0 ? store.accent : store.secondary.opacity(0.7), .white.opacity(0.13)],startPoint: .topLeading,endPoint: .bottomTrailing))
                                                .frame(height: 39)
                                            Capsule().fill(.white.opacity(0.65)).frame(width: 28,height: 4)
                                            Capsule().fill(store.accent).frame(width: 22,height: 7)
                                        }.padding(6).frame(maxWidth: .infinity,alignment: .leading)
                                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
                                    }
                                }
                            } else {
                                ForEach(0..<3) { _ in
                                    HStack(spacing: 7) {
                                        RoundedRectangle(cornerRadius: 4).fill(store.accent.opacity(0.65)).frame(width: 24,height: 18)
                                        Capsule().fill(.white.opacity(0.5)).frame(width: 50,height: 5)
                                        Spacer()
                                    }.padding(4).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                            Spacer(minLength: 0)
                        }.padding(10).frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .topLeading)
                            .background(.ultraThinMaterial,in: RoundedRectangle(cornerRadius: 9))
                    }
                }.padding(12)
            }.frame(width: g.size.width, height: g.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.22)))
        }.frame(height: 190)
    }
}

struct AppearanceStudio: View {
    @EnvironmentObject var store: LauncherStore
    @State private var draft = LauncherAppearance()
    @State private var loaded = false
    @State private var imported: Set<String> = []
    private var canApply: Bool {
        guard draft.backgroundKind == .image || draft.backgroundKind == .video else { return true }
        guard let url = store.mediaURL(draft.mediaFile), FileManager.default.fileExists(atPath: url.path) else { return false }
        let ext = url.pathExtension.lowercased()
        return draft.backgroundKind == .video ? ["mp4","mov","m4v"].contains(ext) : ["png","jpg","jpeg","heic","heif"].contains(ext)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Panel {
                    VStack(alignment: .leading,spacing: 13) {
                        Label("Live workspace preview",systemImage: "eye").font(store.font(20,.bold))
                        WorkspacePreview(appearance: draft)
                        Text("This preview changes as you edit. Apply to update Nova’s window.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        HStack {
                            NovaButton(title: "Apply appearance",icon: "checkmark",primary: true) {
                                store.state.appearance = draft
                                store.notify("Appearance applied.")
                            }.disabled(!canApply)
                            NovaButton(title: "Reset draft",icon: "arrow.counterclockwise") { draft = LauncherAppearance() }
                        }
                    }
                }
                Panel {
                    VStack(alignment: .leading,spacing: 14) {
                        Label("Layout",systemImage: "rectangle.on.rectangle").font(store.font(18,.bold))
                        Picker("Navigation",selection: $draft.navigation) {
                            ForEach(LauncherLayout.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        Picker("Game collection",selection: $draft.collection) {
                            ForEach(CollectionLayout.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        Toggle("Compact cards and rows",isOn: $draft.compact).tint(store.accent)
                    }
                }
                Panel {
                    VStack(alignment: .leading,spacing: 14) {
                        Label("Window background",systemImage: "photo.on.rectangle").font(store.font(18,.bold))
                        Picker("Background",selection: $draft.backgroundKind) {
                            ForEach(BackgroundKind.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.menu)
                        if draft.backgroundKind != .theme {
                            HexEditor(label: "Background color",value: $draft.color)
                        }
                        if draft.backgroundKind == .gradient {
                            HexEditor(label: "Second color",value: $draft.secondColor)
                        }
                        if draft.backgroundKind == .image || draft.backgroundKind == .video {
                            if !canApply { Text("Choose a matching local file to apply this background.").font(store.font(12)).foregroundStyle(.white.opacity(0.74)) }
                            NovaButton(title: draft.mediaFile == nil ? "Choose local file" : "Change local file",icon: "folder") {
                                if let name = store.importBackdrop(video: draft.backgroundKind == .video) {
                                    imported.insert(name); draft.mediaFile = name
                                }
                            }
                            if let file = draft.mediaFile { Text(file).font(store.font(11)).foregroundStyle(.white.opacity(0.74)).lineLimit(1) }
                            Text("Files are copied to Nova’s local settings folder. Videos loop silently.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        }
                        if draft.backgroundKind != .theme {
                            SettingSlider(label: "Dark overlay",value: $draft.dim,range: 0...0.8,format: { "\(Int($0 * 100))%" })
                        }
                    }
                }
            }.padding(28)
        }
        .onAppear { if !loaded { draft = store.appearance; loaded = true } }
        .onDisappear {
            for file in imported where file != store.appearance.mediaFile {
                if let url = store.mediaURL(file) { try? FileManager.default.removeItem(at: url) }
            }
            imported.removeAll()
        }
    }
}

struct TopNavigation: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        ScrollView(.horizontal,showsIndicators: false) {
            HStack(spacing: 8) {
                BrandMark(size: 32).padding(.trailing,8)
                ForEach(Section.allCases) { section in
                    Button { store.navigate(section) } label: {
                        Label(section.rawValue,systemImage: section.icon)
                            .font(store.font(12,.semibold)).padding(.horizontal,10).padding(.vertical,8)
                            .background(store.section == section ? store.accent.opacity(0.45) : .clear,in: Capsule())
                            .overlay(alignment: .topTrailing) { if section == .social { ChatBadge(alerts: store.chatAlerts) } }
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,12).padding(.vertical,8)
        }.clipShape(Capsule()).novaGlass(Capsule()).padding(.horizontal,16).padding(.top,6)
    }
}

struct GameListRow: View {
    @EnvironmentObject var store: LauncherStore
    let game: GameEntry
    let onRemove: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            GameArtwork(placeID: game.placeID).frame(width: store.appearance.compact ? 48 : 68,height: store.appearance.compact ? 48 : 68)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading,spacing: 4) {
                Text(game.name).font(store.font(16,.bold))
                Text("Place \(game.placeID)").font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            }
            Spacer()
            RoundIcon(icon: game.favorite ? "star.fill" : "star",label: "Toggle favorite") { store.toggleFavorite(game) }
            NovaButton(title: "Play",icon: "play.fill",primary: true) { store.launch(game) }
            Menu {
                Button("Edit") { store.editingGame = game }
                Button("Remove",role: .destructive,action: onRemove)
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
        }.padding(12).novaGlass(RoundedRectangle(cornerRadius: 22))
    }
}

struct IconRail: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        VStack(spacing: 12) {
            BrandMark(size: 36).padding(.top,14)
            ScrollView(.vertical,showsIndicators: false) {
                VStack(spacing: 7) {
                    ForEach(Section.allCases) { item in
                        Button { store.navigate(item) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: item.icon).font(.system(size: 18,weight: .medium))
                                Text(item.rawValue).font(.custom("NovaDotMatrix",size: 9))
                                    .lineLimit(1).minimumScaleFactor(0.65)
                            }.frame(width: 72,height: 49)
                                .foregroundStyle(store.section == item ? store.accent : .white.opacity(0.72))
                                .background(store.section == item ? store.accent.opacity(0.18) : .clear,
                                            in: RoundedRectangle(cornerRadius: 16))
                                .overlay(alignment: .topTrailing) { if item == .social { ChatBadge(alerts: store.chatAlerts).padding(.trailing,10) } }
                        }.buttonStyle(.plain).help(item.rawValue)
                    }
                }
            }.padding(.bottom,12)
        }.frame(width: 86).frame(maxHeight: .infinity)
            .novaGlass(RoundedRectangle(cornerRadius: 26)).padding([.leading,.bottom],10)
    }
}
