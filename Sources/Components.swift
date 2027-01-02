import SwiftUI
import AppKit

struct NovaMark: Shape {
    func path(in r: CGRect) -> Path {
        let polygons: [[CGPoint]] = [
            [.init(x: 0.08,y: 0.87),.init(x: 0.29,y: 0.87),.init(x: 0.44,y: 0.30),.init(x: 0.25,y: 0.30)],
            [.init(x: 0.25,y: 0.30),.init(x: 0.46,y: 0.30),.init(x: 0.77,y: 0.74),.init(x: 0.56,y: 0.74)],
            [.init(x: 0.56,y: 0.74),.init(x: 0.77,y: 0.74),.init(x: 0.92,y: 0.14),.init(x: 0.71,y: 0.14)]
        ]
        var p = Path()
        for poly in polygons {
            p.addLines(poly.map { CGPoint(x: r.minX + $0.x*r.width, y: r.minY + $0.y*r.height) })
            p.closeSubpath()
        }
        return p
    }
}

struct BrandMark: View {
    @EnvironmentObject var store: LauncherStore
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27)
                .fill(LinearGradient(colors: [store.accent.opacity(0.30),store.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.27).strokeBorder(store.accent.opacity(0.5), lineWidth: 1)
            NovaMark().fill(LinearGradient(colors: [.white,store.secondary,store.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(size * 0.17)
        }
        .frame(width: size,height: size)
        .shadow(color: store.accent.opacity(store.theme.glow * 0.3), radius: 9)
    }
}

struct Eyebrow: View {
    @EnvironmentObject var store: LauncherStore
    var text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(1.7).foregroundStyle(store.accent)
    }
}

extension View {
    /// Apple's Liquid Glass on macOS 26 and later, and frosted glass before that. For panels and bars.
    @ViewBuilder func novaGlass(_ shape: some InsettableShape) -> some View {
        if #available(macOS 26.0, *) { glassEffect(.regular, in: shape).novaRim(shape) }
        else { background(.regularMaterial, in: shape).novaRim(shape) }
    }
    /// A drawn glass look for the small things on a panel. Real glass on glass looks muddy and costs more.
    func novaButtonGlass(_ shape: some InsettableShape, bright: Bool = false) -> some View {
        background(LinearGradient(colors: [.white.opacity(bright ? 0.27 : 0.17), .white.opacity(bright ? 0.15 : 0.07)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing), in: shape).novaRim(shape)
    }
    /// Light caught on the top left and bottom right edges.
    func novaRim(_ shape: some InsettableShape) -> some View {
        overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.08), .white.opacity(0.28)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1).allowsHitTesting(false))
    }
}

struct NovaFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).padding(.horizontal, 14).padding(.vertical, 8)
            .background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.18)))
    }
}
extension TextFieldStyle where Self == NovaFieldStyle { static var nova: NovaFieldStyle { .init() } }

struct Panel<Content: View>: View {
    @EnvironmentObject var store: LauncherStore
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .novaGlass(RoundedRectangle(cornerRadius: 26))
    }
}

struct NovaButton: View {
    @EnvironmentObject var store: LauncherStore
    var title: String
    var icon: String? = nil
    var primary = false
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 13,weight: .semibold)) }
                Text(title).font(store.font(13,.semibold))
            }
            .foregroundStyle(primary ? Color(hex: "#10121E") : .white.opacity(0.90))
            .padding(.horizontal,16).padding(.vertical,10)
            .background(LinearGradient(colors: primary ? [store.accent,store.secondary.opacity(0.85)] : [], startPoint: .topLeading,endPoint: .bottomTrailing), in: Capsule())
            .novaButtonGlass(Capsule(), bright: hovering)
            .shadow(color: primary ? store.accent.opacity(store.theme.glow * 0.30) : .clear, radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: store.theme.lowPower ? 0 : 0.16), value: hovering)
    }
}

struct RoundIcon: View {
    var icon: String
    var label: String
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14,weight: .semibold))
                .foregroundStyle(.white.opacity(hover ? 1 : 0.8))
                .frame(width: 34,height: 34).novaButtonGlass(Circle(), bright: hover)
        }.buttonStyle(.plain).onHover { hover = $0 }.help(label).accessibilityLabel(label)
    }
}

