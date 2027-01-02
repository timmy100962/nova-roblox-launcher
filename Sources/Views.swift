import SwiftUI
import AppKit

struct Sidebar: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        VStack(alignment: .leading,spacing: 0) {
            HStack(spacing: 12) {
                BrandMark(size: 43)
                VStack(alignment: .leading,spacing: 1) {
                    Text("NOVA").font(.system(size: 23,weight: .heavy,design: .rounded)).tracking(2.5)
                    Text("LAUNCHER").font(.system(size: 9,weight: .semibold,design: .monospaced)).tracking(2.2).foregroundStyle(.white.opacity(0.74))
                }
            }.padding(.horizontal,18).padding(.top,18).padding(.bottom,24)
            Eyebrow(text: "Workspace").padding(.horizontal,23).padding(.bottom,12)
            ScrollView(.vertical,showsIndicators: false) {
              VStack(spacing: 5) {
                ForEach(Section.allCases) { item in
                    Button {
                        store.navigate(item)
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: item.icon).font(.system(size: 16,weight: .medium)).frame(width: 22)
                            Text(item.rawValue).font(store.font(14,store.section == item ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer()
                            if item == .social { ChatBadge(alerts: store.chatAlerts) }
                            if store.section == item {
                                Circle().fill(store.accent).frame(width: 6,height: 6)
                                    .shadow(color: store.accent,radius: 5)
                            }
                        }
                        .foregroundStyle(store.section == item ? .white : .white.opacity(0.82))
                        .padding(.horizontal,14).frame(height: 43)
                        .background {
                            if store.section == item { Capsule().fill(store.accent.opacity(0.42)).novaRim(Capsule()) }
                        }
                        .contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
              }
            }.padding(.horizontal,12)
            Spacer(minLength: 8)
            VStack(alignment: .leading,spacing: 9) {
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: "#52E3AE")).frame(width: 7,height: 7)
                    Text("LOCAL WORKSPACE").font(.system(size: 9,weight: .semibold,design: .monospaced)).tracking(0.7)
                }.foregroundStyle(.white.opacity(0.78))
                Text("Preferences stay on this Mac.")
                    .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                Text("NOVA  /  3.10").font(.system(size: 9,weight: .medium,design: .monospaced))
                    .tracking(1).foregroundStyle(store.accent.opacity(0.75))
            }
            .padding(14).frame(maxWidth: .infinity,alignment: .leading)
            .background(.black.opacity(0.16),in: RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal,10).padding(.bottom,10)
        }
        .frame(width: 211)
        .frame(maxHeight: .infinity)
        .novaGlass(RoundedRectangle(cornerRadius: 28)).padding([.leading,.bottom],10)
    }
}

