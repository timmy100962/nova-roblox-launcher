import AppKit
import SwiftUI
import UserNotifications

struct ChatRoom: Decodable { let id: String; var status: String? = nil; var kind = "dm"; var name: String? = nil; var last: String? = nil; var people: [ChatMessages.Person]? = nil
    /// The other person in a private chat, or the group's name.
    func title(_ me: String) -> String { kind == "dm" ? people?.first { $0.id != me }?.display ?? "Private chat" : name ?? "Group" }
}
struct ChatMessage: Decodable { let id: String, sender: String, body: String, created: String; var invite: String? = nil }
struct ChatMessages: Decodable { let messages: [ChatMessage], people: [Person]; struct Person: Decodable { let id: String, display: String } }
private struct ChatSync: Decodable { struct Me: Decodable { let id: String }; let me: Me, global: ChatRoom, rooms: [ChatRoom] }

/// Counts the chat messages you haven't read, for the red number on Nova's icon, and shows a notification for a new one.
/// The chat page tells it what's new while it's open. Otherwise it asks the server itself.
@MainActor
final class ChatAlerts: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    struct News: Equatable { var room: String, title: String, place: String, text: String, invite: String? = nil }
    @Published private(set) var counts: [String: Int] = [:] { didSet { if counts != oldValue { badge() } } }
    /// Your private chats and groups, for a party.
    @Published private(set) var rooms: [ChatRoom] = []
    private(set) var me = ""
    var total: Int { counts.values.reduce(0, +) }
    private weak var store: LauncherStore?
    private let load: (String) async throws -> Data, show: ((News) -> Void)?
    private let post: (String, [String: String]) async throws -> Void, tellShare: (String, String) -> Void
    private var timer: Timer?, token: String?, told = Date.distantPast, work: Task<Void, Never>?, run = 0
    /// The newest message that was looked at in each room, so nothing is fetched or shown twice. Empty until the first look.
    private var known: [String: String]?
    private var asked = false
    /// `load` gets something from the chat server, and `show` shows a notification. Tests bring their own.
    init(store: LauncherStore, load: ((String) async throws -> Data)? = nil, show: ((News) -> Void)? = nil, post: ((String, [String: String]) async throws -> Void)? = nil, tellShare: ((String, String) -> Void)? = nil) {
        self.store = store; self.show = show; self.tellShare = tellShare ?? { ChatAlerts.notice($0, $1, .settings) }
        self.post = post ?? { [weak store] path, body in
            guard let store, let service = store.socialService, let token = store.chatAlerts.token, !token.isEmpty else { throw URLError(.userAuthenticationRequired) }
            try await store.socialClient.post(path, body, service, token)
        }
        self.load = load ?? { [weak store] path in
            guard let store, let service = store.socialService else { throw URLError(.cancelled) }
            return try await store.socialClient.get(path, service, store.chatAlerts.token ?? "")
        }
    }
    func start() {
        guard timer == nil else { return }
        if Self.inApp {
            UNUserNotificationCenter.current().delegate = self
            UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: "invite", actions: [UNNotificationAction(identifier: "join", title: "Join", options: .foreground)], intentIdentifiers: [])])
        }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        t.tolerance = 1; timer = t; RunLoop.main.add(t, forMode: .common)
        reload()
    }
    func stop() { timer?.invalidate(); timer = nil }
    /// Someone else signed in, or nobody did.
    func signedIn(_ token: String) { forget(); self.token = token; if token.isEmpty { store?.state.chatMarks = nil } }
    /// Reads who is signed in on this server. The Keychain is only asked once, because macOS may ask you about it.
    func reload() {
        forget(); token = nil; let mine = run
        guard let origin = store?.socialService?.origin else { return }
        Task { let found = await SocialKeychain.read(origin); if mine == run { token = found; tick() } }
    }
    /// Sends a message with a game invite. The server refuses some game names, so then it goes without one.
    func send(_ text: String, invite: String, to room: String) async throws {
        guard SocialURL.invite(invite) != nil else { throw URLError(.badURL) }
        do { try await post("message", ["room": room, "text": text, "invite": invite]) }
        catch let e as URLError where e.code == .badServerResponse { try await post("message", ["room": room, "text": "Game invite", "invite": invite]) }
    }
    func findRooms() {
        let mine = run
        Task { if let data = try? await load("sync"), let sync = try? JSONDecoder().decode(ChatSync.self, from: data), mine == run { me = sync.me.id; rooms = sync.rooms.filter { $0.status != "pending" } } }
    }
    private var shared: (server: String, at: Date)?, shareFrom = Date.distantPast, shareRetry = Date.distantPast, sharing = false
    /// Lets people in Nova Chat join the public server you're in. The first time it says so, and waits a minute, so you can turn it off before anyone sees it.
    /// The server forgets it after five minutes, so Nova says it again every two.
    func share(now: Date = Date()) {
        guard let store, !sharing, let token, !token.isEmpty else { return }
        let playing = store.state.shareGame == false ? nil : store.gameWatch.playing.flatMap { !$0.join.closed && $0.join.place == $0.place.root ? $0 : nil }
        if let playing {
            if let shared, shared.server == playing.join.server, now.timeIntervalSince(shared.at) < 120 { return }
            if store.state.shareTold != true {
                store.state.shareTold = true; shareFrom = now.addingTimeInterval(60)
                tellShare("People in Nova Chat can join you", "They see your game and get a Join button when you're in a public server. You can turn this off in Settings.")
            }
            guard now >= shareFrom, now >= shareRetry else { return }
        } else if shared == nil { return }
        sharing = true; let mine = run
        Task {
            defer { sharing = false }
            do {
                try await post("playing", playing.map { ["place": $0.join.place, "server": $0.join.server, "game": $0.place.name] } ?? [:])
                if mine == run { shared = playing.map { ($0.join.server, now) } }
            } catch { shareRetry = now.addingTimeInterval(600); if playing == nil { shared = nil } } // An older chat server doesn't have this yet.
        }
    }
    private func forget() { shared = nil; shareRetry = .distantPast; rooms = []; run += 1; known = nil; counts = [:]; told = .distantPast }
    /// shortcut: looks every 30 seconds, and less often when nobody is at the Mac, because the free server allows 500,000 calls a month. Use Supabase Realtime when that gets too slow or too much.
    private func tick() {
        store?.updates.tick(); share()
        guard let token, !token.isEmpty else { return }
        let away = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 300
        guard Date().timeIntervalSince(told) > (away ? 180 : 29) else { return }
        told = Date(); look()
    }
    func look() {
        let mine = run
        Task {
            do {
                let sync = try JSONDecoder().decode(ChatSync.self, from: try await load("sync"))
                if mine == run { take([sync.global] + sync.rooms, me: sync.me.id) }
            } catch let e as URLError where e.code == .userAuthenticationRequired { if mine == run { token = ""; counts = [:] } } catch {}
        }
    }
    /// What the chat page sees. `seen` is the chat on the screen.
    func told(_ rooms: [ChatRoom], me: String, seen: (room: String, mark: ChatMark)?) { told = Date(); take(rooms, me: me, seen: seen) }

    @discardableResult func take(_ rooms: [ChatRoom], me: String, seen: (room: String, mark: ChatMark)? = nil) -> Task<Void, Never> {
        let before = work, mine = run
        let task = Task { await before?.value; if mine == run { await count(rooms, me: me, seen: seen, run: mine) } }
        work = task; return task
    }
    private func count(_ rooms: [ChatRoom], me: String, seen: (room: String, mark: ChatMark)?, run mine: Int) async {
        guard let store else { return }
        var lasts = Dictionary(rooms.compactMap { r in r.last.flatMap { $0.isEmpty ? nil : (r.id, $0) } }, uniquingKeysWith: { $1 })
        // The first time, whatever is there counts as read.
        var marks = store.state.chatMarks ?? lasts.mapValues { ChatMark(id: $0) }, now = counts.filter { room, _ in lasts[room] != nil }
        let first = known == nil; var seenNow = known ?? [:]
        if let seen, !seen.mark.id.isEmpty { lasts[seen.room] = seen.mark.id; marks[seen.room] = seen.mark; seenNow[seen.room] = seen.mark.id }
        for room in rooms {
            guard let last = lasts[room.id] else { continue }
            if marks[room.id]?.id == last { now[room.id] = nil; seenNow[room.id] = last; continue }
            guard seenNow[room.id] != last else { continue }
            guard let data = try? await load("messages?" + room.id), let found = try? JSONDecoder().decode(ChatMessages.self, from: data) else { continue } // It tries again next time.
            guard mine == run else { return }
            seenNow[room.id] = last
            let new = Self.new(found.messages, after: marks[room.id]).filter { $0.sender != me }
            guard let newest = new.last else { now[room.id] = nil; marks[room.id] = found.messages.last.map { ChatMark(id: $0.id, at: $0.created) }; continue }
            now[room.id] = new.count
            guard !first, newest.id == found.messages.last?.id else { continue }
            let name = found.people.first { $0.id == newest.sender }?.display ?? "Nova Chat"
            post(News(room: room.id, title: name, place: room.kind == "dm" ? "" : room.name ?? "", text: newest.body, invite: newest.invite.flatMap { SocialURL.invite($0) == nil ? nil : $0 }))
        }
        for (room, _) in counts where now[room] == nil { clear(room) }
        known = seenNow; counts = now
        if store.state.chatMarks != marks { store.state.chatMarks = marks }
        if Self.inApp, !asked, store.state.chatAlerts != false { asked = true; Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) } } // Counting goes on while macOS asks.
    }
    /// The messages that came after the one you read last. When that one was deleted, its time tells. Without a time, everything counts as read.
    static func new(_ messages: [ChatMessage], after mark: ChatMark?) -> [ChatMessage] {
        guard let mark else { return messages }
        if let i = messages.lastIndex(where: { $0.id == mark.id }) { return Array(messages[(i + 1)...]) }
        return mark.at.map { at in messages.filter { $0.created > at } } ?? []
    }

    // MARK: Showing it

    /// Notifications only work in the real app, not in a test program.
    private static let inApp = Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    private func badge() { NSApp.dockTile.badgeLabel = total == 0 ? nil : String(total) }
    private func post(_ news: News) {
        guard store?.state.chatAlerts != false else { return }
        if let show { show(news); return }
        guard Self.inApp else { return }
        let c = UNMutableNotificationContent(); c.title = news.title; c.subtitle = news.place; c.body = news.text; c.sound = .default; c.threadIdentifier = news.room; c.userInfo = ["room": news.room, "invite": news.invite ?? ""]
        if news.invite != nil { c.categoryIdentifier = "invite" }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: news.room, content: c, trigger: nil))
    }
    /// Any other notification. Clicking it opens one of Nova's pages.
    static func notice(_ title: String, _ text: String, _ page: Section) {
        guard inApp else { return }
        let c = UNMutableNotificationContent(); c.title = title; c.body = text; c.sound = .default; c.userInfo = ["page": page.rawValue]
        let center = UNUserNotificationCenter.current()
        Task { if (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true { try? await center.add(UNNotificationRequest(identifier: title, content: c, trigger: nil)) } }
    }
    private func clear(_ room: String) { if Self.inApp { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [room]) } }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == "join", let link = response.notification.request.content.userInfo["invite"] as? String, let url = SocialURL.invite(link) { await MainActor.run { _ = NSWorkspace.shared.open(url) }; return }
        if let page = (response.notification.request.content.userInfo["page"] as? String).flatMap(Section.init) { await MainActor.run { store?.gameOverlay.openSettings(page) }; return }
        guard let room = response.notification.request.content.userInfo["room"] as? String else { return }
        await MainActor.run { store?.socialFocusID = room; store?.gameOverlay.openSettings(.social) }
    }
}

/// The red number, like on the icon.
struct ChatBadge: View {
    @ObservedObject var alerts: ChatAlerts
    var body: some View {
        if alerts.total > 0 {
            Text(alerts.total > 99 ? "99+" : String(alerts.total)).font(.system(size: 10.5, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(Color(hex: "#E5343D"), in: Capsule())
                .accessibilityLabel("\(alerts.total) new messages")
        }
    }
}