private func fraction(_ n: Int, _ salt: Int) -> Double {
    let x = sin(Double(n * 127 + salt * 71) * 0.781) * 43758.5453
    return x - floor(x)
}

struct WorkspaceBackdrop: View {
    @EnvironmentObject var store: LauncherStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder var body: some View {
        if store.appearance.backgroundKind == .theme { themeBackdrop }
        else { CustomBackdrop(appearance: store.appearance) }
    }
    private var themeBackdrop: some View {
        ZStack {
            store.background
            if (store.theme.shader ?? .aurora) != .off {
                ShaderBackground(theme: store.theme, reduceMotion: reduceMotion)
                    .allowsHitTesting(false)
            }
            if let data = store.theme.backgroundImage, let img = NSImage(data: data) {
                GeometryReader { g in
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: g.size.width,height: g.size.height).clipped()
                }.opacity(0.42)
                store.background.opacity(0.45)
            }
            // Color for the glass to pick up. A picture brings its own.
            let color = store.theme.backgroundImage == nil ? 1 : 0.3
            RadialGradient(colors: [store.accent.opacity(0.5 * color),.clear], center: .topTrailing, startRadius: 5,endRadius: 720)
            RadialGradient(colors: [store.secondary.opacity(0.36 * color),.clear], center: .bottomLeading, startRadius: 5,endRadius: 640)
            LinearGradient(stops: [.init(color: .clear,location: 0.34),.init(color: store.secondary.opacity(0.14 * color),location: 0.47),
                                   .init(color: store.accent.opacity(0.3 * color),location: 0.58),.init(color: .clear,location: 0.74)],
                           startPoint: .topLeading,endPoint: .bottomTrailing)
            Canvas { context, size in
                guard size.width > 0 && size.height > 0 else { return }
                for y in stride(from: 0.0, through: size.height, by: 27) {
                    for x in stride(from: 0.0, through: size.width, by: 27) {
                        context.fill(Path(ellipseIn: CGRect(x: x,y: y,width: 1,height: 1)), with: .color(.white.opacity(0.07)))
                    }
                }
            }.allowsHitTesting(false)
        }
    }
}

struct HeroOrbit: View {
    @EnvironmentObject var store: LauncherStore
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/24, paused: !store.theme.animated || store.theme.lowPower || systemReduce)) { tick in
            let secondary = store.secondary
            let time = store.theme.animated && !systemReduce && !store.theme.lowPower ? tick.date.timeIntervalSinceReferenceDate : 0
            Canvas { ctx, size in
                let center = CGPoint(x: size.width * 0.53, y: size.height * 0.51)
                let radius = min(size.width * 0.34, size.height * 0.43)
                guard radius > 0 else { return }
                let tilt = -0.23
                func project(_ lat: Double, _ lon: Double) -> CGPoint {
                    let a = lon + time.truncatingRemainder(dividingBy: 1000) * 0.16
                    let x = cos(lat) * sin(a)
                    let y = sin(lat) * 0.94 + cos(lat)*cos(a)*0.34
                    return CGPoint(x: center.x + radius*(x*cos(tilt)-y*sin(tilt)),
                                   y: center.y + radius*(x*sin(tilt)+y*cos(tilt)))
                }
                func line(_ points: [CGPoint], opacity: Double, width: CGFloat = 0.8) {
                    guard points.count > 1 else { return }
                    var p = Path(); p.addLines(points)
                    ctx.stroke(p, with: .color(secondary.opacity(opacity)), lineWidth: width)
                }
                for i in -5...5 {
                    let lat = Double(i) * .pi / 12
                    line((0...100).map { project(lat, Double($0)*2 * .pi/100) },opacity: 0.28)
                }
                for i in 0..<18 {
                    let lon = Double(i)*2 * .pi/18
                    line((0...64).map { project(-Double.pi/2 + Double($0)*Double.pi/64,lon) },opacity: 0.28)
                }
                for i in 0..<3 {
                    let w = radius * CGFloat(2.5 + Double(i)*0.24), h = radius * CGFloat(0.60 + Double(i)*0.07)
                    var ellipse = Path(ellipseIn: CGRect(x: -w/2,y: -h/2,width: w,height: h))
                    ellipse = ellipse.applying(CGAffineTransform(rotationAngle: -0.26).concatenating(CGAffineTransform(translationX: center.x,y: center.y)))
                    ctx.stroke(ellipse, with: .color(store.accent.opacity(0.55 - Double(i)*0.13)),lineWidth: 1)
                }
                for i in 0..<Int(store.theme.particles) {
                    let x = fraction(i,4)*size.width, y = fraction(i,7)*size.height
                    let d = CGFloat(1.2 + fraction(i,9)*2.1)
                    ctx.fill(Path(ellipseIn: CGRect(x: x,y: y,width: d,height: d)),with: .color(store.secondary.opacity(0.3 + fraction(i,2)*0.5)))
                }
            }
            .overlay {
                NovaMark().fill(LinearGradient(colors: [.white,store.secondary,store.accent],startPoint: .topLeading,endPoint: .bottomTrailing))
                    .frame(width: min(86,100),height: 86)
                    .shadow(color: store.accent.opacity(store.theme.glow),radius: 14)
            }
        }
        .allowsHitTesting(false)
    }
}

