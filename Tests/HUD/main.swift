import AVFoundation
import AppKit
import SwiftUI

// Every spot on the closed HUD's arrow has to open it. Its border once swallowed clicks on the middle row.
guard ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil else { fatalError("Run ./test.sh. This test changes settings, so it needs its own empty ones.") }
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    let store = LauncherStore(), hud = store.gameOverlay, size = CGSize(width: 156, height: 42)
    let panel = NSPanel(contentRect: CGRect(origin: CGPoint(x: -3000, y: 100), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    hud.expanded = false
    panel.contentView = NSHostingView(rootView: GameHUDPanel(controller: hud).environmentObject(store))
    panel.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    var dead: [CGFloat] = []
    for y in stride(from: CGFloat(4), through: 38, by: 1) {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(NSEvent.mouseEvent(with: kind, location: CGPoint(x: 135, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        if !hud.expanded { dead.append(y) }
        hud.expanded = false
        panel.setContentSize(size)
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    guard dead.isEmpty else { fatalError("The HUD arrow ignores clicks at \(dead)") }
    print("Passed HUD arrow checks.")

    // Dragging the top bar moves the HUD, saves the place, and picking a corner puts it back.
    let game = CGRect(x: -3000, y: 100, width: 1200, height: 800)
    hud.show(over: game)
    let own = NSApp.windows.first { $0 !== panel && $0 is NSPanel }!
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let start = own.frame.origin
    for (kind, point) in [(NSEvent.EventType.leftMouseDown, CGPoint(x: 60, y: 21)), (.leftMouseDragged, CGPoint(x: -140, y: -129)), (.leftMouseUp, CGPoint(x: 60, y: 21))] {
        own.sendEvent(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: own.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    let end = own.frame.origin
    guard abs(end.x - start.x + 200) < 1, abs(end.y - start.y + 150) < 1, store.hud.spot != nil else { fatalError("Dragging moved the HUD from \(start) to \(end)") }
    hud.expanded = true
    guard game.contains(own.frame), own.frame.width == 400 else { fatalError("The opened HUD leaves the game: \(own.frame)") }
    hud.expanded = false
    store.hudCorner.wrappedValue = .topRight
    hud.show(over: game)
    guard own.frame.origin == start, store.hud.spot == nil else { fatalError("Picking a corner didn't put the HUD back") }
    hud.stop()
    print("Passed HUD drag checks.")

    // The crosshair sits on the middle of the game's picture, below the title bar, or on the middle of the screen in fullscreen.
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    guard CrosshairController.middle(of: CGRect(x: 100, y: 50, width: 800, height: 628), screens: [screen]) == CGPoint(x: 500, y: 350),
          CrosshairController.middle(of: screen, screens: [screen]) == CGPoint(x: 720, y: 450) else { fatalError("The crosshair isn't on the middle of the game") }
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    store.setCrosshair { $0.nudge = 5 }
    store.crosshairs.show(over: game)
    guard let cross = NSApp.windows.first(where: { !before.contains(ObjectIdentifier($0)) }), cross.ignoresMouseEvents, cross.contentView?.layer?.contents != nil,
          abs(cross.frame.midX - game.midX) <= 0.5, abs(cross.frame.midY - 5 - CrosshairController.middle(of: game, screens: []).y) <= 0.5 else { fatalError("The crosshair window is missing or in the wrong place") }
    store.crosshairs.stop()
    guard !cross.isVisible else { fatalError("The crosshair stays after turning it off") }

    // Nova's button sits under Me on the Roblox home page. Me ends 393 points below the top of the window there.
    let roblox = CGRect(x: 0, y: 50, width: 1440, height: 786)
    guard let place = GameOverlayController.underMe(roblox, screens: [screen]), roblox.contains(place), place.maxX <= 63, roblox.maxY - place.maxY > 393, roblox.maxY - place.minY < 700,
          GameOverlayController.underMe(screen, screens: [screen])!.maxY == screen.maxY - (roblox.maxY - place.maxY) + 28,
          GameOverlayController.underMe(CGRect(x: 0, y: 0, width: 700, height: 786), screens: [screen]) == nil else { fatalError("The button isn't under Me") }
    let old = Set(NSApp.windows.map(ObjectIdentifier.init))
    func added() -> [NSWindow] { NSApp.windows.filter { !old.contains(ObjectIdentifier($0)) && $0.isVisible } }
    hud.showHomeButton(over: roblox.offsetBy(dx: -4000, dy: 0))
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    guard let side = added().first, added().count == 1, side.frame.size == place.size else { fatalError("The button under Me is missing") }
    var pressed = 0
    panel.setContentSize(place.size)
    panel.contentView = NSHostingView(rootView: RobloxSideButton { pressed += 1 })
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    for y in [6.0, 27, 48] { for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        panel.sendEvent(NSEvent.mouseEvent(with: kind, location: CGPoint(x: 30, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    } }
    guard pressed == 3 else { fatalError("The button under Me ignores clicks: \(pressed) of 3") }
    hud.showHomeButton(over: nil)
    guard added().isEmpty else { fatalError("The button stays after leaving the home page") }
    print("Passed home page button checks.")

    // Chat is a round button next to the HUD. A press opens the chat right there, a drag moves it, and it goes away with the HUD.
    store.state.socialOrigin = "https://novatestnovatestnova.supabase.co"; store.state.socialPublishableKey = "sb_publishable_" + String(repeating: "a", count: 30) // Not the real server.
    func press(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat, by move: CGPoint = .zero) {
        for (kind, point) in [(NSEvent.EventType.leftMouseDown, CGPoint(x: x, y: y)), (.leftMouseDragged, CGPoint(x: x + move.x, y: y + move.y)), (.leftMouseUp, CGPoint(x: x, y: y))] {
            window.sendEvent(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }
    hud.show(over: game); RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    guard added().count == 2, let main = added().first(where: { $0.frame.width == 156 }), let chat = added().first(where: { $0.frame.size == CGSize(width: 42, height: 42) }), chat is HUDPanel, chat.canBecomeKey, !chat.canBecomeMain,
          chat.frame.maxX == main.frame.minX - 8, chat.frame.maxY == main.frame.maxY else { fatalError("The chat button isn't next to the HUD: \(added().map(\.frame))") }
    press(chat, 21, 21)
    guard hud.chatOpen, chat.frame.size == CGSize(width: 340, height: 480), game.contains(chat.frame), chat.frame.maxX == main.frame.minX - 8, chat.frame.maxY == main.frame.maxY else { fatalError("The chat doesn't open next to the HUD: \(chat.frame)") }
    hud.expanded = true
    guard !chat.frame.intersects(main.frame), game.contains(chat.frame) else { fatalError("The open HUD covers the chat") }
    hud.expanded = false
    let was = chat.frame.origin
    press(chat, 100, 461, by: CGPoint(x: -200, y: -150))
    guard hud.chatOpen, abs(chat.frame.minX - was.x + 200) < 1, abs(chat.frame.minY - was.y + 150) < 1, store.hud.chatSpot != nil else { fatalError("Dragging the chat moved it from \(was) to \(chat.frame.origin)") }
    press(chat, 100, 461)
    guard !hud.chatOpen, chat.isVisible, chat.frame.width == 42 else { fatalError("The chat doesn't close into its button") }
    store.hudBinding(\.chatSpot).wrappedValue = nil; hud.show(over: game)
    guard chat.frame.maxX == main.frame.minX - 8 else { fatalError("The chat button doesn't go back next to the HUD") }
    store.hudBinding(\.chatButton).wrappedValue = false; hud.show(over: game)
    guard added().count == 1 else { fatalError("The chat button stays after turning it off") }
    hud.toggleChat()
    guard hud.chatOpen, added().count == 2 else { fatalError("Chat in the HUD doesn't open the chat") }
    hud.stop()
    guard added().isEmpty, !hud.chatOpen else { fatalError("The chat stays without the HUD") }
    print("Passed chat window checks.")

    // A crosshair used as the cursor clicks with its middle, and picking a normal cursor goes back to the tip.
    store.setCursor(Crosshair(shape: .dot).png, name: "Dot crosshair", tip: false)
    guard store.mods.cursorEnabled, store.mods.cursorTip == false, store.mods.cursorPresetName == "Dot crosshair" else { fatalError("The crosshair isn't the cursor") }
    store.setCursor(nil)
    guard store.mods.cursorTip == nil, store.mods.cursorData == nil else { fatalError("The old click point stays") }
    store.state.robloxMods = nil

    // FPS mode and shaders don't mix, and a downloaded sky or cursor replaces the built-in one.
    store.state.gameShader = GameShaderPreferences(shader: .shadows); store.setFPSMode(true)
    guard store.mods.fpsMode == true, store.gameShader.shader == .off, !store.liveSky else { fatalError("FPS mode leaves the shader or the live sky on") }
    store.setFPSMode(false)
    guard store.liveSky else { fatalError("The sky stays switched off after FPS mode") }
    store.setFPSMode(true); store.state.liveSky = false
    store.setSky(.galaxy)
    guard store.liveSky else { fatalError("A picked sky isn't shown") }
    store.setShiftLock(Crosshair())
    store.use(RobloxPack(id: UUID().uuidString, name: "x", files: ["PlatformContent/pc/textures/sky/sky512_ft.tex"]))
    guard store.mods.sky == nil, store.mods.shiftLock != nil, store.mods.packIDs.count == 1 else { fatalError("A downloaded sky doesn't replace the built-in one") }
    store.state.robloxMods = nil
    // Two downloaded skies: turning one on turns the other off, and the switch also beats a built-in sky.
    let packed = FileManager.default.temporaryDirectory.appendingPathComponent("two-skies-\(UUID().uuidString)")
    let skies = try! ["Aurora", "Sunset"].map { name -> RobloxPack in
        for side in RobloxSky.faces {
            let file = packed.appendingPathComponent("\(name)/\(RobloxSky.path(side))"); try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Crosshair().png!.write(to: file)
        }
        return try RobloxPacks.importFolder(packed.appendingPathComponent(name), directory: store.directory, credit: "Skies by x · gamebanana.com/mods/566572")
    }
    store.use(skies[0]); store.use(skies[1])
    guard store.mods.packIDs == [skies[1].id] else { fatalError("Two downloaded skies are on") }
    store.setSky(.galaxy); store.togglePack(skies[0].id, enabled: true)
    guard store.mods.packIDs == [skies[0].id], store.mods.sky == nil else { fatalError("The switch doesn't show the downloaded sky") }
    store.togglePack(skies[0].id, enabled: false)
    guard store.mods.packIDs.isEmpty, skies[0].page == 566572 else { fatalError("A downloaded sky can't be turned off, or its page is lost") }
    skies.forEach { store.removePack($0.id) }; try? FileManager.default.removeItem(at: packed)
    store.state.robloxMods = nil
    print("Passed crosshair and mod choice checks.")

    // The helper's talk with Claude, with Claude played by canned replies.
    func use(_ id: String, _ name: String, _ input: [String: Any] = [:]) -> [String: Any] {
        ["type": "tool_use", "id": id, "name": name, "toolset_name": "computer", "input": input]
    }
    func talk(_ replies: [[String: Any]], yes: Bool = true, failing: HelperStep? = nil) -> (did: [HelperStep], asked: [[HelperStep]], sent: [[[String: Any]]], said: [String], error: String?) {
        var did: [HelperStep] = [], asked: [[HelperStep]] = [], sent: [[[String: Any]]] = [], said: [String] = [], error: String?, left = replies, done = false
        Task { @MainActor in
            do {
                try await HelperTalk(send: { sent.append($0["messages"] as! [[String: Any]]); return left.removeFirst() }, look: { "picture" },
                                     approve: { asked.append($0); return yes }, run: { did.append($0); if $0 == failing { throw AIError.message("That's a password box.") } },
                                     say: { said.append($0) }).start("search for cats", model: "claude-haiku-5-5")
            } catch let e { error = e.localizedDescription }
            done = true
        }
        let limit = Date().addingTimeInterval(5)
        while !done, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard done else { fatalError("The helper never finished") }
        return (did, asked, sent, said, error)
    }
    let click = HelperStep.click(CGPoint(x: 5, y: 6), count: 1, right: false, holding: []), typing = HelperStep.type("cats"), second = HelperStep.click(CGPoint(x: 7, y: 8), count: 1, right: false, holding: [])
    let batch: [String: Any] = ["stop_reason": "tool_use", "content": [["type": "thinking", "thinking": "", "signature": "s"], ["type": "text", "text": "Searching."],
        use("a", "left_click", ["coordinate": [5, 6]]), use("b", "type", ["text": "cats"]), use("c", "left_click", ["coordinate": [7, 8]]), use("d", "screenshot")]]
    let finish: [String: Any] = ["stop_reason": "end_turn", "content": [["type": "text", "text": "All done."]]]
    func results(_ messages: [[String: Any]]) -> [[String: Any]] { messages.last!["content"] as! [[String: Any]] }
    let good = talk([batch, finish])
    guard good.did == [click, typing, second], good.asked == [[click, typing], [second]], good.said == ["Searching.", "All done."], good.error == nil else { fatalError("A normal job went wrong: \(good)") }
    let answers = results(good.sent[1])
    guard answers.map({ $0["tool_use_id"] as? String }) == ["a", "b", "c", "d"], answers.allSatisfy({ $0["toolset_name"] as? String == "computer" && $0["is_error"] == nil }),
          (good.sent[1][1]["content"] as! [[String: Any]]).count == 6, good.sent[1].count == 3 else { fatalError("Claude got the wrong answers: \(answers)") }
    let no = talk([batch], yes: false)
    guard no.did.isEmpty, no.sent.count == 1 else { fatalError("The helper acted without a yes") }
    let failed = talk([batch, finish], failing: typing), after = results(failed.sent[1])
    guard failed.did == [click, typing], after[0]["is_error"] == nil, after[1]["content"] as? String == "That's a password box.",
          after[2]["content"] as? String == "Not executed: an earlier computer action in this turn failed.", after[3]["is_error"] as? Bool == true else { fatalError("The helper kept going after a failed step") }
    let odd = talk([["stop_reason": "tool_use", "content": [use("a", "left_mouse_down")]], finish])
    guard odd.did.isEmpty, odd.asked.isEmpty, results(odd.sent[1])[0]["is_error"] as? Bool == true else { fatalError("An unknown step was not refused") }
    guard talk([["stop_reason": "refusal", "content": []]]).error != nil, talk([["stop_reason": "max_tokens", "content": [use("a", "type", ["text": "x"])]]]).did.isEmpty else { fatalError("A cut off or refused reply was used") }
    let forever = talk(Array(repeating: ["stop_reason": "tool_use", "content": [use("a", "screenshot")]], count: 40))
    guard forever.sent.count == HelperTalk.limit, forever.error != nil else { fatalError("The helper never stops by itself") }
    print("Passed screen helper checks.")
}

// The saved chat login is read off the main thread. A Keychain password pop-up once froze Nova before its window opened.
MainActor.assumeIsolated {
    var token: String?
    Task { @MainActor in token = await SocialKeychain.read(URL(string: "https://nova-test.invalid")!) }
    let limit = Date().addingTimeInterval(5)
    while token == nil, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    guard token == "" else { fatalError("The chat login was not read") }
    print("Passed chat login checks.")
}

// A font comes as a TTF, an OTF or the zip it was downloaded in. Zips once ended in "Nova found nothing in here".
MainActor.assumeIsolated {
    let store = LauncherStore(), downloader = ModDownloader(store: store), fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("NovaFontTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: folder) }
    let real = URL(fileURLWithPath: "Resources/Presets/Fonts/Open/LilitaOne.ttf"), inside = folder.appendingPathComponent("in")
    try! fm.createDirectory(at: inside, withIntermediateDirectories: true)
    try! fm.copyItem(at: real, to: inside.appendingPathComponent("Lilita.ttf"))
    try! Data("not a font".utf8).write(to: inside.appendingPathComponent("Lilita Bold.otf"))
    try! Data("free".utf8).write(to: inside.appendingPathComponent("license.txt"))
    func zip(_ from: URL, _ name: String) -> URL { let to = folder.appendingPathComponent(name); _ = try! RobloxModBuilder.run("/usr/bin/ditto", ["-c", "-k", from.path, to.path]); return to }
    @MainActor func open(_ file: URL) { downloader.openLocal(file); let limit = Date().addingTimeInterval(10); while downloader.busy, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
    let count = store.fonts.count
    open(zip(inside, "lilita.zip"))
    guard downloader.installed, !downloader.failed, store.mods.fontEnabled, store.mods.fontData == (try! Data(contentsOf: real)), store.mods.fontExtension == "ttf" else { fatalError("A zipped font was not used: \(downloader.message)") }
    guard store.fonts.count == count + 1, store.fonts[0].name == "Lilita One", NSFont(name: store.fonts[0].font, size: 12) != nil else { fatalError("The font is not in the gallery: \(store.fonts[0])") }
    open(real)
    guard downloader.installed, store.fonts.count == count + 1 else { fatalError("The same font was added twice") }
    try! fm.removeItem(at: inside.appendingPathComponent("Lilita.ttf"))
    open(zip(inside, "broken.zip"))
    guard downloader.failed, !downloader.installed, store.fonts.count == count + 1 else { fatalError("A broken font was taken") }
    try! fm.removeItem(at: inside.appendingPathComponent("Lilita Bold.otf"))
    open(zip(inside, "none.zip"))
    guard downloader.failed, downloader.message.contains("fonts") else { fatalError("An empty download says: \(downloader.message)") }
    store.chooseBuiltIn("Fonts", store.fonts[0].id)
    guard !store.modBuildFailed, store.mods.fontLabel == "Lilita One" else { fatalError("Your font can't be picked again") }
    // Every copy of Nova gets the fonts from DaFont by itself. No internet needed here: a pretend site hands out the same zip each time.
    let picked = store.mods.fontLabel, kept = store.state.importedFonts
    store.state.importedFonts["Starborn"] = "kept.ttf"; store.state.importedFonts["LilitaOne"] = nil
    var asked: [String] = [], finished = false
    Task { @MainActor in
        await downloader.getFonts { tip, file in
            asked.append(tip.id)
            if tip.id == "minecraftia" { throw RobloxModError.message("DaFont can't find this file.") }
            try fm.copyItem(at: folder.appendingPathComponent("lilita.zip"), to: file)
        }
        finished = true
    }
    let limit = Date().addingTimeInterval(20)
    while !finished, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    guard finished, asked == FontTip.all.map(\.id).filter({ $0 != "starborn" }) else { fatalError("Only the missing fonts should be fetched, and all of them: \(asked)") }
    guard store.state.importedFonts["LilitaOne"] != nil, store.mods.fontLabel == picked, !downloader.installed, !downloader.busy else { fatalError("Fetching fonts changed your pick or kept nothing") }
    guard let tip = store.fonts.first(where: { $0.added == "Starborn" }), tip.name == "Starborn", tip.detail.contains("personal use") else { fatalError("A font from DaFont doesn't say it's for personal use") }
    store.state.importedFonts = kept
    print("Passed own font checks.")
}

// Which game you're in, from Roblox's log. Joining from Roblox itself once counted for nothing, so invites were for the last game you started in Nova.
MainActor.assumeIsolated {
    let fm = FileManager.default, logs = fm.temporaryDirectory.appendingPathComponent("NovaWatchTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: logs) }
    try! fm.createDirectory(at: logs, withIntermediateDirectories: true)
    let log = logs.appendingPathComponent("0.751_20261231T045826Z_Player_AAAAA_last.log"), first = "b529252d-3b78-4fea-9e82-907d6a97b2f9", second = "e1647fc0-73ba-4da8-8cc9-3dcebded85ad", third = "f22f332d-7183-4a72-9694-5ed670f54a07"
    fm.createFile(atPath: log.path, contents: nil)
    func add(_ text: String) { let h = try! FileHandle(forWritingTo: log); h.seekToEndOfFile(); h.write(Data(text.utf8)); try! h.close() }
    func line(_ time: String, _ text: String) -> String { "2026-12-31T\(time)Z,46.6,f634e240,6 \(text)\n" }
    func join(_ time: String, _ server: String, _ place: String) -> String { line(time, "[FLog::Output] ! Joining game '\(server)' place \(place) at 10.190.0.73") }
    func expect(_ ok: Bool, _ what: String) { if !ok { fatalError("Played games: " + what) } }
    let store = LauncherStore(); store.state = LauncherState()
    var asked: [String] = [], online = true
    @MainActor func make() -> GameWatch {
        GameWatch(store: store, games: RobloxGames(log: RobloxStage(folder: logs))) { place in
            asked.append(place); if !online { throw URLError(.notConnectedToInternet) }
            return place == "777" ? RobloxPlace(root: "700", name: "Big Game") : RobloxPlace(root: place, name: "Game \(place)")
        }
    }
    @MainActor func tick(open: Bool = true) { store.gameWatch.tick(open: open); let limit = Date().addingTimeInterval(0.25); while Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
    store.gameWatch = make()
    add(line("04:59:12.607", "[FLog::GameJoinUtil] GameJoinUtil::joinGamePostStandard: URL: https://gamejoin.roblox.com/v1/join-game") + line("04:59:12.610", "[FLog::SingleSurfaceApp] setStage: (stage:UGCGame)") + join("04:59:13.159", first, "555"))
    // Roblox opens itself again, hidden, when you quit it. Then the newest log has no games in it.
    let older = logs.appendingPathComponent("0.751_20261230T205826Z_Player_BBBBB_last.log")
    try! Data("2026-12-30T21:00:00.000Z,46.6,f634e240,6 [FLog::Output] ! Joining game '\(third)' place 333 at 10.190.0.73\n".utf8).write(to: older)
    try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: older.path)
    tick(open: false)
    expect(store.state.games.contains { $0.placeID == "333" && abs($0.lastLaunched!.timeIntervalSince1970 - 1798664400) < 0.01 }, "a game from before Roblox was opened again")
    let game = store.state.games.first { $0.placeID == "555" }
    expect(store.gameWatch.playing == nil && game?.name == "Game 555" && game?.seen == true && game?.favorite == false && abs(game!.lastLaunched!.timeIntervalSince1970 - 1798693153.159) < 0.01, "a game played while Nova was closed: \(String(describing: game))")
    expect(store.socialInvite == ("https://www.roblox.com/games/555", "Game 555"), "after playing, the invite is for that game")
    tick()
    expect(store.gameWatch.playing?.place.name == "Game 555" && store.socialInvite == ("https://www.roblox.com/games/start?placeId=555&gameInstanceId=\(first)", "Game 555"), "the invite goes to the server you're in: \(store.socialInvite)")
    expect(SocialURL.invite(store.socialInvite.link)?.absoluteString == store.socialInvite.link && store.state.lastServer?.serverID == first, "the invite can be opened, and the server is the last one")
    add(line("05:10:00.000", "[FLog::SingleSurfaceApp] setStage: (stage:LuaApp)")); tick(); expect(store.gameWatch.playing == nil, "back on the home page")
    let half = join("05:26:09.787", second, "920587237"); add(String(half.prefix(70))); tick(); expect(store.gameWatch.playing == nil, "half a line is nothing yet")
    add(String(half.dropFirst(70))); tick()
    expect(store.state.games.count == 5 && store.state.games[0].seen == nil && store.state.games[0].lastLaunched != nil && store.gameWatch.playing?.join.server == second, "a game you already had stays yours")
    add(line("05:30:00.000", "[FLog::GameJoinUtil] GameJoinUtil::initiateTeleportToReservedServer: URL: x") + join("05:30:01.000", third, "777")); tick()
    expect(store.socialInvite == ("https://www.roblox.com/games/start?placeId=700", "Big Game") && store.state.lastServer?.serverID == second && store.state.games.contains { $0.placeID == "700" }, "nobody can follow into a reserved server: \(store.socialInvite)")
    add(line("05:40:00.000", "[FLog::GameJoinUtil] GameJoinUtil::joinGamePostPrivateServer: URL: x") + join("05:40:01.000", first, "888")); tick()
    expect(store.socialInvite.link == "https://www.roblox.com/games/start?placeId=888", "a private server stays private")
    add(join("05:50:01.000", second, "999")); online = false; tick(); expect(store.gameWatch.playing == nil && !store.state.games.contains { $0.placeID == "999" }, "without internet it waits")
    let tries = asked.count; tick(); expect(asked.count == tries, "it doesn't keep asking")
    online = true; asked = []; store.state.games.removeAll { $0.placeID == "555" }; store.gameWatch = make(); tick()
    expect(asked == ["999"] && store.gameWatch.playing?.place.root == "999" && !store.state.games.contains { $0.placeID == "555" }, "after a restart only the new game is added, and a removed one stays away: \(asked)")
    for i in 0..<60 { store.played(RobloxJoin(place: "\(1000 + i)", server: first, date: Date(timeIntervalSince1970: 1_800_000_000 + Double(i)), closed: false), RobloxPlace(root: "\(1000 + i)", name: "x")) }
    expect(store.state.games.filter { $0.seen == true }.count == 40 && store.state.games.filter { $0.seen == nil }.count == 3 && store.state.games.contains { $0.placeID == "1059" }, "the oldest games make room, yours stay")
    tick(open: false); expect(store.gameWatch.playing == nil, "Roblox was closed")
    let old = try! JSONDecoder().decode(GameEntry.self, from: Data(#"{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","name":"Old","placeID":"5","favorite":true}"#.utf8)); expect(old.seen == nil, "games saved by older versions still open")
    print("Passed played games checks.")
}

// New chat messages: counted once, shown once, and gone when they're read.
MainActor.assumeIsolated {
    func expect(_ ok: Bool, _ what: String) { if !ok { fatalError("Chat alerts: " + what) } }
    let store = LauncherStore(); store.state = LauncherState()
    var chats: [String: [(id: String, sender: String, body: String)]] = ["global": [("g1", "2", "hi")], "dm": [("d1", "2", "yo")]], asked: [String] = [], shown: [ChatAlerts.News] = [], online = true
    func load(_ path: String) throws -> Data {
        asked.append(path); if !online { throw URLError(.notConnectedToInternet) }
        let room = String(path.split(separator: "?")[1])
        let messages = chats[room]!.enumerated().map { i, m in ["id": m.id, "sender": m.sender, "body": m.body, "created": "2027-01-01T00:00:0\(i)Z"] }
        return try JSONSerialization.data(withJSONObject: ["messages": messages, "people": [["id": "2", "display": "Sam"]]])
    }
    @MainActor func make() -> ChatAlerts { ChatAlerts(store: store, load: { try load($0) }, show: { shown.append($0) }) }
    var alerts = make()
    @MainActor func look(seen: String? = nil) {
        let rooms = [ChatRoom(id: "global", kind: "global", name: "Nova Global", last: chats["global"]!.last?.id), ChatRoom(id: "dm", kind: "dm", last: chats["dm"]!.last?.id)]
        let mark = seen.flatMap { room in chats[room]!.last.map { (room: room, mark: ChatMark(id: $0.id, at: "2027-01-01T00:00:0\(chats[room]!.count - 1)Z")) } }
        let work = alerts.take(rooms, me: "1", seen: mark); var done = false
        Task { await work.value; done = true }
        let limit = Date().addingTimeInterval(5); while !done, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        expect(done, "it got stuck")
    }
    look(); expect(alerts.total == 0 && asked.isEmpty && shown.isEmpty, "what was there before counts as read")
    chats["dm"]! += [("d2", "2", "you there?"), ("d3", "2", "hello")]; look()
    expect(alerts.counts == ["dm": 2] && NSApp.dockTile.badgeLabel == "2", "two new messages: \(alerts.counts)")
    expect(shown == [.init(room: "dm", title: "Sam", place: "", text: "hello")], "one notification with the newest: \(shown)")
    look(); expect(asked.count == 1 && shown.count == 1, "nothing new isn't fetched or shown again")
    chats["global"]!.append(("g2", "1", "mine")); look(); expect(alerts.total == 2 && shown.count == 1, "your own messages don't count")
    chats["global"]!.append(("g3", "2", "gg")); look(); expect(alerts.total == 3 && shown.last?.place == "Nova Global", "the global chat counts too")
    look(seen: "dm"); expect(alerts.counts == ["global": 1], "opening a chat clears its number: \(alerts.counts)")
    shown = []; alerts = make(); look(); expect(alerts.counts == ["global": 1] && shown.isEmpty, "after a restart the number is back, without an old notification")
    look(seen: "global"); expect(alerts.total == 0 && NSApp.dockTile.badgeLabel == nil, "the number goes away")
    online = false; chats["dm"]!.append(("d4", "2", "?")); look(); expect(alerts.total == 0, "no internet"); online = true; look(); expect(alerts.total == 1 && shown.count == 1, "it tries again")
    store.state.chatAlerts = false; chats["dm"]!.append(("d5", "2", "!")); look(); expect(alerts.total == 2 && shown.count == 1, "notifications can be off, and the number stays")
    chats["dm"]!.removeAll { $0.id == "d3" }; chats["dm"]!.append(("d6", "2", ".")); look(); expect(alerts.total > 0, "the message you read last was deleted")
    print("Passed chat alert checks.")
}

// The opening animation: every style draws something, and bad text can't get into the page.
MainActor.assumeIsolated {
    func expect(_ ok: Bool, _ what: String) { if !ok { fatalError("Opening: " + what) } }
    let folder = URL(fileURLWithPath: "Resources/Opening"), script = try! String(contentsOf: folder.appendingPathComponent("opening.js"), encoding: .utf8)
    var theme = LauncherStore().theme; theme.accent = "</script>"
    for style in OpeningStyle.allCases where style != .off {
        let html = OpeningPage.html(style, theme: theme, loop: false, folder: folder)!
        expect(html.contains("\"\(style.rawValue)\"") && script.contains("  \(style.rawValue)(t){") && html.components(separatedBy: "</script>").count == 2 && !html.contains("opening.js\"") && !html.contains("opening.css\""), "\(style.rawValue) is one whole page")
    }
    expect(script.contains("document.title='Playing'"), "the page tells when it starts, which Nova waits for")
    print("Passed opening animation checks.")
}

// Fake Verify: finds the whole name in a picture, and puts the check right after it.
MainActor.assumeIsolated {
    func expect(_ ok: Bool, _ what: String) { if !ok { fatalError("Fake Verify: " + what) } }
    func has(_ name: String, _ line: String) -> String? { NameFinder.range(of: name, in: line).map { String(line[$0]) } }
    expect(has("Nova_Kid01", "@nova_kidO1 online") == "nova_kidO1" && has("lilSam", "Hi, IiISam!") == "IiISam", "letters that look the same")
    expect(has("Sam", "Samuel") == nil && has("Sam", "x_Sam") == nil && has("Sam", "Sam_2") == nil && has("ab", "ab") == nil && has("Sam", "") == nil, "only the whole name")
    let size = CGSize(width: 900, height: 560), image = NSImage(size: size, flipped: true) { _ in
        NSColor(white: 0.1, alpha: 1).setFill(); CGRect(origin: .zero, size: size).fill()
        for (text, y) in [("PretendPlayer", 60.0), ("PretendPlayer2", 90.0), ("Somebody", 120.0)] { (text as NSString).draw(at: CGPoint(x: 650, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white]) }
        return true
    }
    let found = NameFinder.find("PretendPlayer", in: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!), wide = ("PretendPlayer" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold)]).width
    expect(found.count == 1, "your name once, and not someone else's: \(found)")
    let check = FakeVerifyController.badge(beside: found[0], in: size)
    expect(abs(check.minX - 650 - wide) < 12 && abs(size.height - check.midY - 69) < 6 && (12...24).contains(check.width), "the check is right after it: \(check), name ends at \(650 + wide)")
    print("Passed Fake Verify checks.")
}

// Extras: time played, looks for each game, server places, rates and clips.
MainActor.assumeIsolated {
    func expect(_ ok: Bool, _ what: String) { if !ok { fatalError("Extras: " + what) } }
    let store = LauncherStore(); store.state.extras = nil; store.state.playTime = nil
    let id = "11111111-1111-4111-8111-111111111111", playing = GameWatch.Playing(join: RobloxJoin(place: "5", server: id, date: Date(), closed: false), place: RobloxPlace(root: "5", name: "Game 5"))
    expect(PlayTime.text(20) == "Under a minute" && PlayTime.text(240) == "4 min" && PlayTime.text(7500) == "2 h 5 min", "time in words")
    // A whole visit, from the log to the minutes.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nova-extras-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let log = folder.appendingPathComponent("0.1_Player_A_last.log")
    try! "2027-01-02T05:00:00.000Z,1,a,6 [FLog::Output] ! Joining game '\(id)' place 5 at 10.1.2.3\n2027-01-02T05:00:00.100Z,1,a,6 [FLog::Network] UDMUX Address = 128.116.1.2, Port = 57131 | RCC Server Address = 10.1.2.3, Port = 57131\n".write(to: log, atomically: true, encoding: .utf8)
    var games = RobloxGames(log: RobloxStage(folder: folder)); _ = games.read(); expect(games.now?.place == "5" && games.address == "128.116.1.2", "the server's address")
    let more = try! FileHandle(forWritingTo: log); more.seekToEndOfFile(); more.write(Data("2027-01-02T05:01:00.000Z,1,a,6 [FLog::SingleSurfaceApp] setStage: (stage:LuaApp)\n".utf8)); _ = games.read(); expect(games.now == nil && games.address == nil, "no address after you leave")
    expect(["10.1.2.3", "192.168.1.1", "172.20.0.1", "127.0.0.1", "100.70.0.1", "1.2.3", "1.2.3.4.5", "1.2.3.999", "a"].allSatisfy { !ServerPlace.open($0) } && ServerPlace.open("128.116.1.2"), "only addresses on the internet")
    expect(ServerPlace.name(city: "Ashburn", region: "Virginia", country: "US") == "Ashburn, Virginia, United States" && ServerPlace.name(city: "Frankfurt", region: "Hesse", country: "DE") == "Frankfurt, Germany" && ServerPlace.name(city: "x", region: nil, country: nil) == nil, "places in words")
    // Minutes: counted while you're in a game, without the time the Mac slept.
    try! FileManager.default.removeItem(at: log)
    try! "2027-01-02T06:00:00.000Z,1,a,6 [FLog::Output] ! Joining game '\(id)' place 5 at 10.1.2.3\n".write(to: log, atomically: true, encoding: .utf8)
    let watch = GameWatch(store: store, games: RobloxGames(log: RobloxStage(folder: folder)), find: { RobloxPlace(root: $0, name: "Game \($0)") })
    let end = Date().addingTimeInterval(5); while watch.playing == nil, Date() < end { watch.tick(open: true); RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    expect(watch.playing?.place == playing.place, "in the game")
    let start = Date().addingTimeInterval(100); watch.count(at: start, new: watch.playing)
    for i in 1...12 { watch.count(at: start.addingTimeInterval(Double(i) * 3), new: watch.playing) }
    watch.count(at: start.addingTimeInterval(9000), new: watch.playing); watch.count(at: start.addingTimeInterval(9003), new: nil)
    expect(abs((store.state.playTime?["5"] ?? 0) - 39) < 1.5, "the minutes add up: \(store.state.playTime ?? [:])")
    // Looks.
    store.state.gameShader = GameShaderPreferences(); store.useLook(for: "5"); store.state.gameShader = GameShaderPreferences(shader: .moonlight, strength: 1); store.saveLook(playing.place)
    store.useLook(for: nil); expect(store.gameShader.shader == .off, "the normal look comes back"); store.useLook(for: "5"); expect(store.gameShader.shader == .moonlight, "the game's look comes on")
    store.useLook(for: "6"); expect(store.gameShader.shader == .off && store.extras.normal == nil, "another game has the normal look"); store.state.gameShader = GameShaderPreferences(shader: .vivid, strength: 1); store.useLook(for: nil); expect(store.gameShader.shader == .vivid, "without a saved look nothing changes back")
    store.state = try! JSONDecoder().decode(LauncherState.self, from: JSONEncoder().encode(store.state)); expect(store.extras.looks["5"]?.shader.shader == .moonlight, "looks are kept")
    var rate = Rate(); expect(rate.add(10, at: 0) == 0 && rate.add(13, at: 0.5) == 3 && rate.add(15, at: 1) == 5 && rate.add(15, at: 1.6) == 2 && rate.add(15, at: 3) == 0, "how many in a second")
    expect(ManyRobloxes.canOpen(2, pro: false) && !ManyRobloxes.canOpen(3, pro: false) && ManyRobloxes.canOpen(9, pro: true) && !ManyRobloxes.canOpen(10, pro: true), "3 for free and 10 with Pro")
    // Low FPS mode really slows a program down and lets it go again.
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["20"]; try! p.run()
    func priority() -> Int32 { var info = proc_taskinfo(); return proc_pidinfo(p.processIdentifier, PROC_PIDTASKINFO, 0, &info, Int32(MemoryLayout<proc_taskinfo>.size)) > 0 ? info.pti_priority : -1 }
    let normal = priority(); ManyRobloxes.slow(p.processIdentifier, true); let low = priority(); ManyRobloxes.slow(p.processIdentifier, false); let back = priority(); p.terminate()
    expect(low < normal && back == normal, "slower in the back: \(normal), \(low), \(back)")
    // A 40 second recording becomes a clip of the last 30.
    let recorder = try! ClipRecorder(width: 160, height: 90) {}; var pixels: CVPixelBuffer?, format: CMFormatDescription?, silence: CMFormatDescription?
    CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixels); CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels!, formatDescriptionOut: &format)
    var wave = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &wave, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &silence)
    for i in 0..<400 {
        let time = CMTime(value: CMTimeValue(5000 + i), timescale: 10); var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 10), presentationTimeStamp: time, decodeTimeStamp: .invalid), sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels!, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &sample); recorder.add(sample!, sound: false)
        var block: CMBlockBuffer?, tone: CMSampleBuffer?; CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: 38400, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: 38400, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block); CMBlockBufferFillDataBytes(with: 0, blockBuffer: block!, offsetIntoDestination: 0, dataLength: 38400)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: silence!, sampleCount: 4800, presentationTimeStamp: time, packetDescriptions: nil, sampleBufferOut: &tone); recorder.add(tone!, sound: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.008))
    }
    let file = folder.appendingPathComponent("clip.mp4"), until = Date().addingTimeInterval(10); while recorder.buffer.count < 15, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    guard let video = recorder.buffer.video() else { fatalError("Extras: no video was kept") }
    var length = 0.0, tracks = 0, problem = "", done = false
    Task { do { try await ClipBuffer.write(video, to: file); let a = AVURLAsset(url: file); length = try await a.load(.duration).seconds; tracks = try await a.load(.tracks).count } catch { problem = "\(error)" }; done = true }
    while !done, Date() < until.addingTimeInterval(10) { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    recorder.finish(); expect(problem.isEmpty && tracks == 2 && (27...30.5).contains(length), "a clip with sound: \(length) s, \(tracks) tracks, \(recorder.buffer.count) pieces \(problem)")
    try? FileManager.default.removeItem(at: folder); print("Passed extras checks.")
}

// Zoom, seasons, setup codes, music, Discord, parties and the pretend name.
MainActor.assumeIsolated {
    func expect(_ ok: Bool, _ what: String) { if !ok { fatalError("More extras: " + what) } }
    func wait(_ limit: Double = 8, until: () -> Bool) -> Bool { let end = Date().addingTimeInterval(limit); while !until(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }; return until() }
    let store = LauncherStore(); store.state.extras = nil
    func place(_ name: String, _ genre: String?) -> RobloxPlace { RobloxPlace(root: "5", name: name, genre: genre) }
    expect(ZoomController.allowed(place("Adopt Me!", "RPG Roleplay & Avatar Sim")) && !ZoomController.allowed(place("RIVALS", "FPS Shooter Deathmatch Shooter")) && !ZoomController.allowed(place("Gun Game", "Action"))
           && !ZoomController.allowed(place("Unknown", nil)) && !ZoomController.allowed(place("Unknown", "")) && !ZoomController.allowed(nil), "no zoom in shooters or unknown games")
    expect(ZoomController.part(CGSize(width: 800, height: 600), 2) == CGRect(x: 200, y: 150, width: 400, height: 300), "zoom shows the middle")
    func day(_ m: Int, _ d: Int) -> Season? { Season.auto.shown(on: Calendar.current.date(from: DateComponents(year: 2027, month: m, day: d, hour: 12))!) }
    expect(day(12, 25) == .snow && day(1, 2) == .snow && day(1, 11) == nil && day(10, 31) == .halloween && day(2, 14) == .hearts && day(7, 1) == nil && Season.snow.shown() == .snow, "seasons by date")
    // A setup goes out as text and comes back the same. Bad ones are refused or tamed.
    store.state.gameShader = GameShaderPreferences(shader: .vivid, strength: 0.5); var aim = CrosshairPreferences(); aim.enabled = true; aim.look.shape = .heart; store.state.crosshair = aim
    var p = RobloxModProfile(); p.emoji = .ice; p.plainTextures = true; p.fontData = Data("secret font".utf8); store.state.robloxMods = p
    let setup = store.setup, text = setup.text!
    expect(SetupCode(text) == setup && SetupCode("  " + text + "\n") == setup && !String(decoding: try! JSONEncoder().encode(setup), as: UTF8.self).contains("font"), "the code keeps the setup and nothing else")
    let windows = SetupCode("NOVA1-Pc47DsIwDAbgqyCzRqgSsHSDobBwiLSx2lBjV3EiBIi74_Ly5N-yv-QBOviACerHv4OTCFPshwwONCfkPg9QV6vt00GXRG0xvi-QfUsYoM6poAMSGb_QhOYc0afZ6IRkdpdNU1nNarzbwrpykIfYjYyqFh1IyRQZP6C9xiX0ljaV9TrezGjJd-NRCGe3JH3DjMK7lORqQ7zIOdrsIBQsTuQj_z6o6FUswf62CD4jPF8")
    expect(windows?.sky == "blackHole" && windows?.cursor == "neonArrow" && windows?.plain == true && windows?.crosshair?.nudge == 40, "a code from Nova on Windows: \(windows?.summary ?? "none")")
    expect(["", "hello", "NOVA1-", "NOVA1-AAAA", String(text.dropLast(12)), "NOVA1-" + String(repeating: "A", count: 5000)].allSatisfy { SetupCode($0) == nil }, "broken codes are refused")
    var wild = setup; wild.crosshair!.look.size = 9e9; wild.crosshair!.look.color = "nope"; wild.crosshair!.nudge = -1e9; wild.shader!.strength = 77; wild.sky = "../../x"; wild.cursor = "x"
    let tame = SetupCode(wild.text!)!; expect(tame.crosshair!.look.size == 60 && tame.crosshair!.look.color == "#FFFFFF" && tame.crosshair!.nudge == -40 && tame.shader!.strength == 1 && tame.sky == nil && tame.cursor == nil, "wild numbers are pulled back")
    store.state.gameShader = GameShaderPreferences(); store.state.crosshair = nil; var other = RobloxModProfile(); other.fontData = Data("mine".utf8); store.state.robloxMods = other; store.use(setup)
    expect(store.crosshair == aim && store.mods.emoji == .ice && store.mods.plainTextures == true && store.mods.fontData == Data("mine".utf8), "a setup is used, and your own files stay"); store.state.gameShader = GameShaderPreferences(); store.state.crosshair = nil; store.state.robloxMods = nil; store.gameShaders.stop(); store.crosshairs.stop()
    // Music: three very short songs, one of them broken.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nv\(Int.random(in: 1000...9999))"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
    for (name, seconds) in [("1.wav", 0.3), ("3.wav", 30)] {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!, file = try! AVAudioFile(forWriting: folder.appendingPathComponent(name), settings: format.settings), n = AVAudioFrameCount(44100 * seconds), b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!; b.frameLength = n; try! file.write(from: b)
    }
    try! Data("broken".utf8).write(to: folder.appendingPathComponent("2.mp3")); try! Data().write(to: folder.appendingPathComponent("notes.txt"))
    store.music.add([folder]); expect(store.extras.music?.map { ($0 as NSString).lastPathComponent } == ["1.wav", "2.mp3", "3.wav"], "songs from a folder"); store.setExtras { $0.volume = 0 }
    store.music.toggle(); expect(store.music.playing && store.music.title == "1", "music plays"); expect(wait { store.music.title == "3" }, "the next song comes by itself, without the broken one")
    store.music.toggle(); expect(!store.music.playing, "music pauses"); store.music.skip(1); expect(store.music.title == "1", "it starts again at the end"); store.music.clear(); expect(store.extras.music == nil && !store.music.playing, "the list is cleared")
    // Discord, played by a small program in this test.
    let path = folder.appendingPathComponent("discord-ipc-0").path; var address = sockaddr_un(); address.sun_family = sa_family_t(AF_UNIX); withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let server = socket(AF_UNIX, SOCK_STREAM, 0); expect(withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0 && listen(server, 2) == 0, "the pretend Discord listens")
    final class Heard: @unchecked Sendable { private let lock = NSLock(); private var all: [[String: Any]] = []; var gone = false; func add(_ x: [String: Any]?) { lock.withLock { if let x { all.append(x) } else { gone = true } } }; var list: [[String: Any]] { lock.withLock { all } }; var ended: Bool { lock.withLock { gone } } }
    let heard = Heard()
    Thread.detachNewThread {
        let c = accept(server, nil, nil)
        while true {
            var head = [UInt8](repeating: 0, count: 8); guard recv(c, &head, 8, MSG_WAITALL) == 8 else { heard.add(nil); close(c); return }
            let size = Int(head[4]) | Int(head[5]) << 8; var body = [UInt8](repeating: 0, count: size); _ = recv(c, &body, size, MSG_WAITALL); heard.add(try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any])
            let answer = [UInt8](DiscordPipe.frame(1, ["evt": "READY"])); _ = Darwin.send(c, answer, answer.count, 0)
        }
    }
    let playing = GameWatch.Playing(join: RobloxJoin(place: "5", server: "11111111-1111-4111-8111-111111111111", date: Date(timeIntervalSince1970: 1000), closed: false), place: place("Game 5", "RPG"))
    let discord = DiscordStatus(store: store, folder: folder.path); store.state.extras = ExtrasPreferences(discordApp: "123456789012345678"); discord.show(playing)
    expect(wait { heard.list.count == 2 && discord.message == "Discord shows Game 5." }, "Discord hears about the game: \(discord.message)")
    let args = heard.list[1]["args"] as? [String: Any], activity = args?["activity"] as? [String: Any]
    expect(heard.list[0]["client_id"] as? String == "123456789012345678" && activity?["details"] as? String == "Game 5" && (activity?["timestamps"] as? [String: Int])?["start"] == 1_000_000 && !"\(heard.list)".contains("11111111"), "only the game and the time are told")
    discord.show(nil); expect(wait { heard.ended }, "leaving the game takes the status away"); discord.stop(); close(server)
    expect(DiscordStatus.appID("12345") == nil && DiscordStatus.appID("12345678901234567x") == nil && DiscordPipe.open("/nowhere") == nil, "wrong IDs are refused")
    // Parties.
    var posts: [[String: String]] = [], refuse = false, news: [ChatAlerts.News] = []
    store.chatAlerts = ChatAlerts(store: store, load: { path in Data((path == "sync" ? #"{"me":{"id":"1"},"global":{"id":"g","kind":"global","name":"Global"},"rooms":[{"id":"r","kind":"dm","name":"Direct message","status":"joined","people":[{"id":"1","display":"Me"},{"id":"2","display":"Ann"}]},{"id":"q","kind":"group","name":"Squad","status":"pending","people":[]}]}"# :
        #"{"messages":[{"id":"m1","sender":"2","body":"hi","created":"1","invite":null},{"id":"m2","sender":"2","body":"Party! Join me in X","created":"2","invite":"https://www.roblox.com/games/start?placeId=5"}],"people":[{"id":"2","display":"Ann"}]}"#).utf8) },
        show: { news.append($0) }, post: { _, body in posts.append(body); if refuse, posts.count == 1 { throw URLError(.badServerResponse) } })
    store.chatAlerts.findRooms(); expect(wait { !store.chatAlerts.rooms.isEmpty } && store.chatAlerts.rooms.map { $0.title(store.chatAlerts.me) } == ["Ann"], "only chats you're in can be a party")
    store.state.extras = ExtrasPreferences(partyRoom: "r"); let party = PartyController(store: store), now = Date()
    let fresh = GameWatch.Playing(join: RobloxJoin(place: "5", server: playing.join.server, date: now, closed: false), place: playing.place), secret = GameWatch.Playing(join: RobloxJoin(place: "5", server: playing.join.server, date: now, closed: true), place: place("Home", "x"))
    party.joined(fresh, now: now); party.call(); expect(posts.isEmpty && !party.busy, "nothing is told without the switch or a game")
    store.setExtras { $0.partyTell = true }; party.joined(playing, now: now); expect(posts.isEmpty && !party.busy, "an old game isn't told"); party.joined(fresh, now: now); expect(wait { !party.busy }, "sent"); party.joined(fresh, now: now.addingTimeInterval(60))
    expect(posts == [["room": "r", "text": "I'm playing Game 5", "invite": "https://www.roblox.com/games/start?placeId=5&gameInstanceId=" + playing.join.server]], "one invite for a game: \(posts)")
    let hidden = PartyController(store: store); hidden.joined(secret, now: now); expect(wait { !hidden.busy } && posts.last?["invite"] == "https://www.roblox.com/games/start?placeId=5", "a private server stays private")
    posts = []; refuse = true; let again = PartyController(store: store); again.joined(fresh, now: now); expect(wait { !again.busy } && posts.count == 2 && posts[1]["text"] == "Game invite", "a refused name still sends the invite")
    store.state.chatMarks = ["r": ChatMark(id: "m1", at: "1")]; store.chatAlerts.take([ChatRoom(id: "r", last: "m1")], me: "1"); store.chatAlerts.take([ChatRoom(id: "r", last: "m2")], me: "1")
    expect(wait { !news.isEmpty } && news[0].invite == "https://www.roblox.com/games/start?placeId=5", "an invite can be joined from the notification"); store.state.chatMarks = nil
    // The Join button: on by itself, says so first, and only for public servers.
    var told: [String] = [], sent: [[String: String]] = []; store.state.shareGame = nil; store.state.shareTold = nil
    store.chatAlerts = ChatAlerts(store: store, load: { _ in throw URLError(.cancelled) }, show: { _ in }, post: { path, body in if refuse { throw URLError(.badServerResponse) }; expect(path == "playing", "the right address"); sent.append(body) }, tellShare: { title, _ in told.append(title) })
    refuse = false; store.chatAlerts.signedIn("token"); let share = store.chatAlerts, server9 = "9288d637-d8d6-48c1-89c4-6f21b6ca4335"; var clock = Date()
    @MainActor func step(_ seconds: Double = 5) { clock += seconds; share.share(now: clock); RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    @MainActor func play(_ place: String, closed: Bool = false) { store.gameWatch.pretend(GameWatch.Playing(join: RobloxJoin(place: place, server: server9, date: clock, closed: closed), place: RobloxPlace(root: "5", name: "Game 5"))) }
    store.gameWatch.pretend(nil); step(); play("5", closed: true); step(); play("6"); step(); expect(sent.isEmpty && told.isEmpty, "only a public server is shared")
    play("5"); step(); step(); expect(sent.isEmpty && told.count == 1, "the first time Nova says so, and waits")
    step(60); step(); expect(sent == [["place": "5", "server": server9, "game": "Game 5"]] && told.count == 1, "then it's shared once: \(sent)"); step(121); expect(sent.count == 2, "and again before the server forgets it")
    store.state.shareGame = false; step(); step(); expect(sent.count == 3 && sent[2].isEmpty, "turning it off takes it away at once"); store.state.shareGame = nil; step(); store.gameWatch.pretend(nil); step(); expect(sent.count == 5 && sent[4].isEmpty, "leaving the game takes it away")
    refuse = true; play("5"); step(); refuse = false; step(); expect(sent.count == 5, "an older chat server isn't asked again and again"); share.signedIn(""); step(700); expect(sent.count == 5, "signed out shares nothing"); store.gameWatch.pretend(nil)
    // A newer Nova.
    expect(UpdateCheck.newer("v3.11", than: "3.10") && UpdateCheck.newer("4", than: "3.99.9") && !UpdateCheck.newer("v3.10", than: "3.10.0") && !UpdateCheck.newer("3.9", than: "3.10") && !UpdateCheck.newer("v3.11-beta", than: "3.10") && !UpdateCheck.newer(nil, than: "3.10") && !UpdateCheck.newer("3.11", than: ""), "versions are compared as numbers")
    var asks = 0, heardOf: [String] = []; @MainActor func check() -> UpdateCheck { UpdateCheck(store: store, mine: "3.10", ask: { asks += 1; return "v3.11" }, tell: { heardOf.append($0) }) }
    let first = check(); first.tick(); expect(wait { first.newest == "3.11" } && heardOf == ["3.11"], "a newer Nova shows, with one notification"); first.tick(); let second = check(); second.tick(); expect(wait { second.newest == "3.11" } && heardOf.count == 1 && asks == 2, "only once for each version")
    store.state.updateChecks = false; second.tick(); expect(second.newest == nil && asks == 2, "it can be turned off"); store.state.updateChecks = nil
    // The pretend name and Robux, on a drawn page.
    expect(NameFinder.range(of: "1,234", in: "R$ 1,234") != nil && NameFinder.range(of: "1,234", in: "51,234") == nil && NameFinder.range(of: "1,234", in: "5,1,234") == nil && NameFinder.range(of: "1,234", in: "1,234,567") == nil, "only the whole number")
    let size = CGSize(width: 900, height: 300), page = NSImage(size: size, flipped: false) { r in
        NSColor(srgbRed: 0.1, green: 0.12, blue: 0.2, alpha: 1).setFill(); r.fill(); let look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 26, weight: .semibold), .foregroundColor: NSColor.white]
        ("PretendPlayer" as NSString).draw(at: CGPoint(x: 60, y: 200), withAttributes: look); ("1,234" as NSString).draw(at: CGPoint(x: 600, y: 200), withAttributes: look); return true }
    let image = page.cgImage(forProposedRect: nil, context: nil, hints: nil)!, wanted = FakeVerifyPreferences(on: true, name: "PretendPlayer", shownName: "Builder", robux: "1,234", shownRobux: "999,999,999")
    let seen = FakeVerifyController.look(for: wanted, in: image); expect(seen.names.count == 1 && seen.covers.map(\.text) == ["Builder", "999,999,999"], "both are found: \(seen)")
    expect(seen.covers[0].area(size).width == seen.covers[0].rect.width && seen.covers[0].end(size).width < seen.covers[0].rect.width * 0.7, "the check follows the shorter pretend name")
    let cover = seen.covers[1], back = cover.back.usingColorSpace(.sRGB)!; expect(abs(back.blueComponent - 0.2) < 0.05 && cover.ink.usingColorSpace(.sRGB)!.redComponent > 0.9 && cover.area(size).width > cover.rect.width, "in the page's own colors, and wide enough")
    expect(FakeVerifyController.look(for: FakeVerifyPreferences(name: "PretendPlayer", shownName: "B"), in: image).names.isEmpty && FakeVerifyPreferences(on: true, name: "ab", shownName: "B", robux: "12", shownRobux: "5").swaps.isEmpty, "no check when it's off, and nothing too short")
    print("Passed zoom, season, setup, music, Discord, party and pretend checks.")
}
