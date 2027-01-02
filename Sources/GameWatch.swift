import SwiftUI
import AppKit

/// A server you joined.
struct RobloxJoin: Equatable {
    let place: String, server: String, date: Date
    /// A private or reserved server. A link can't bring anyone else in.
    /// shortcut: when you follow a friend, the log doesn't say whether their server is private, so it counts as public.
    let closed: Bool
}

/// Reads from Roblox's own log which games you join.
struct RobloxGames {
    private var log: RobloxStage, closed = false
    /// The server you're in, or the last one before Roblox was closed.
    private(set) var now: RobloxJoin?
    /// The server's address on the internet.
    private(set) var address: String?
    init(log: RobloxStage = RobloxStage()) { self.log = log }
    private static let marks = try! NSRegularExpression(pattern: #"joinGamePost(\w+)|(initiateTeleportToReservedServer)|setStage: \(stage:(\w+)\)|! Joining game '([0-9a-fA-F-]{36})' place (\d{1,19}) at|UDMUX Address = (\d{1,3}(?:\.\d{1,3}){3}),"#)
    /// The servers joined since the last time.
    mutating func read() -> [RobloxJoin] {
        let file = log.file; log.look()
        if file != log.file { now = nil; address = nil; closed = false } // Roblox was opened again.
        _ = log.read()
        return find(log.news)
    }
    /// Also what you played before Roblox was opened again. It opens itself, hidden, when you quit it, and then the newest log has no games in it.
    mutating func all(since: Date) -> [RobloxJoin] {
        var found = read()
        for old in log.logs where old.file.lastPathComponent != log.file?.lastPathComponent && old.date > since {
            var games = RobloxGames(log: log)
            if let text = try? Data(contentsOf: old.file) { found += games.find(String(decoding: text, as: UTF8.self)) }
        }
        return found.sorted { $0.date < $1.date }
    }
    private mutating func find(_ news: String) -> [RobloxJoin] {
        let text = news as NSString; var found: [RobloxJoin] = []
        let dates = ISO8601DateFormatter(); dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for m in Self.marks.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
            func part(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : text.substring(with: m.range(at: i)) }
            if let kind = part(1) { closed = kind == "PrivateServer" }
            else if part(2) != nil { closed = true }
            else if let stage = part(3) { if stage != "UGCGame" { now = nil; address = nil } }
            else if let found = part(6) { address = found }
            else if let server = part(4), let place = part(5).flatMap(RobloxLinks.validID) {
                let line = text.substring(with: text.lineRange(for: m.range))
                let join = RobloxJoin(place: place, server: server, date: dates.date(from: String(line.prefix { $0 != "," })) ?? Date(), closed: closed)
                closed = false
                if join.server != now?.server { found.append(join) }
                now = join
            }
        }
        return found
    }
}

/// A game's own page and name. Many games have more places than the one you start in.
struct RobloxPlace: Equatable {
    let root: String, name: String
    /// What kind of game Roblox says it is.
    var genre: String? = nil
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.httpCookieStorage = nil; c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c)
    }()
    private struct Universe: Decodable { let universeId: Int? }
    private struct Games: Decodable { struct Game: Decodable { let name: String, rootPlaceId: Int; var genre: String?, genre_l1: String?, genre_l2: String? }; let data: [Game] }
    /// Asks Roblox. Throws when it doesn't answer, so Nova can try again later.
    static func find(_ place: String) async throws -> RobloxPlace {
        func get<T: Decodable>(_ link: String) async throws -> T? {
            let (data, reply) = try await session.data(from: URL(string: link)!)
            let code = (reply as? HTTPURLResponse)?.statusCode ?? 0
            guard code != 429, code < 500 else { throw URLError(.badServerResponse) }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        let universe: Universe? = try await get("https://apis.roblox.com/universes/v1/places/\(place)/universe")
        guard let id = universe?.universeId, let games: Games = try await get("https://games.roblox.com/v1/games?universeIds=\(id)"), let game = games.data.first else {
            return RobloxPlace(root: place, name: "Place \(place)")
        }
        return RobloxPlace(root: String(game.rootPlaceId), name: String(game.name.prefix(70)), genre: [game.genre, game.genre_l1, game.genre_l2].compactMap { $0 }.joined(separator: " "))
    }
}