struct LibraryView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var query = ""
    @State private var filter = "All"
    @State private var remove: GameEntry?
    @FocusState private var searchFocused: Bool
    private var games: [GameEntry] {
        var result = store.state.games
        if filter == "Favorites" { result = result.filter(\.favorite) }
        if filter == "Recent" {
            result = result.filter { $0.lastLaunched != nil }.sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { result = result.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.placeID.contains(q) } }
        return result
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 23) {
                LaunchHero()
                VStack(alignment: .leading,spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Game collection").font(store.font(23,.bold)).tracking(-0.6)
                        Text("\(store.state.games.count)").font(.system(size: 11,weight: .bold,design: .monospaced))
                            .padding(.horizontal,8).padding(.vertical,4)
                            .background(store.accent.opacity(0.17),in: Capsule()).foregroundStyle(store.accent)
                        Spacer()
                        RoundIcon(icon: "plus",label: "Add game") { store.showAdd = true }
                    }
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            ForEach(["All","Favorites","Recent"],id: \.self) { name in
                                Button { filter = name } label: {
                                    Text(name).font(store.font(12,.semibold))
                                        .padding(.horizontal,12).padding(.vertical,7)
                                        .background(filter == name ? store.accent.opacity(0.45) : .clear,in: Capsule())
                                        .foregroundStyle(.white.opacity(filter == name ? 1 : 0.72))
                                }.buttonStyle(.plain)
                            }
                        }
                        .padding(3).background(.black.opacity(0.24),in: Capsule())
                        Spacer(minLength: 4)
                        HStack(spacing: 7) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.74))
                            TextField("Search games",text: $query).textFieldStyle(.plain).font(store.font(13))
                                .focused($searchFocused)
                            if !query.isEmpty {
                                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal,11).padding(.vertical,9).frame(width: 185)
                        .background(.black.opacity(0.24),in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                    }
                    if games.isEmpty {
                        Panel {
                            VStack(alignment: .leading,spacing: 8) {
                                Image(systemName: filter == "Recent" ? "clock" : "square.grid.2x2")
                                    .font(.system(size: 25)).foregroundStyle(store.accent)
                                Text(filter == "Recent" ? "No games played yet" : "No games found")
                                    .font(store.font(17,.semibold))
                                Text("Try another filter or add a game using its Roblox link.")
                                    .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                                NovaButton(title: "Add a game",icon: "plus") { store.showAdd = true }.padding(.top,4)
                            }
                        }
                    } else {
                        if store.appearance.collection == .list {
                            LazyVStack(spacing: store.appearance.compact ? 7 : 13) {
                                ForEach(games) { game in GameListRow(game: game) { remove = game } }
                            }
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: store.appearance.compact ? 170 : 210,maximum: 380),spacing: 14,alignment: .top)],spacing: 14) {
                                ForEach(games) { game in GameCard(game: game) { remove = game } }
                            }
                        }
                    }
                }
            }.padding(.horizontal,28).padding(.top,8).padding(.bottom,30)
        }
        .onChange(of: store.focusSearch) { _, value in
            if value { searchFocused = true; store.focusSearch = false }
        }
        .alert("Remove game?",isPresented: Binding(get: { remove != nil },set: { if !$0 { remove = nil } })) {
            Button("Cancel",role: .cancel) { remove = nil }
            Button("Remove",role: .destructive) {
                if let remove { store.deleteGame(remove) }; remove = nil
            }
        } message: { Text("Remove \(remove?.name ?? "this game") from your launcher?") }
    }
}

struct GameEditor: View {
    @EnvironmentObject var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    let game: GameEntry?
    @State private var title: String
    @State private var link: String
    @State private var privateLink: String
    @State private var error = ""
    init(game: GameEntry? = nil) {
        self.game = game
        _title = State(initialValue: game?.name ?? "")
        _link = State(initialValue: game?.pageURL.absoluteString ?? "")
        _privateLink = State(initialValue: game?.privateLink ?? "")
    }
    var body: some View {
        VStack(alignment: .leading,spacing: 17) {
            Eyebrow(text: "Game library")
            Text(game == nil ? "Add a game" : "Edit game").font(store.font(25,.bold))
            Text("Save a Roblox experience to your launch deck.")
                .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
            field("Game name",text: $title,placeholder: "Optional display name")
            field("Roblox game link or place ID",text: $link,placeholder: "https://www.roblox.com/games/…")
            field("Private server link · optional",text: $privateLink,placeholder: "https://www.roblox.com/share?…")
            if !error.isEmpty { Text(error).font(store.font(12)).foregroundStyle(Color(hex: "#FF8D90")) }
            HStack {
                Spacer()
                NovaButton(title: "Cancel") { dismiss() }
                NovaButton(title: "Save game",icon: "checkmark",primary: true) { save() }
            }
        }
        .padding(24).frame(width: 440).background(store.surface).foregroundStyle(.white)
    }
    private func field(_ label: String,text: Binding<String>,placeholder: String) -> some View {
        VStack(alignment: .leading,spacing: 6) {
            Text(label).font(store.font(12,.semibold)).foregroundStyle(.white.opacity(0.75))
            TextField(placeholder,text: text).textFieldStyle(.nova)
        }
    }
    private func save() {
        guard let id = RobloxLinks.placeID(link) else { error = "Enter a valid Roblox game link or numeric place ID."; return }
        var privateValue = privateLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if privateValue.isEmpty && RobloxLinks.privateURL(link) != nil { privateValue = link }
        if !privateValue.isEmpty && RobloxLinks.privateURL(privateValue) == nil {
            error = "Use a Roblox private-server link."; return
        }
        if store.saveGame(id: game?.id,name: title,placeID: id,privateLink: privateValue.isEmpty ? nil : privateValue) {
            dismiss()
        } else { error = "This game may already be in your library." }
    }
}

