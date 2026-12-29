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
check(RobloxSignIn.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "sign-in challenge matches the RFC 7636 example")
let signIn = RobloxSignIn(clientID: "8409742002113")!, otherSignIn = RobloxSignIn(clientID: "8409742002113")!
let signInQuery = Dictionary(uniqueKeysWithValues: URLComponents(url: signIn.url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
check(signIn.url.absoluteString.hasPrefix("https://apis.roblox.com/oauth/v1/authorize?"), "sign-in opens Roblox's own page")
check(signInQuery["client_id"] == "8409742002113" && signInQuery["scope"] == "openid profile" && signInQuery["response_type"] == "code"
      && signInQuery["redirect_uri"] == "novalauncher://oauth/callback" && signInQuery["code_challenge_method"] == "S256", "sign-in asks only for identity")
check(signInQuery["code_challenge"] == RobloxSignIn.challenge(signIn.verifier) && signIn.verifier.count == 43, "sign-in sends the challenge, not the verifier")
check(signIn.verifier != otherSignIn.verifier && !signIn.url.absoluteString.contains(signIn.verifier), "each sign-in has its own secret")
check(RobloxSignIn(clientID: "1&redirect_uri=https://evil.example") == nil && RobloxSignIn(clientID: "") == nil, "bad client ID rejected")
func callback(_ query: String, _ base: String = "novalauncher://oauth/callback") -> URL { URL(string: base + "?" + query)! }
let signInState = signInQuery["state"]!
check(signIn.code(from: callback("code=abc.D-1_2&state=\(signInState)")) == "abc.D-1_2", "sign-in returns Roblox's code")
check(otherSignIn.code(from: callback("code=abc&state=\(signInState)")) == nil, "a different sign-in's answer is rejected")
check(signIn.code(from: callback("error=access_denied&state=\(signInState)")) == nil, "a declined sign-in has no code")
check(signIn.code(from: callback("code=abc&state=\(signInState)", "https://evil.example/callback")) == nil, "a foreign callback is rejected")
print("Passed \(count) checks including circle paths.")

var hud = GameHUDPreferences()
check(hud.tabs.count == 7 && hud.initialTab == .quick, "default HUD tabs")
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
let inviteURL = "https://abcdefghijklmnopqrst.supabase.co", inviteKey = "sb_publishable_" + String(repeating: "a", count: 30)
let join = SocialInvite(url: inviteURL, key: inviteKey, username: "Friend_1", code: "NOVA-1A2B-3C4D-5E6F")
check(join != nil, "valid Social invite")
check(SocialInvite(text: " \n" + join!.text.prefix(20) + "\n " + join!.text.dropFirst(20)) == join, "Social invite survives chat line breaks")
check(SocialInvite(text: String(join!.text.dropLast(9))) == nil, "cut-off Social invite rejected")
check(SocialInvite(url: "https://abcdefghijklmnopqrst.supabase.co.evil.example", key: inviteKey, username: "Friend_1", code: join!.code) == nil, "foreign Social host rejected")
check(SocialInvite(url: inviteURL, key: "sb_secret_" + String(repeating: "a", count: 30), username: "Friend_1", code: join!.code) == nil, "secret key never goes in an invite")
let foreign = "nova1." + Data(#"{"url":"https://evil.example","key":"\#(inviteKey)","username":"a","code":"NOVA-1A2B-3C4D-5E6F"}"#.utf8).base64EncodedString()
check(SocialInvite(text: foreign) == nil, "edited Social invite is validated again")
print("Passed \(count) checks including HUD settings.")
