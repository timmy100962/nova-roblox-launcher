import Foundation

var count = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    count += 1
    if !condition() { fatalError("Failed: \(message)") }
}
check(RobloxLinks.validID(" 000123 ") == "123", "normalize ID")
check(RobloxLinks.validID("0") == nil, "zero ID rejected")
check(RobloxLinks.validID("12abc") == nil, "non-numeric ID rejected")
check(RobloxLinks.validID("１２３") == nil, "non-ASCII digits rejected")
check(RobloxLinks.placeID("https://www.roblox.com/games/920587237/Adopt-Me") == "920587237", "game URL")
check(RobloxLinks.placeID("https://www.roblox.com/games/start?placeId=123") == "123", "start URL")
check(RobloxLinks.placeID("https://roblox.com.evil.example/games/123") == nil, "foreign host rejected")
check(RobloxLinks.placeID("https://www.roblox.com@evil.example/games/123") == nil, "user info rejected")
check(RobloxLinks.placeID("http://www.roblox.com/games/123") == nil, "insecure URL rejected")
check(RobloxLinks.privateURL("https://www.roblox.com/share?code=abc&type=Server") != nil, "share server")
check(RobloxLinks.privateURL("https://www.roblox.com/games/123/Name?privateServerLinkCode=abc") != nil, "private game")
check(RobloxLinks.privateURL("https://evil.example/share?code=abc&type=Server") == nil, "foreign private link rejected")
check(RobloxLinks.privateURL("https://www.roblox.com/share?code=abc&type=Profile") == nil, "non-server share rejected")
check(HexColor.normalize(" #a0b1c2 ") == "#A0B1C2", "hex color")
check(HexColor.normalize("red") == nil, "invalid hex")
check(Set(LauncherTheme.builtIns.map(\.id)).count == 4, "unique preset IDs")
check(LauncherTheme.builtIns.map(\.id) == LauncherTheme.builtIns.map(\.id), "stable preset IDs")
let state = LauncherState()
let encoded = try JSONEncoder().encode(state)
let restored = try JSONDecoder().decode(LauncherState.self, from: encoded)
check(restored.games.count == 3, "starter games round trip")
check(restored.theme == state.theme, "theme round trip")
check(restored.games.allSatisfy { RobloxLinks.validID($0.placeID) != nil }, "valid starter IDs")
print("Passed \(count) model checks.")
var oldJSON = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
for key in ["appearance", "lastServer", "serverRegion", "regionLookupConsent"] { oldJSON.removeValue(forKey: key) }
let legacy = try JSONDecoder().decode(LauncherState.self, from: JSONSerialization.data(withJSONObject: oldJSON)
)
check(legacy.appearance == nil && legacy.lastServer == nil, "old settings load")
var appearance = LauncherAppearance()
appearance.navigation = .top; appearance.collection = .list; appearance.backgroundKind = .video
appearance.mediaFile = "sample.mp4"
var updated = state
updated.appearance = appearance
updated.lastServer = ServerBookmark(placeID: "123", serverID: UUID().uuidString, name: "Test", date: Date())
let roundTrip = try JSONDecoder().decode(LauncherState.self, from: JSONEncoder().encode(updated))
check(roundTrip.appearance == appearance, "appearance settings round trip")
check(roundTrip.lastServer?.placeID == "123", "server bookmark round trip")
var ai = AIGuessPreferences()
ai.provider = .claude; ai.claudeModel = "custom-model"
updated.aiGuess = ai
let aiState = try JSONDecoder().decode(LauncherState.self,from: JSONEncoder().encode(updated))
check(aiState.aiGuess?.model == "custom-model", "AI model preference round trip")
check(aiState.aiGuess?.provider == .claude, "AI provider preference round trip")
var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(secondsFromGMT: 0)!
let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 29))!
let tomorrow = cal.date(byAdding: .day, value: 1, to: day)!
let usage = LocalAIUsage(day: day, requests: 7)
check(usage.count(on: day, calendar: cal) == 7, "daily usage counts same day")
check(usage.count(on: tomorrow, calendar: cal) == 0, "daily usage resets next day")
check(AIGuessPreferences().provider == .apple, "free local AI is the default")
var limited = AIGuessPreferences()
limited.dailyLimit = 500
check(limited.localLimit == 100, "daily limit capped")
var progress = DailyChallengeProgress(day: day)
for i in 0..<3 { progress.finish(i, on: day, calendar: cal) }
check(progress.streak == 1 && progress.completed.count == 3, "daily challenge completion")
progress.finish(0, on: day, calendar: cal)
check(progress.streak == 1, "duplicate completion ignored")
for i in 0..<3 { progress.finish(i, on: tomorrow, calendar: cal) }
check(progress.streak == 2 && progress.completed.count == 3, "consecutive day streak")
let later = cal.date(byAdding: .day, value: 3, to: tomorrow)!
check(progress.forDay(later, calendar: cal).streak == 0, "missed day resets streak")
print("Passed \(count) total model checks.")
check(CircleWalkPath.steps.count == 8, "circle has eight directions")
check(CircleWalkPath.keys(elapsed: 0, stepDuration: 0.5) == [13], "circle begins forward")
check(CircleWalkPath.keys(elapsed: 0.5, stepDuration: 0.5) == [13, 2], "circle moves diagonally")
check(CircleWalkPath.keys(elapsed: 4, stepDuration: 0.5) == [13], "circle repeats")
check(CircleWalkPath.keys(elapsed: 1, stepDuration: 0).isEmpty, "invalid timing rejected")
let keyChanges = CircleWalkPath.changes(from: [13, 2], to: [2, 1])
check(keyChanges.up == [13] && keyChanges.down == [1], "only changed keys sent")
check(CircleWalkPreferences(minutes: 999).duration == 180, "invalid walk duration defaults safely")
check(CircleWalkPreferences(minutes: 0).duration == .infinity, "a walk can go on until it is turned off")
check(CircleWalkPreferences(minutes: 0).clock(at: 65.4) == "1:05" && CircleWalkPreferences(minutes: 0).clock(at: 7200) == "120:00", "a walk without an end counts up")
check(CircleWalkPreferences(minutes: 3).clock(at: 0.5) == "3:00" && CircleWalkPreferences(minutes: 3).clock(at: 200) == "0:00", "a timed walk counts down")
print("Passed \(count) checks including circle paths.")