struct LaunchHero: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading,spacing: 10) {
                Eyebrow(text: "Launch deck")
                Text("Your launchpad.")
                    .font(store.font(34,.bold)).tracking(-1.4).foregroundStyle(.white)
                Text("Your Roblox collection, ready when you are.")
                    .font(store.font(14)).foregroundStyle(.white.opacity(0.74))
                HStack(spacing: 9) {
                    NovaButton(title: "Add a game",icon: "plus",primary: true) { store.showAdd = true }
                    NovaButton(title: "Themes",icon: "paintpalette") { store.navigate(.themes) }
                }.padding(.top, 3)
            }
            .padding(.leading,24).padding(.vertical,19)
            Spacer(minLength: 4)
            HeroOrbit().frame(width: 290)
        }
        .frame(height: 210)
        .background {
            ZStack {
                LinearGradient(colors: [store.surface,store.accent.opacity(0.20),store.background],startPoint: .topLeading,endPoint: .bottomTrailing)
                RadialGradient(colors: [store.accent.opacity(store.theme.glow * 0.35),.clear],center: .trailing,startRadius: 5,endRadius: 250)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28)).novaRim(RoundedRectangle(cornerRadius: 28))
    }
}

struct GameArtwork: View {
    @EnvironmentObject var store: LauncherStore
    var placeID: String
    @State private var image: NSImage?
    private var hue: Double { Double((UInt64(placeID) ?? 0) % 360) / 360 }
    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [Color(hue: hue,saturation: 0.65,brightness: 0.56),store.surface,store.accent.opacity(0.70)],startPoint: .topLeading,endPoint: .bottomTrailing)
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: g.size.width,height: g.size.height).clipped()
                } else {
                    Canvas { ctx, size in
                        for i in 0..<8 {
                            let x = CGFloat(i)*size.width/7
                            var p = Path(); p.move(to: .init(x:x,y:0)); p.addLine(to: .init(x:x-size.height,y:size.height))
                            ctx.stroke(p,with: .color(.white.opacity(0.11)),lineWidth: 1)
                        }
                    }
                    Image(systemName: "cube.transparent").font(.system(size: 50,weight: .light)).foregroundStyle(.white.opacity(0.74))
                }
                LinearGradient(colors: [.clear,.black.opacity(0.18)],startPoint: .top,endPoint: .bottom)
            }.clipped()
        }
        .task(id: "\(placeID)-\(store.state.showThumbnails)") {
            image = nil
            if store.state.showThumbnails { image = await ThumbnailService.shared.image(for: placeID) }
        }
    }
}