struct HexEditor: View {
    @EnvironmentObject var store: LauncherStore
    var label: String
    @Binding var value: String
    @State private var draft = ""
    private var color: Binding<Color> {
        Binding(get: { Color(hex: value) },set: { if let hex = $0.hexString { value = hex; draft = hex } })
    }
    var body: some View {
        HStack(spacing: 10) {
            ColorPicker("",selection: color,supportsOpacity: false).labelsHidden().frame(width: 32)
            Text(label).font(store.font(13,.medium))
            Spacer(minLength: 4)
            TextField("HEX",text: $draft).textFieldStyle(.plain)
                .font(.system(size: 11,weight: .medium,design: .monospaced))
                .padding(7).frame(width: 72)
                .background(.black.opacity(0.19),in: RoundedRectangle(cornerRadius: 7))
                .onSubmit(commit)
                .onChange(of: value) { _, newValue in draft = newValue }
                .onAppear { draft = value }
                .onChange(of: draft) { _, text in
                    if let normalized = HexColor.normalize(text), normalized != value { value = normalized }
                }
        }
    }
    private func commit() { draft = HexColor.normalize(draft) ?? value; value = draft }
}

struct SettingSlider: View {
    @EnvironmentObject var store: LauncherStore
    var label: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var format: (Double) -> String = { "\(Int($0))" }
    var body: some View {
        VStack(alignment: .leading,spacing: 7) {
            HStack {
                Text(label).font(store.font(13,.medium))
                Spacer()
                Text(format(value)).font(.system(size: 11,weight: .semibold,design: .monospaced)).foregroundStyle(store.accent)
            }
            Slider(value: $value,in: range).tint(store.accent)
        }
    }
}

