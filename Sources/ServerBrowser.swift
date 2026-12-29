import SwiftUI
import AppKit
import Foundation

enum ServerRegion: String, CaseIterable, Identifiable {
    case all = "All public servers", east = "US East", central = "US Central", west = "US West"
    case europe = "Europe", asia = "Asia", oceania = "Oceania", south = "South America"
    var id: String { rawValue }
    static func classify(country: String, city: String) -> ServerRegion? {
        let code = country.uppercased(), town = city.lowercased()
        if code == "US" {
            if ["ashburn","virginia","atlanta","miami","new york","newark","washington","columbus"].contains(where: town.contains) { return .east }
            if ["los angeles","san jose","seattle","phoenix","denver","las vegas","boardman"].contains(where: town.contains) { return .west }
            if ["dallas","chicago","kansas","houston"].contains(where: town.contains) { return .central }
            return nil
        }
        if ["DE","GB","UK","NL","FR","PL","IE","ES","IT","SE","FI","NO","DK"].contains(code) { return .europe }
        if ["JP","SG","HK","KR","IN","TW","TH","MY","ID","PH","VN","CN"].contains(code) { return .asia }
        if ["AU","NZ"].contains(code) { return .oceania }
        if ["BR","CL","AR","CO","PE","MX"].contains(code) { return .south }
        return nil
    }
}

struct PublicServer: Decodable, Identifiable {
    let id: String
    let maxPlayers: Int
    let playing: Int
    let ping: Double?
    let fps: Double?
    var location: String? = nil
    enum CodingKeys: String, CodingKey { case id, maxPlayers, playing, ping, fps }
}
struct ServerPage: Decodable {
    let data: [PublicServer]
    let nextPageCursor: String?
}

enum ServerLookup {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 18
        return URLSession(configuration: config)
    }()
    static func validServerID(_ id: String) -> Bool {
        UUID(uuidString: id) != nil && id.count == 36
    }
    private static func get<T: Decodable>(_ url: URL, as: T.Type) async throws -> T {
        let (bytes, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 429 { throw RobloxModError.message("Too many requests. Wait a moment and try again.") }
            if code == 403 { throw RobloxModError.message("The server lookup service denied access (403). Try the public list or try again later.") }
            throw RobloxModError.message("Server lookup failed (\(code)). Try again later.")
        }
        guard bytes.count < 10_000_000 else { throw RobloxModError.message("Server response was too large.") }
        return try JSONDecoder().decode(T.self, from: bytes)
    }
    static func publicPage(place: String, cursor: String?) async throws -> ServerPage {
        guard let id = RobloxLinks.validID(place) else { throw RobloxModError.message("Enter a valid place ID.") }
        var c = URLComponents(string: "https://games.roblox.com/v1/games/\(id)/servers/Public")!
        c.queryItems = [URLQueryItem(name: "sortOrder", value: "Asc"), URLQueryItem(name: "limit", value: "50")]
        if let cursor { c.queryItems?.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await get(c.url!, as: ServerPage.self)
    }
    private struct Datacenter: Decodable {
        struct Location: Decodable { let city: String; let country: String }
        let location: Location?
        let inactive: Bool?
    }
    private struct RegionResponse: Decodable {
        struct Server: Decodable { let server_id: String; let playing: Int; let max_players: Int }
        let servers: [Server]
    }
    static func regional(place: String, region: ServerRegion) async throws -> [PublicServer] {
        guard let id = RobloxLinks.validID(place), region != .all else { return [] }
        let centers = try await get(URL(string: "https://apis.rovalra.com/v1/datacenters/list")!, as: [Datacenter].self)
        var seenCities = Set<String>(), results: [PublicServer] = [], ids = Set<String>()
        let locations = centers.compactMap { dc -> Datacenter.Location? in
            guard dc.inactive != true, let loc = dc.location,
                  ServerRegion.classify(country: loc.country, city: loc.city) == region,
                  !loc.city.isEmpty, seenCities.insert(loc.country + ":" + loc.city).inserted else { return nil }
            return loc
        }
        for loc in locations.prefix(4) {
            var c = URLComponents(string: "https://apis.rovalra.com/v1/servers/region")!
            c.queryItems = [URLQueryItem(name: "place_id",value: id), URLQueryItem(name: "country",value: loc.country),
                            URLQueryItem(name: "city",value: loc.city), URLQueryItem(name: "cursor",value: "0")]
            let response = try await get(c.url!, as: RegionResponse.self)
            for s in response.servers where validServerID(s.server_id) && ids.insert(s.server_id).inserted {
                var server = PublicServer(id: s.server_id, maxPlayers: s.max_players, playing: s.playing, ping: nil, fps: nil)
                server.location = "\(loc.city), \(loc.country)"; results.append(server)
            }
            if !results.isEmpty { break }
        }
        return results
    }
}