/// Knows which game you're in, and keeps your played games up to date.
@MainActor
final class GameWatch: ObservableObject {
    struct Playing: Equatable { let join: RobloxJoin, place: RobloxPlace }
    @Published private(set) var playing: Playing?
    @Published private(set) var serverPlace: String?
    private weak var store: LauncherStore?
    private let find: (String) async throws -> RobloxPlace
    private var timer: Timer?, games: RobloxGames, waiting: [RobloxJoin] = [], known: [String: RobloxPlace] = [:]
    private var counted: Date?, waitingTime = 0.0, askedAddress: String?
    private var asking = false, started = false, reading = false, retry = Date.distantPast
    init(store: LauncherStore, games: RobloxGames = RobloxGames(), find: @escaping (String) async throws -> RobloxPlace = RobloxPlace.find) {
        self.store = store; self.games = games; self.find = find
    }
    func start() {
        guard timer == nil else { return }
        store?.useLook(for: nil) // After a crash, a game's own look would still be on.
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(open: !NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").isEmpty) }
        }
        t.tolerance = 1; timer = t; RunLoop.main.add(t, forMode: .common); t.fire()
    }
    func stop() { timer?.invalidate(); timer = nil }
    /// For tests.
    func pretend(_ playing: Playing?) { self.playing = playing }
    /// Adds up the time in a game, and writes it down twice a minute and when you leave.
    func count(at date: Date, new: Playing?) {
        if let playing, let counted { let passed = date.timeIntervalSince(counted); if passed > 0, passed < 15 { waitingTime += passed } // A longer gap means that the Mac slept.
            if waitingTime >= 30 || (new?.place.root != playing.place.root && waitingTime > 0) { store?.addPlayTime(waitingTime, root: playing.place.root); waitingTime = 0 } }
        counted = new == nil ? nil : date
    }
    /// Asks where the server is, once for each server.
    func findServer() {
        guard store?.extras.place == true else { serverPlace = nil; askedAddress = nil; return }
        guard playing != nil, let address = games.address, address != askedAddress else { return }
        askedAddress = address; serverPlace = nil
        Task { let place = try? await ServerPlace.find(address); if askedAddress == address { serverPlace = place } }
    }
    /// The first time it also reads what you played while Nova was closed.
    func tick(open: Bool) {
        guard let store, !reading else { return }
        let since = store.state.playedUntil ?? .distantPast
        func add(_ joins: [RobloxJoin]) {
            for join in joins where join.date > since { waiting.removeAll { $0.place == join.place }; waiting.append(join) }
        }
        if !started {
            started = true; reading = true
            let before = games
            Task { // The logs can be big.
                let (joins, after) = await Task.detached { () -> ([RobloxJoin], RobloxGames) in var g = before; return (g.all(since: since), g) }.value
                games = after; reading = false; add(joins); tick(open: open)
            }
            return
        }
        if open { add(games.read()) }
        while let join = waiting.first, let place = known[join.place] { store.played(join, place); waiting.removeFirst() }
        let now = open ? games.now : nil, new = now.flatMap { join in known[join.place].map { Playing(join: join, place: $0) } }
        count(at: Date(), new: new)
        if playing?.place.root != new?.place.root { store.useLook(for: new?.place.root) }
        let before = playing; if playing != new { playing = new }
        if let new, before?.join.server != new.join.server { store.party.joined(new) }
        if playing == nil || games.address == nil { serverPlace = nil; askedAddress = nil } else { findServer() }
        guard !asking, Date() > retry, let unknown = waiting.first?.place ?? now?.place, known[unknown] == nil else { return }
        asking = true
        Task {
            if let place = try? await find(unknown) { known[unknown] = place } else { retry = Date().addingTimeInterval(30) }
            asking = false
            if known[unknown] != nil { tick(open: open) }
        }
    }
}

extension LauncherStore {
    /// Puts a game on top of your played games.
    func played(_ join: RobloxJoin, _ place: RobloxPlace) {
        var s = state
        s.playedUntil = max(join.date, s.playedUntil ?? .distantPast)
        if let i = s.games.firstIndex(where: { $0.placeID == place.root || $0.placeID == join.place }) {
            s.games[i].lastLaunched = max(join.date, s.games[i].lastLaunched ?? .distantPast)
        } else {
            s.games.append(GameEntry(name: place.name, placeID: place.root, lastLaunched: join.date, seen: true))
            // The oldest ones that Nova added by itself make room.
            let old = s.games.filter { $0.seen == true && !$0.favorite }.sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) }.dropFirst(40).map(\.id)
            s.games.removeAll { old.contains($0.id) }
        }
        if !join.closed, join.place == place.root { s.remember(ServerBookmark(placeID: join.place, serverID: join.server, name: place.name, date: join.date)) }
        state = s
    }
    /// What an invite in the chat starts with: the server you're in, or else the game you played last.
    var socialInvite: (link: String, game: String) { socialInvite(gameWatch.playing) }
    func socialInvite(_ playing: GameWatch.Playing?) -> (link: String, game: String) {
        if let now = playing {
            // Roblox only lets people start in a game's first place.
            let direct = !now.join.closed && now.join.place == now.place.root
            return ("https://www.roblox.com/games/start?placeId=\(now.place.root)" + (direct ? "&gameInstanceId=\(now.join.server)" : ""), now.place.name)
        }
        guard let game = lastPlayed else { return ("", "") }
        return (game.pageURL.absoluteString, game.name)
    }
    var lastPlayed: GameEntry? { state.games.filter { $0.lastLaunched != nil }.max { $0.lastLaunched! < $1.lastLaunched! } }
}

/// Shows the game you're in. Nothing when you aren't in one.
struct PlayingNow: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var watch: GameWatch
    var body: some View {
        if let place = watch.playing?.place {
            HStack(spacing: 12) {
                GameArtwork(placeID: place.root).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Playing now").font(store.font(11, .semibold)).foregroundStyle(store.accent)
                    Text(place.name).font(store.font(15, .bold)).lineLimit(1)
                    let time = store.state.playTime?[place.root], more = [time.map { "Played " + PlayTime.text($0) }, store.extras.place ? watch.serverPlace : nil].compactMap { $0 }
                    if !more.isEmpty { Text(more.joined(separator: " · ")).font(store.font(11)).foregroundStyle(.white.opacity(0.74)).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityElement(children: .combine)
        }
    }
}