struct ThemeStudio: View {
    @EnvironmentObject var store: LauncherStore
    @State private var saveName = ""
    @State private var saving = false
    @State private var reset = false
    private static let fonts = NSFontManager.shared.availableFonts.sorted()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 18) {
                HStack {
                    Eyebrow(text: "Preset gallery")
                    Spacer()
                    NovaButton(title: "Import",icon: "square.and.arrow.down") { store.importTheme() }
                    NovaButton(title: "Export",icon: "square.and.arrow.up") { store.exportTheme() }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130),spacing: 10)],spacing: 10) {
                    ForEach(LauncherTheme.builtIns + store.state.presets) { preset in
                        PresetCard(preset: preset)
                    }
                }
                HStack {
                    NovaButton(title: "Save current preset",icon: "plus",primary: true) { saveName = ""; saving = true }
                    NovaButton(title: "Reset theme",icon: "arrow.counterclockwise") { reset = true }
                }
                ShaderPresetGallery()
                FontGallery()
                LazyVGrid(columns: [GridItem(.flexible(),alignment: .top),GridItem(.flexible(),alignment: .top)],alignment: .leading,spacing: 15) {
                    Panel {
                        VStack(alignment: .leading,spacing: 15) {
                            Label("Color system",systemImage: "paintpalette").font(store.font(17,.bold))
                            HexEditor(label: "Accent",value: $store.state.theme.accent)
                            HexEditor(label: "Secondary",value: $store.state.theme.secondary)
                            HexEditor(label: "Background",value: $store.state.theme.background)
                            HexEditor(label: "Surface",value: $store.state.theme.surface)
                            HStack {
                                NovaButton(title: "Image",icon: "photo") { store.importImage(cursor: false) }
                                if store.theme.backgroundImage != nil {
                                    NovaButton(title: "Clear") { store.state.theme.backgroundImage = nil }
                                }
                            }
                        }
                    }
                    Panel {
                        VStack(alignment: .leading,spacing: 15) {
                            Label("Visual effects",systemImage: "sparkles").font(store.font(17,.bold))
                            Picker("Background shader", selection: Binding(get: { store.theme.shader ?? .aurora }, set: { store.state.theme.shader = $0 })) {
                                ForEach(ShaderMode.allCases) { Text($0.rawValue).tag($0) }
                            }
                            Toggle("Animate effects",isOn: $store.state.theme.animated).tint(store.accent)
                            SettingSlider(label: "Glow intensity",value: $store.state.theme.glow,range: 0...1) { "\(Int($0*100))%" }
                            SettingSlider(label: "Particle count",value: $store.state.theme.particles,range: 0...80)
                            Toggle("Low-power mode",isOn: $store.state.theme.lowPower).tint(store.accent)
                        }
                    }
                    Panel {
                        VStack(alignment: .leading,spacing: 15) {
                            Label("Typography",systemImage: "textformat").font(store.font(17,.bold))
                            Picker("Font",selection: $store.state.theme.fontName) {
                                Text("System").tag("System")
                                ForEach(store.state.importedFonts.keys.filter { !Self.fonts.contains($0) }.sorted() + Self.fonts.filter { $0 != "System" },id: \.self) { Text($0).tag($0) }
                            }
                            .labelsHidden().frame(maxWidth: .infinity)
                            NovaButton(title: "Import font",icon: "textformat") { store.importFont() }
                            SettingSlider(label: "Text scale",value: $store.state.theme.fontScale,range: 0.85...1.35) { "\(Int($0*100))%" }
                            Text("Nova  /  Ready to play").font(store.font(18,.semibold)).foregroundStyle(store.secondary)
                        }
                    }
                }
            }.padding(28)
        }
        .sheet(isPresented: $saving) {
            VStack(alignment: .leading,spacing: 14) {
                Text("Save theme preset").font(store.font(21,.bold))
                TextField("Preset name",text: $saveName).textFieldStyle(.nova)
                HStack {
                    Spacer()
                    NovaButton(title: "Cancel") { saving = false }
                    NovaButton(title: "Save",primary: true) { store.savePreset(name: saveName); saving = false }
                        .disabled(saveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(24).frame(width: 340).background(store.surface).foregroundStyle(.white)
        }
        .alert("Reset theme?",isPresented: $reset) {
            Button("Cancel",role: .cancel) {}
            Button("Reset",role: .destructive) { store.resetTheme() }
        } message: { Text("Your game library and saved presets will stay intact.") }
    }
}

struct PresetCard: View {
    @EnvironmentObject var store: LauncherStore
    var preset: LauncherTheme
    private var saved: Bool { store.state.presets.contains { $0.id == preset.id } }
    var body: some View {
        Button { store.apply(preset) } label: {
            VStack(alignment: .leading,spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    LinearGradient(colors: [Color(hex: preset.accent),Color(hex: preset.secondary),Color(hex: preset.background)],startPoint: .topLeading,endPoint: .bottomTrailing)
                    NovaMark().fill(.white.opacity(0.75)).frame(width: 32,height: 32).padding(9)
                }.frame(height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
                Text(preset.name).font(store.font(12,.semibold)).lineLimit(1)
            }.padding(9).background(store.surface,in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08)))
        }.buttonStyle(.plain)
        .contextMenu {
            Button("Apply") { store.apply(preset) }
            Button("Export…") { store.exportTheme(preset) }
            if saved { Button("Delete preset",role: .destructive) { store.deletePreset(preset.id) } }
        }
    }
}

struct CursorLab: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 16) {
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Eyebrow(text: "Live preview")
                        Text("Move your pointer around this panel.")
                            .font(store.font(15,.semibold))
                        ZStack {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(LinearGradient(colors: [store.accent.opacity(0.20),store.background,store.secondary.opacity(0.14)],startPoint: .topLeading,endPoint: .bottomTrailing))
                            Image(systemName: "cursorarrow.motionlines")
                                .font(.system(size: 38,weight: .light)).foregroundStyle(store.accent.opacity(0.70))
                        }.frame(height: 130)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(),alignment: .top),GridItem(.flexible(),alignment: .top)],spacing: 15) {
                    Panel {
                        VStack(alignment: .leading,spacing: 15) {
                            Label("Pointer",systemImage: "cursorarrow").font(store.font(17,.bold))
                            Toggle("Custom cursor in launcher",isOn: $store.state.theme.cursorEnabled).tint(store.accent)
                            Picker("Shape",selection: $store.state.theme.cursorStyle) {
                                ForEach(CursorStyle.allCases) { Text($0.rawValue).tag($0) }
                            }
                            NovaButton(title: "Import PNG",icon: "photo") { store.importImage(cursor: true) }
                            SettingSlider(label: "Cursor size",value: $store.state.theme.cursorSize,range: 16...64) { "\(Int($0)) pt" }
                            SettingSlider(label: "Hotspot X",value: $store.state.theme.hotspotX,range: 0...1) { "\(Int($0*100))%" }
                            SettingSlider(label: "Hotspot Y",value: $store.state.theme.hotspotY,range: 0...1) { "\(Int($0*100))%" }
                        }
                    }
                    Panel {
                        VStack(alignment: .leading,spacing: 15) {
                            Label("Pointer effects",systemImage: "sparkles").font(store.font(17,.bold))
                            Toggle("Glowing trail",isOn: $store.state.theme.cursorTrail).tint(store.accent)
                            Toggle("Rainbow cursor",isOn: $store.state.theme.rainbowCursor).tint(store.accent)
                            Toggle("Click ripples",isOn: $store.state.theme.clickRipples).tint(store.accent)
                            Text("Cursor customization only applies inside Nova Launcher.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        }
                    }
                }
            }.padding(28)
        }
    }
}