var hud = GameHUDPreferences()
check(hud.tabs.count == 10 && hud.initialTab == .quick, "default HUD tabs")
hud.startTab = .social
check(hud.initialTab == .quick && HUDTab(rawValue: "Social")?.title == "Chat", "chat is a button now, and old settings with it still open")
hud.enabledTabs = [.tools, .tools, .servers]
hud.startTab = .servers
check(hud.tabs == [.quick, .tools, .servers], "HUD tabs deduplicate and retain Quick")
check(hud.initialTab == .servers, "HUD opening tab")
hud.startTab = .ai
check(hud.initialTab == .quick, "hidden opening tab falls back")
updated.gameHUD = hud
updated.hudNotes = [HUDNote(text: "Test", done: true)]
let hudRoundTrip = try JSONDecoder().decode(LauncherState.self, from: JSONEncoder().encode(updated))
check(hudRoundTrip.gameHUD?.tabs == hud.tabs, "HUD settings persist")
check(hudRoundTrip.hudNotes?.first?.done == true, "HUD notes persist")
let chatURL = "https://abcdefghijklmnopqrst.supabase.co", chatKey = "sb_publishable_" + String(repeating: "a", count: 30)
check(SocialService(url: chatURL, key: chatKey)?.origin.absoluteString == chatURL, "chat server")
check(SocialService(url: chatURL + ".evil.example", key: chatKey) == nil, "foreign chat server rejected")
check(SocialService(url: chatURL, key: "sb_secret_" + String(repeating: "a", count: 30)) == nil, "secret key rejected")
check(SocialService.builtIn != nil, "everyone gets Nova's chat server without setup")
check(SocialService(url: "http://localhost:8787", key: nil) == nil, "the old local setting falls back to Nova's own server")
let game = CGRect(x: 100, y: 50, width: 1200, height: 800), closed = CGSize(width: 156, height: 42), opened = CGSize(width: 400, height: 480)
check(HUDPosition.topRight.spot.origin(in: game, closed) == CGPoint(x: 1132, y: 772), "top right corner")
check(HUDPosition.bottomLeft.spot.origin(in: game, opened) == CGPoint(x: 112, y: 62), "bottom left corner")
let dragged = HUDSpot(origin: CGPoint(x: 500, y: 400), in: game, closed), back = dragged.origin(in: game, closed)
check(abs(back.x - 500) < 0.01 && abs(back.y - 400) < 0.01, "a dragged HUD stays where it was dropped")
check(HUDSpot(origin: CGPoint(x: -900, y: 9000), in: game, closed) == HUDPosition.topLeft.spot, "it can't be dragged out of the game window")
check(game.contains(CGRect(origin: dragged.origin(in: game, opened), size: opened)), "it still fits when it opens")
check(HUDSpot(origin: .zero, in: game, CGSize(width: 1176, height: 752)) == HUDSpot(x: 0, y: 0), "no room to move is fine")
var moved = GameHUDPreferences(); moved.spot = dragged
let movedBack = try JSONDecoder().decode(GameHUDPreferences.self, from: JSONEncoder().encode(moved))
check(movedBack.place == dragged, "the dragged place is saved")
check(GameHUDPreferences().place == HUDPosition.topRight.spot, "without dragging the corner is used")
print("Passed \(count) checks including HUD settings.")
let joinLink = RobloxLinks.serverURL(place: " 0920587237 ", server: "9288d637-d8d6-48c1-89c4-6f21b6ca4335")
check(joinLink?.absoluteString == "roblox://experiences/start?placeId=920587237&gameInstanceId=9288d637-d8d6-48c1-89c4-6f21b6ca4335", "server link")
check(RobloxLinks.serverURL(place: "1&x=2", server: "9288d637-d8d6-48c1-89c4-6f21b6ca4335") == nil, "bad place in server link")
check(RobloxLinks.serverURL(place: "1", server: "9288d637&launchData=x") == nil, "bad server in server link")
let openCopy = URL(fileURLWithPath: "/open/Roblox.app"), builtCopy = URL(fileURLWithPath: "/built/Roblox.app")
check(RobloxLinks.receiver(link: joinLink!, running: openCopy, modded: builtCopy) == .running(openCopy), "an open Roblox takes the join link")
check(RobloxLinks.receiver(link: joinLink!, running: nil, modded: builtCopy) == .modded(builtCopy), "otherwise the modded copy opens")
check(RobloxLinks.receiver(link: joinLink!, running: nil, modded: nil) == .system, "or the normal Roblox")
let webLink = URL(string: "https://www.roblox.com/share?code=abc&type=Server")!
check(RobloxLinks.receiver(link: webLink, running: openCopy, modded: nil) == .system, "web links still open in the browser")
check(RobloxLinks.receiver(link: webLink, running: openCopy, modded: builtCopy) == .busy, "a web link cannot be passed to an open modded copy")
print("Passed \(count) checks including server links.")