extension LauncherStore {
    func isServerSaved(_ server: ServerBookmark) -> Bool {
        (state.savedServers ?? []).contains { $0.placeID == server.placeID && $0.serverID == server.serverID }
    }
    func toggleSavedServer(_ server: ServerBookmark) {
        guard RobloxLinks.validID(server.placeID) != nil, ServerLookup.validServerID(server.serverID) else { return }
        var saved = state.savedServers ?? []
        if isServerSaved(server) {
            saved.removeAll { $0.placeID == server.placeID && $0.serverID == server.serverID }
            notify("Server removed from saved.")
        } else {
            saved.insert(server, at: 0)
            saved = Array(saved.prefix(30))
            notify("Server saved.")
        }
        state.savedServers = saved
    }
    func joinServer(place: String, server: String, name: String) {
        guard let id = RobloxLinks.validID(place), ServerLookup.validServerID(server) else {
            notify("Invalid server information."); return
        }
        let deep = URL(string: "roblox://experiences/start?placeId=\(id)&gameInstanceId=\(server)")!
        var c = URLComponents(string: "https://www.roblox.com/games/start")!
        c.queryItems = [URLQueryItem(name: "placeId",value: id), URLQueryItem(name: "gameInstanceId",value: server)]
        let target = NSWorkspace.shared.urlForApplication(toOpen: deep) == nil ? c.url! : deep
        if mods.hasEnabledMods {
            guard let record = managedRecord, record.profile == mods else {
                navigate(.mods); notify("Build the current Roblox mods first."); return
            }
            openManaged(target, record: record)
        } else if !NSWorkspace.shared.open(target) {
            notify("Could not open Roblox."); return
        }
        gameOverlay.arm()
        let bookmark = ServerBookmark(placeID: id, serverID: server, name: name, date: Date())
        state.lastServer = bookmark
        var history = state.serverHistory ?? []
        history.removeAll { $0.placeID == id && $0.serverID == server }
        history.insert(bookmark, at: 0)
        state.serverHistory = Array(history.prefix(12))
        if let i = state.games.firstIndex(where: { $0.placeID == id }) { state.games[i].lastLaunched = Date() }
        notify("Opening server…")
    }
}