@MainActor
final class ThumbnailService {
    static let shared = ThumbnailService()
    private let cache = NSCache<NSString, NSImage>()
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c)
    }()
    private struct Response: Decodable {
        struct Item: Decodable {
            let targetId: Int, imageUrl: String?, state: String
            var link: URL? {
                guard state == "Completed", let url = imageUrl.flatMap(URL.init(string:)), url.scheme == "https",
                      let host = url.host?.lowercased(), host == "rbxcdn.com" || host.hasSuffix(".rbxcdn.com") else { return nil }
                return url
            }
        }
        let data: [Item]
    }
    private var avatars: [String: (link: String, found: Date)] = [:]
    /// Picture links by Roblox user ID. They're public, and kept for an hour.
    func avatars(for ids: [String]) async -> [String: String] {
        let ids = Set(ids.filter { RobloxLinks.validID($0) == $0 })
        avatars = avatars.filter { $0.value.found.timeIntervalSinceNow > -3600 }
        let missing = ids.filter { avatars[$0] == nil }.prefix(100).joined(separator: ",")
        if !missing.isEmpty, let url = URL(string: "https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds=\(missing)&size=150x150&format=Png&isCircular=false"),
           let (data, _) = try? await session.data(from: url), let found = try? JSONDecoder().decode(Response.self, from: data).data {
            for item in found { if let link = item.link { avatars[String(item.targetId)] = (link.absoluteString, Date()) } }
        }
        return avatars.filter { ids.contains($0.key) }.mapValues(\.link)
    }
    func image(for id: String) async -> NSImage? {
        guard RobloxLinks.validID(id) != nil else { return nil }
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let url = URL(string: "https://thumbnails.roblox.com/v1/places/gameicons?placeIds=\(id)&returnPolicy=PlaceHolder&size=256x256&format=Png&isCircular=false") else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let icon = try JSONDecoder().decode(Response.self, from: data).data.first?.link else { return nil }
            let (bytes, res) = try await session.data(from: icon)
            guard (res as? HTTPURLResponse)?.statusCode == 200, bytes.count < 8_000_000, let image = NSImage(data: bytes) else { return nil }
            cache.setObject(image,forKey: id as NSString)
            return image
        } catch { return nil }
    }
}

struct GameCard: View {
    @EnvironmentObject var store: LauncherStore
    var game: GameEntry
    var onRemove: () -> Void
    @State private var hover = false
    var body: some View {
        VStack(alignment: .leading,spacing: 0) {
            ZStack(alignment: .topTrailing) {
                GameArtwork(placeID: game.placeID).frame(height: 138).clipShape(RoundedRectangle(cornerRadius: 16))
                Button { store.toggleFavorite(game) } label: {
                    Image(systemName: game.favorite ? "star.fill" : "star")
                        .font(.system(size: 13,weight: .semibold))
                        .foregroundStyle(game.favorite ? Color(hex: "#FFD572") : .white)
                        .frame(width: 30,height: 30)
                        .background(.black.opacity(0.50),in: Circle())
                }.buttonStyle(.plain).padding(9).help("Toggle favorite")
            }
            VStack(alignment: .leading,spacing: 5) {
                Text(game.name).font(store.font(17,.bold)).foregroundStyle(.white).lineLimit(1)
                if let time = store.state.playTime?[game.placeID] { Text("Played \(PlayTime.text(time))").font(store.font(11,.semibold)).foregroundStyle(store.accent) }
                Text("PLACE  \(game.placeID)").font(.system(size: 10,weight: .medium,design: .monospaced))
                    .foregroundStyle(.white.opacity(0.74)).lineLimit(1)
                HStack {
                    NovaButton(title: "Play",icon: "play.fill",primary: true) { store.launch(game) }
                    Spacer()
                    Menu {
                        Button("Edit game") { store.editingGame = game }
                        Button("View on Roblox") { store.openPage(game) }
                        Divider()
                        Button("Remove",role: .destructive,action: onRemove)
                    } label: { Image(systemName: "ellipsis").frame(width: 30,height: 28) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }.padding(.top,6)
            }.padding(.horizontal,6).padding(.top,12).padding(.bottom,6)
        }
        .padding(8).novaGlass(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(hover ? store.accent.opacity(0.55) : .clear,lineWidth: 1).allowsHitTesting(false))
        .onHover { hover = $0 }
    }
}