// The screen helper only does steps Nova knows, and shows each one in plain words first.
func step(_ name: String, _ input: [String: Any] = [:]) -> HelperStep? { HelperStep(name: name, input: input) }
check(step("left_click", ["coordinate": [10, 20]]) == .click(CGPoint(x: 10, y: 20), count: 1, right: false, holding: []), "click")
check(step("double_click", ["coordinate": [10, 20], "text": "shift"]) == .click(CGPoint(x: 10, y: 20), count: 2, right: false, holding: [.shift]), "shift double click")
check(step("left_click") == nil && step("left_click", ["coordinate": [10]]) == nil && step("left_click", ["coordinate": ["a", 1]]) == nil, "a click needs a place")
check(step("left_mouse_down") == nil && step("run_command", ["text": "ls"]) == nil, "unknown steps are refused")
check(step("type", ["text": "brookhaven"])?.label == "Type “brookhaven”", "typing shows the exact text")
check(step("type", ["text": "hi\nrm"])?.label == "Type “hi⏎rm”", "a hidden Return is shown")
check(step("type", ["text": String(repeating: "a", count: 3000)]) == nil, "very long typing is refused")
check(step("key", ["text": "super+shift+Return"])?.label == "Press ⇧⌘Return", "key names")
check(step("key", ["text": "cmd+a"]) == .key(HelperKey("cmd+a")!, times: 1) && HelperKey("cmd+a")?.code == 0, "key codes")
check(HelperKey("banana") == nil && HelperKey("hyper+a") == nil && HelperKey("cmd") == nil && HelperKey("") == nil, "unknown keys are refused")
check(step("key", ["text": "Down", "repeat": 900]) == .key(HelperKey("down")!, times: 20), "repeats are limited")
check(step("scroll", ["scroll_direction": "down", "scroll_amount": 500, "coordinate": [1, 2]]) == .scroll(CGPoint(x: 1, y: 2), x: 0, y: -20), "scrolling is limited")
check(step("wait", ["duration": 300]) == .wait(5) && step("screenshot") == .look, "waiting is limited")
check(step("screenshot")?.acts == false && step("type", ["text": "a"])?.acts == true, "only real actions need a yes")
check(HelperRequest("open Calculator") == .open("Calculator") && HelperRequest("Launch roblox studio please") == .open("roblox studio"), "open an app")
check(HelperRequest("type hello there") == .type("hello there") && HelperRequest("press cmd+t") == .press(HelperKey("cmd+t")!), "type and press")
check(HelperRequest("press Play") == .find("Play") && HelperRequest("click on Settings") == .find("Settings"), "press a button by name")
check(HelperRequest("scroll down") == .scroll(-5) && HelperRequest("what games are here") == .ask && HelperRequest("is this safe?") == .ask, "scroll and questions")
check(HelperRequest("play blox fruits") == .find("play blox fruits"), "anything else looks for something to click")
check(HelperStep(name: "hold_key", input: ["text": "w", "duration": 99]) == .hold(HelperKey("w")!, 5) && HelperStep(name: "hold_key", input: [:]) == nil, "holding a key has an end")
check(HelperPlay.free(.hold(HelperKey("w")!, 1)) && HelperPlay.free(.key(HelperKey("space")!, times: 1)) && HelperPlay.free(.key(HelperKey("1")!, times: 1)), "moving is free while playing")
check(!HelperPlay.free(.type("hi")) && !HelperPlay.free(.open("Safari")) && ["cmd+q", "return", "/", "escape", "shift+w"].allSatisfy { !HelperPlay.free(.key(HelperKey($0)!, times: 1)) }, "chat, shortcuts and other apps need a yes")
check(HelperPlay.risky(["Play", "Buy Item"]) && HelperPlay.risky(["R$ 50"]) && HelperPlay.risky(["Accept trade?"]) && !HelperPlay.risky(["Coins 120", "Jump", "Payload"]), "words about money stop the clicks")
check(HelperRequest("play the game for me") == .play && HelperRequest("can u farm coins for me?") == .play, "playing for someone gets a straight answer")
check(HelperRequest("how do I play this game?") == .ask && HelperRequest("display settings for me") == .find("display settings for me"), "only playing counts as playing")
check(HelperRequest.website("youtube.com")?.absoluteString == "https://youtube.com" && HelperRequest.website("file:///etc") == nil && HelperRequest.website("youtube") == nil, "only web addresses open as websites")
check(HelperRequest.names(["Play", "Blox Fruits", "Play", "Adopt Me!"], at: [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 10), CGPoint(x: 500, y: 0), CGPoint(x: 500, y: 10)])
      == ["Play (Blox Fruits)", "Blox Fruits", "Play (Adopt Me!)", "Adopt Me!"], "buttons with the same name are told apart")
let shown = ["Go", "Window", "Blox Fruits", "Play (Blox Fruits)", "Play (Adopt Me)", "Friends", "Search games"]
check(HelperRequest.match("play blox fruits", in: shown) == 3 && HelperRequest.match("see my friends", in: shown) == 5, "a button named in the request is found at once")
check(HelperRequest.match("Search games", in: shown) == 6 && HelperRequest.match("search", in: shown) == nil, "only full names count")
check(HelperRequest.match("go to the window", in: shown) == nil && HelperRequest.match("buy a pizza", in: shown) == nil, "a tie or no match is left to the AI")
print("Passed \(count) checks including the screen helper.")