struct PreferencesView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var reset = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 16) {
                UpdateNote(updates: store.updates)
                Panel {
                    VStack(alignment: .leading,spacing: 16) {
                        Label("Experience",systemImage: "slider.horizontal.3").font(store.font(17,.bold))
                        Toggle("Show Roblox game thumbnails",isOn: $store.state.showThumbnails).tint(store.accent)
                        Text("Thumbnails are fetched from Roblox when visible. Turn this off to use generated artwork.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        Toggle("Chat notifications",isOn: Binding(get: { store.state.chatAlerts != false },set: { store.state.chatAlerts = $0 })).tint(store.accent)
                        Text("Shows a notification for new messages in Nova Chat while Nova is open. The red number on Nova's icon is always there. If you see no notifications, turn them on for Nova in System Settings, under Notifications.")
                            .fixedSize(horizontal: false,vertical: true).font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        Toggle("Let people in Nova Chat join me",isOn: Binding(get: { store.state.shareGame != false },set: { store.state.shareGame = $0 ? nil : false; store.chatAlerts.share() })).tint(store.accent)
                        Text("Everyone in Nova Chat sees which game you're in and gets a Join button next to your name when you're in a public server. Private servers are never shown. This only works while you're signed in to Nova Chat.")
                            .fixedSize(horizontal: false,vertical: true).font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        Toggle("Tell me when there is a new Nova",isOn: Binding(get: { store.state.updateChecks != false },set: { store.state.updateChecks = $0 ? nil : false; store.updates.tick() })).tint(store.accent)
                        Text("Nova asks GitHub when it opens and every six hours. It never installs anything by itself.")
                            .fixedSize(horizontal: false,vertical: true).font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        Toggle("Menu sounds",isOn: $store.state.theme.sounds).tint(store.accent)
                        SettingSlider(label: "Sound volume",value: $store.state.theme.volume,range: 0...1) { "\(Int($0*100))%" }
                        NovaButton(title: "Preview sound",icon: "speaker.wave.2") {
                            if store.theme.sounds { store.sound() } else { store.notify("Enable menu sounds first.") }
                        }
                        Toggle("Startup animation",isOn: $store.state.theme.intro).tint(store.accent)
                        Toggle("Low-power mode",isOn: $store.state.theme.lowPower).tint(store.accent)
                    }
                }
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Label("About Nova",systemImage: "info.circle").font(store.font(17,.bold))
                        Text("Nova Launcher 3.10 · Independent macOS launcher")
                            .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                        Text("Nova opens games using Roblox links and the official Roblox client. Your library and themes are stored locally.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        NovaButton(title: "Reset preferences",icon: "arrow.counterclockwise") { reset = true }
                    }
                }
            }.padding(28)
        }
        .alert("Reset preferences?",isPresented: $reset) {
            Button("Cancel",role: .cancel) {}
            Button("Reset",role: .destructive) {
                store.state.theme = .violet; store.state.showThumbnails = true
                store.notify("Preferences reset. Your games are kept.")
            }
        } message: { Text("This restores the default theme and thumbnail setting.") }
    }
}
