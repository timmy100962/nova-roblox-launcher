import SwiftUI
import AppKit

@main
struct NovaLauncherApp: App {
    @StateObject private var store = LauncherStore()
    var body: some Scene {
        WindowGroup("Nova Launcher") {
            NovaRoot()
                .environmentObject(store)
                .frame(minWidth: 940, minHeight: 630)
                .preferredColorScheme(.dark)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    store.circleWalk.stop(); store.gameOverlay.closeChat(); store.gameOverlay.stop(); store.gameShaders.stop(); store.crosshairs.stop(); store.openings.stop(); store.fakeVerify.stop(); store.statsOverlay.stop(); store.clips.stop(); store.manyRobloxes.stop(); store.zoom.stop(); store.music.stop(); store.discord.stop(); store.useLook(for: nil); store.chatAlerts.stop(); store.modDownloader.clean(); store.screenHelper.close(); store.saveNow()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add Game…") { store.showAdd = true }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Search Library") { store.navigate(.library); store.focusSearch = true }.keyboardShortcut("f")
            }
            CommandMenu("Workspace") {
                Button("Home") { store.navigate(.home) }
                Button("Social") { store.navigate(.social) }
                Button("Library") { store.navigate(.library) }.keyboardShortcut("1")
                Button("Roblox Mods") { store.navigate(.mods) }.keyboardShortcut("2")
                Button("Skies") { store.navigate(.skies) }
                Button("Cursors") { store.navigate(.cursors) }
                Button("Shaders") { store.navigate(.shaders) }
                Button("Extras") { store.navigate(.extras) }
                Button("Theme Studio") { store.navigate(.themes) }.keyboardShortcut("3")
                Button("Cursor Lab") { store.navigate(.cursor) }.keyboardShortcut("4")
                Button("Appearance") { store.navigate(.appearance) }.keyboardShortcut("6")
                Button("Servers") { store.navigate(.servers) }.keyboardShortcut("7")
                Button("Guide") { store.navigate(.guide) }.keyboardShortcut("8")
                Button("AI Guess") { store.navigate(.ai) }
                Button("Daily Games") { store.navigate(.daily) }
                Button("AFK Circle") { store.navigate(.circle) }
                Button("Game HUD") { store.navigate(.hud) }.keyboardShortcut("9")
                Button("Settings") { store.navigate(.settings) }.keyboardShortcut("5")
            }
        }
    }
}

struct NovaRoot: View {
    @EnvironmentObject var store: LauncherStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var intro = false
    @State private var didAppear = false
    var body: some View {
        ZStack {
            // Home can have its own background. It fills the window, so the glass sidebar floats on it too.
            if store.section == .home, let home = store.state.homeAppearance { CustomBackdrop(appearance: home).ignoresSafeArea() }
            else { WorkspaceBackdrop().ignoresSafeArea() }
            HStack(spacing: 0) {
                if store.appearance.navigation == .sidebar { Sidebar() }
                else if store.appearance.navigation == .rail { IconRail() }
                VStack(spacing: 0) {
                    if store.appearance.navigation == .top { TopNavigation() }
                    header
                    Group {
                        switch store.section {
                        case .home: NovaHomeView()
                        case .social: SocialHub()
                        case .library: LibraryView()
                        case .servers: ServerBrowser()
                        case .hud: GameHUDStudio()
                        case .ai: AIGuessStudio()
                        case .daily: DailyGamesView()
                        case .circle: CircleWalkView()
                        case .appearance: AppearanceStudio()
                        case .guide: GuideView()
                        case .mods: RobloxModsView()
                        case .skies: SkiesView()
                        case .cursors: CursorsView()
                        case .shaders: ShadersView()
                        case .extras: ExtrasView()
                        case .themes: ThemeStudio()
                        case .cursor: CursorLab()
                        case .settings: PreferencesView()
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if intro {
                ZStack {
                    store.background.ignoresSafeArea()
                    VStack(spacing: 18) {
                        BrandMark(size: 75)
                        Text("NOVA LAUNCHER").font(.system(size: 15,weight: .heavy,design: .monospaced)).tracking(3)
                    }
                }.transition(.opacity).allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white).toggleStyle(.switch).controlSize(.large).tint(store.accent)
        .overlay(alignment: .bottom) {
            if let notice = store.notice {
                HStack(spacing: 9) {
                    Image(systemName: "info.circle.fill").foregroundStyle(store.accent)
                    Text(notice).font(store.font(13,.medium))
                }.padding(.horizontal,16).padding(.vertical,11)
                    .novaGlass(Capsule())
                    .padding(.bottom,18).allowsHitTesting(false)
            }
        }
        .overlay { SeasonLayer() }
        .overlay { CursorOverlay(theme: store.theme).allowsHitTesting(false) }
        .sheet(isPresented: $store.showAdd) { GameEditor().environmentObject(store) }
        .sheet(item: $store.editingGame) { game in GameEditor(game: game).environmentObject(store) }
        .onAppear {
            guard !didAppear else { return }; didAppear = true
            store.gameOverlay.refresh(); store.gameShaders.refresh(); store.crosshairs.refresh(); store.gameWatch.start(); store.openings.refresh(); store.fakeVerify.refresh(); store.statsOverlay.refresh(); store.clips.refresh(); store.manyRobloxes.refresh(); store.zoom.refresh(); store.music.refresh(); store.discord.refresh(); store.chatAlerts.start()
            Task { await store.modDownloader.getFonts() }
            if store.theme.intro && !reduceMotion && !store.theme.lowPower {
                intro = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                    withAnimation(.easeOut(duration: 0.25)) { intro = false }
                }
            }
        }
    }
    private var header: some View {
        HStack(alignment: .bottom,spacing: 10) {
            VStack(alignment: .leading,spacing: 5) {
                Eyebrow(text: "Nova workspace / \(store.section.rawValue)")
                Text(store.section.rawValue).font(store.font(30,.bold)).tracking(-1)
                Text(store.section.subtitle).font(store.font(13)).foregroundStyle(.white.opacity(0.74))
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(Color(hex: "#52E3AE")).frame(width: 6,height: 6)
                Text("LOCAL").font(.system(size: 10,weight: .semibold,design: .monospaced)).tracking(1)
            }
            .foregroundStyle(.white.opacity(0.74))
            .padding(.horizontal,11).padding(.vertical,7)
            .novaButtonGlass(Capsule())
        }
        .padding(.horizontal,28).padding(.top,store.appearance.navigation == .top ? 14 : 22).padding(.bottom,17)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
    }
}