struct ServerBrowser: View {
    @EnvironmentObject var store: LauncherStore
    @State private var place = ""
    @State private var region: ServerRegion = .all
    @State private var servers: [PublicServer] = []
    @State private var cursor: String?
    @State private var loading = false
    @State private var message = ""
    @State private var loadedPlace = ""
    @State private var loadedRegion: ServerRegion = .all
    @State private var consentAlert = false
    private var lastGame: GameEntry? {
        store.state.games.filter { $0.lastLaunched != nil }.max { ($0.lastLaunched ?? .distantPast) < ($1.lastLaunched ?? .distantPast) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 16) {
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Label("Quick join",systemImage: "clock.arrow.circlepath").font(store.font(19,.bold))
                        if let game = lastGame {
                            HStack {
                                Text("Last launched · \(game.name)").font(store.font(13))
                                Spacer()
                                NovaButton(title: "Join game",icon: "play.fill") { store.launch(game) }
                            }
                        } else { Text("Launch a game from your library to enable quick join.").font(store.font(13)).foregroundStyle(.white.opacity(0.6)) }
                        if let last = store.state.lastServer {
                            HStack {
                                Text("Last selected server · \(last.name)").font(store.font(13))
                                Spacer()
                                NovaButton(title: "Rejoin server",icon: "arrow.clockwise") {
                                    store.joinServer(place: last.placeID,server: last.serverID,name: last.name)
                                }
                            }
                            Text("A server may close or fill before you rejoin.")
                                .font(store.font(11)).foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
                if !(store.state.savedServers ?? []).isEmpty || !(store.state.serverHistory ?? []).isEmpty {
                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Saved servers", systemImage: "star").font(store.font(18,.bold))
                            if (store.state.savedServers ?? []).isEmpty {
                                Text("Star a search result to save it.").font(store.font(12)).foregroundStyle(.white.opacity(0.6))
                            }
                            ForEach(store.state.savedServers ?? []) { server in HUDServerBookmarkRow(server: server) }
                            Divider()
                            Label("Recently joined", systemImage: "clock").font(store.font(16,.bold))
                            ForEach(store.state.serverHistory ?? []) { server in HUDServerBookmarkRow(server: server) }
                        }
                    }
                }
                Panel {
                    VStack(alignment: .leading,spacing: 13) {
                        Label("Find a server",systemImage: "network").font(store.font(19,.bold))
                        if !store.state.games.isEmpty {
                            Menu("Choose from library") {
                                ForEach(store.state.games) { game in Button(game.name) { place = game.placeID } }
                            }.fixedSize()
                        }
                        TextField("Roblox place ID or game link",text: $place).textFieldStyle(.roundedBorder)
                        Picker("Region",selection: $region) {
                            ForEach(ServerRegion.allCases) { Text($0.rawValue).tag($0) }
                        }
                        if region != .all && store.state.regionLookupConsent != true {
                            Text("Region lookup uses RoValra, a third-party service. It receives the place ID and your network address. Nova does not upload server contributions.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.65))
                            NovaButton(title: "Enable region lookup",icon: "checkmark") { consentAlert = true }
                        }
                        HStack {
                            NovaButton(title: loading ? "Searching…" : "Find servers",icon: "magnifyingglass",primary: true) { fetch(more: false) }
                                .disabled(loading || RobloxLinks.placeID(place) == nil || (region != .all && store.state.regionLookupConsent != true))
                            if store.state.regionLookupConsent == true {
                                NovaButton(title: "Disable region lookup") {
                                    store.state.regionLookupConsent = false
                                    region = .all; servers = []; cursor = nil; message = "Region lookup disabled."
                                }
                            }
                        }
                        if !message.isEmpty { Text(message).font(store.font(12)).foregroundStyle(.white.opacity(0.7)).textSelection(.enabled) }
                        Text("Public lists come from Roblox. Region results are approximate and depend on the lookup service.")
                            .font(store.font(11)).foregroundStyle(.white.opacity(0.52))
                    }
                }
                if !servers.isEmpty {
                    Panel {
                        VStack(alignment: .leading,spacing: 12) {
                            Label("Server results",systemImage: "server.rack").font(store.font(18,.bold))
                            ForEach(servers) { server in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading,spacing: 4) {
                                        Text(server.location ?? "Public server").font(store.font(14,.semibold))
                                        Text("\(server.playing)/\(server.maxPlayers) players · \(server.id.prefix(8))")
                                            .font(store.font(11)).foregroundStyle(.white.opacity(0.58))
                                    }
                                    Spacer()
                                    let bookmark = ServerBookmark(placeID: loadedPlace, serverID: server.id, name: displayName(loadedPlace), date: Date())
                                    Button { store.toggleSavedServer(bookmark) } label: {
                                        Image(systemName: store.isServerSaved(bookmark) ? "star.fill" : "star")
                                    }.buttonStyle(.plain).help("Toggle saved server")
                                    NovaButton(title: "Join",icon: "play.fill") {
                                        store.joinServer(place: loadedPlace,server: server.id,name: displayName(loadedPlace))
                                    }.disabled(server.playing >= server.maxPlayers)
                                }
                                Divider().opacity(0.35)
                            }
                            if cursor != nil && loadedRegion == .all {
                                NovaButton(title: "Load more") { fetch(more: true) }.disabled(loading)
                            }
                        }
                    }
                }
            }.padding(28)
        }
        .onAppear {
            if place.isEmpty { place = lastGame?.placeID ?? store.state.games.first?.placeID ?? "" }
            region = ServerRegion(rawValue: store.state.serverRegion ?? "") ?? .all
        }
        .onChange(of: region) { _, value in store.state.serverRegion = value.rawValue }
        .alert("Enable third-party region lookup?",isPresented: $consentAlert) {
            Button("Cancel",role: .cancel) {}
            Button("Enable") { store.state.regionLookupConsent = true }
        } message: {
            Text("When you search by region, Nova contacts apis.rovalra.com with the place ID and requested location. You can disable this anytime.")
        }
    }
    private func displayName(_ id: String) -> String {
        store.state.games.first(where: { $0.placeID == id })?.name ?? "Place \(id)"
    }
    private func fetch(more: Bool) {
        guard let id = RobloxLinks.placeID(place), !loading else { return }
        let selected = region
        guard selected == .all || store.state.regionLookupConsent == true else { return }
        let next = more ? cursor : nil
        loading = true; message = ""
        if !more { servers = []; cursor = nil; loadedPlace = id; loadedRegion = selected }
        Task {
            defer { loading = false }
            do {
                if selected == .all {
                    let page = try await ServerLookup.publicPage(place: id,cursor: next)
                    let existing = Set(servers.map(\.id))
                    servers += page.data.filter { ServerLookup.validServerID($0.id) && !existing.contains($0.id) }
                    cursor = page.nextPageCursor
                } else {
                    servers = try await ServerLookup.regional(place: id,region: selected)
                    cursor = nil
                }
                if servers.isEmpty { message = "No matching servers found. Try another place or region." }
            } catch { message = error.localizedDescription }
        }
    }
}
