import SwiftUI
import AppKit

struct NovaHomeView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var backgroundEditor = false
    @State private var filter = "All"
    @State private var search = ""
    var body: some View {
        HomeFeed(client: store.socialClient, backgroundEditor: $backgroundEditor, filter: $filter, search: $search)
            .sheet(isPresented: $backgroundEditor) {
                HomeBackgroundEditor().environmentObject(store).frame(width: 470).padding(24)
                    .background(store.surface).foregroundStyle(.white)
            }
            .task(id: store.socialOrigin.absoluteString + (store.socialKey ?? "")) {
                while !Task.isCancelled {
                    await store.socialClient.refresh(origin: store.socialOrigin, key: store.socialKey)
                    try? await Task.sleep(for: .seconds(NSApp.isActive ? 20 : 60))
                }
            }
    }
}

private struct HomeFeed: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var client: SocialHomeClient
    @Binding var backgroundEditor: Bool
    @Binding var filter: String
    @Binding var search: String
    private var games: [GameEntry] {
        var list = store.state.games
        if filter == "Favorites" { list = list.filter(\.favorite) }
        if filter == "Recent" {
            list = list.filter { $0.lastLaunched != nil }.sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) }
        }
        if !search.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(search) } }
        return list
    }
    var body: some View {
        ZStack {
            CustomBackdrop(appearance: store.homeAppearance)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Eyebrow(text: "Nova home")
                            Text("Play and connect").font(store.font(27,.bold))
                        }
                        Spacer()
                        NovaButton(title: "Background", icon: "paintpalette") { backgroundEditor = true }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Nova friends", systemImage: "person.2.fill").font(store.font(19,.bold))
                            Spacer()
                            NovaButton(title: "Social", icon: "bubble.left.and.bubble.right") { store.navigate(.social) }
                        }
                        if let me = client.me {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 15) {
                                    ForEach(client.friends) { person in
                                        Button { store.openSocialProfile(person.username) } label: {
                                            VStack(spacing: 5) {
                                                SocialAvatar(person: person, size: 58)
                                                Text(person.display).font(store.font(12,.semibold)).lineLimit(1)
                                            }.frame(width: 82)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                            if client.friends.isEmpty { Text("No accepted Nova friends yet. Find someone in Social.").font(store.font(12)).foregroundStyle(.white.opacity(0.7)) }
                            Text("Linked as @\(me.username)").font(store.font(11)).foregroundStyle(.white.opacity(0.65))
                        } else {
                            Text(client.message).font(store.font(13)).foregroundStyle(.white.opacity(0.7))
                            NovaButton(title: "Link account in Social", icon: "person.crop.circle.badge.plus") { store.navigate(.social) }
                        }
                    }
                    Divider().opacity(0.4)
                    HStack {
                        Text("Your games").font(store.font(22,.bold))
                        Spacer()
                        NovaButton(title: "Add game", icon: "plus") { store.showAdd = true }
                    }
                    HStack {
                        Picker("Games", selection: $filter) {
                            ForEach(["All","Favorites","Recent"], id: \.self) { Text($0).tag($0) }
                        }.pickerStyle(.segmented).frame(maxWidth: 260)
                        Spacer()
                        TextField("Search games", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                    }
                    if games.isEmpty {
                        Text("No games match this view. Add a game or change the filter.")
                            .font(store.font(13)).foregroundStyle(.white.opacity(0.7))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 390), spacing: 14)], spacing: 14) {
                        ForEach(games) { game in HomeGameTile(game: game) }
                    }
                }.padding(22)
            }
        }
    }
}

struct SocialAvatar: View {
    let person: SocialPerson
    var size: CGFloat = 48
    var body: some View {
        Group {
            if let str = person.picture, let url = URL(string: str), url.scheme == "https", url.host == "tr.rbxcdn.com" {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { fallback }
            } else { fallback }
        }.frame(width: size, height: size).clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.2)))
    }
    private var fallback: some View {
        ZStack { Color(hex: "#44385F"); Text(String(person.display.prefix(1))).font(.system(size: size * 0.4, weight: .bold)) }
    }
}

private struct HomeGameTile: View {
    @EnvironmentObject var store: LauncherStore
    let game: GameEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GameArtwork(placeID: game.placeID).frame(height: 125).clipShape(RoundedRectangle(cornerRadius: 12))
            Text(game.name).font(store.font(16,.bold)).lineLimit(1)
            HStack {
                NovaButton(title: "Play", icon: "play.fill", primary: true) { store.launch(game) }
                Spacer()
                Button { store.toggleFavorite(game) } label: {
                    Image(systemName: game.favorite ? "star.fill" : "star")
                        .foregroundStyle(game.favorite ? Color(hex: "#FFD572") : .white)
                }.buttonStyle(.plain).help("Toggle favorite")
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct HomeBackgroundEditor: View {
    @EnvironmentObject var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Home background", systemImage: "paintpalette").font(store.font(22,.bold))
            Text("Changes appear live behind your Nova home feed.").font(store.font(13)).foregroundStyle(.white.opacity(0.7))
            Picker("Background", selection: store.homeBinding(\.backgroundKind)) {
                ForEach([BackgroundKind.solid, .gradient, .image, .video]) { Text($0.rawValue).tag($0) }
            }
            HexEditor(label: "Base color", value: store.homeBinding(\.color))
            if store.homeAppearance.backgroundKind == .gradient {
                HexEditor(label: "Second color", value: store.homeBinding(\.secondColor))
            }
            if [.image, .video].contains(store.homeAppearance.backgroundKind) {
                NovaButton(title: "Choose " + store.homeAppearance.backgroundKind.rawValue.lowercased(), icon: "photo") {
                    let video = store.homeAppearance.backgroundKind == .video
                    if let name = store.importBackdrop(video: video) { store.homeBinding(\.mediaFile).wrappedValue = name }
                }
                Text("Images up to 20 MB and muted looping videos up to 150 MB.")
                    .font(store.font(11)).foregroundStyle(.white.opacity(0.65))
            }
            SettingSlider(label: "Darken background", value: store.homeBinding(\.dim), range: 0...0.85) { "\(Int($0 * 100))%" }
            HStack {
                NovaButton(title: "Reset") { store.state.homeAppearance = nil }
                Spacer()
                NovaButton(title: "Done", primary: true) { dismiss() }
            }
        }
    }
}
