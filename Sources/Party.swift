import SwiftUI
import AppKit

/// Brings a Nova chat into your game: it sends an invite there, and everyone in it gets a notification with a Join button.
@MainActor
final class PartyController: ObservableObject {
    @Published private(set) var message = ""
    @Published private(set) var busy = false
    private weak var store: LauncherStore?
    private var told: [String: Date] = [:]
    init(store: LauncherStore) { self.store = store }
    func call() {
        guard let store, let room = store.extras.partyRoom else { message = "Pick a chat first."; return }
        guard store.gameWatch.playing != nil else { message = "Join a game first. Then your party can join you."; return }
        let invite = store.socialInvite; send("Party! Join me in \(invite.game)", invite.link, room)
    }
    /// Tells the chat which game you started, at most once in 20 minutes for each game.
    func joined(_ playing: GameWatch.Playing, now: Date = Date()) {
        guard let store, store.extras.partyTell == true, let room = store.extras.partyRoom, now.timeIntervalSince(playing.join.date) < 120, // Not for a game you were already in when Nova opened.
              now.timeIntervalSince(told[playing.place.root] ?? .distantPast) > 1200 else { return }
        told[playing.place.root] = now
        let invite = store.socialInvite(playing); send("I'm playing \(invite.game)", invite.link, room)
    }
    private func send(_ text: String, _ link: String, _ room: String) {
        guard !busy, let store else { return }
        busy = true
        Task {
            do { try await store.chatAlerts.send(text, invite: link, to: room); message = "Sent. They can join with one press." }
            catch { message = "The invite wasn't sent. Check that you're signed in to Social, then try again." }
            busy = false
        }
    }
}

struct PartyControls: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var party: PartyController
    @ObservedObject var alerts: ChatAlerts
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if alerts.rooms.isEmpty {
                Text("Start a private chat or a group in Social first.").font(store.font(12)).foregroundStyle(.white.opacity(0.74))
            } else {
                Picker("Chat", selection: Binding(get: { store.extras.partyRoom }, set: { room in store.setExtras { $0.partyRoom = room } })) {
                    Text("Pick a chat").tag(String?.none)
                    ForEach(alerts.rooms, id: \.id) { Text($0.title(alerts.me)).tag(Optional($0.id)) }
                }.frame(maxWidth: 300)
                NovaButton(title: "Call my party", icon: "megaphone", primary: true) { party.call() }.disabled(store.extras.partyRoom == nil || party.busy)
            }
            if !party.message.isEmpty { Text(party.message).font(store.font(12, .semibold)).foregroundStyle(store.accent) }
        }.onAppear { alerts.findRooms() }
    }
}

/// The second half of the Extras page.
struct MoreExtras: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var zoom: ZoomController
    @ObservedObject var discord: DiscordStatus
    @State private var code = ""
    @State private var found: SetupCode?
    private func small(_ text: String) -> some View { Text(text).font(store.font(12)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal: false, vertical: true) }
    private func note(_ text: String) -> some View { Group { if !text.isEmpty { Text(text).font(store.font(12, .semibold)).foregroundStyle(store.accent) } } }
    private func box<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        Panel { VStack(alignment: .leading, spacing: 12) { Label(title, systemImage: icon).font(store.font(18, .bold)); content() }.frame(maxWidth: .infinity, alignment: .leading) }
    }
    var body: some View {
        Group {
            box("Party", "person.3") {
                PartyControls(party: store.party, alerts: store.chatAlerts)
                Toggle("Tell this chat when I join a game", isOn: Binding(get: { store.extras.partyTell == true }, set: { on in store.setExtras { $0.partyTell = on ? true : nil } })).disabled(store.extras.partyRoom == nil)
                small("Everyone in the chat who has Nova open gets a notification with a Join button. A message with your game goes into the chat.")
            }
            box("Music", "music.note") {
                MusicControls(music: store.music)
                small("Plays songs from your Mac. Control–Option–P plays or pauses and Control–Option–N skips, also in a game.")
            }
            box("Zoom", "plus.magnifyingglass") {
                Picker("Zoom", selection: Binding(get: { store.extras.zoom }, set: { z in store.setExtras { $0.zoom = z } })) {
                    Text("Off").tag(Double?.none); ForEach([1.5, 2, 3, 4], id: \.self) { Text("\($0.formatted())×").tag(Optional($0)) }
                }.frame(maxWidth: 220)
                note(zoom.message)
                small("Press Control–Option–Z in a game to zoom in and again to go back. It doesn't work in shooters, where it would be unfair. Clicks still go where they would without zoom.")
            }
            box("Discord status", "bubble.left.and.bubble.right") {
                Toggle("Show my game on Discord", isOn: Binding(get: { store.extras.discord == true }, set: { on in store.setExtras { $0.discord = on ? true : nil } }))
                TextField("Discord application ID", text: Binding(get: { store.extras.discordApp ?? "" }, set: { id in store.setExtras { $0.discordApp = String(id.filter(\.isNumber).prefix(20)) } })).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                note(discord.message)
                small("This needs a free Discord application once. Open discord.com/developers, press New Application, call it Roblox or Nova, and paste its Application ID here. The ID isn't a secret. Never paste a token.")
            }
            box("Seasons", "snowflake") {
                Picker("Falling things", selection: Binding(get: { store.extras.season }, set: { s in store.setExtras { $0.season = s } })) {
                    Text("Off").tag(Season?.none); ForEach(Season.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }.frame(maxWidth: 260)
                small("Falls over Nova's window, not over Roblox. By date shows snow in December, pumpkins in October, hearts in February and blossom in April.")
            }
            box("Share your setup", "square.and.arrow.up") {
                NovaButton(title: "Copy my code", icon: "doc.on.doc", primary: true) {
                    guard let text = store.setup.text else { return }
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); store.notify("Your setup code is copied.")
                }
                HStack {
                    TextField("Paste a friend's code", text: $code).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    NovaButton(title: "Use it", icon: "checkmark") { if let setup = SetupCode(code) { found = setup } else { store.notify("That isn't a Nova setup code.") } }.disabled(code.isEmpty)
                }
                small("The code has your shader, crosshairs, sky, cursor, emoji color, textures, FPS mode and season. Your own files, name and chats are never in it.")
            }
        }
        .alert("Use this setup?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { setup in
            Button("Use it") { store.use(setup); code = "" }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\($0.summary). This replaces your picks for these.") }
    }
}
