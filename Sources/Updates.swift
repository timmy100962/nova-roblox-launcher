import SwiftUI
import AppKit

/// Looks on GitHub whether there's a newer Nova, and tells you once for each version. It never installs anything by itself.
@MainActor
final class UpdateCheck: ObservableObject {
    static let page = URL(string: "https://api.github.com/repos/timmy100962/nova-roblox-launcher/releases/latest")!
    static let command = "curl -fsSL https://raw.githubusercontent.com/timmy100962/nova-roblox-launcher/main/install.sh | sh"
    /// The newer version, or nothing when you have the newest.
    @Published private(set) var newest: String?
    private weak var store: LauncherStore?
    private let ask: () async throws -> String?, mine: String, tell: (String) -> Void
    private var next = Date.distantPast, asking = false
    private struct Release: Decodable { let tag_name: String }
    /// `ask` gives the newest version, like "v3.11". Tests bring their own.
    init(store: LauncherStore, mine: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", ask: (() async throws -> String?)? = nil, tell: ((String) -> Void)? = nil) {
        self.store = store; self.mine = mine
        self.ask = ask ?? {
            var request = URLRequest(url: Self.page); request.timeoutInterval = 18; request.cachePolicy = .reloadIgnoringLocalCacheData; request.setValue("Nova-Launcher", forHTTPHeaderField: "User-Agent")
            return try JSONDecoder().decode(Release.self, from: try await URLSession(configuration: .ephemeral).data(for: request).0).tag_name
        }
        self.tell = tell ?? { ChatAlerts.notice("Nova \($0) is here", "Open Nova to see how to update. Your settings are kept.", .home) }
    }
    /// "3.10" is newer than "3.9", and "3.10" is the same as "3.10.0".
    nonisolated static func newer(_ found: String?, than mine: String?) -> Bool {
        func parts(_ s: String?) -> [Int]? {
            var s = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines); if s.first == "v" || s.first == "V" { s.removeFirst() }
            let p = s.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...4).contains(p.count), p.allSatisfy({ (1...6).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
            return p.map { Int($0)! } + Array(repeating: 0, count: 4 - p.count)
        }
        guard let a = parts(found), let b = parts(mine) else { return false }
        return b.lexicographicallyPrecedes(a)
    }
    /// Asks when Nova opens and then every six hours.
    func tick(now: Date = Date()) {
        guard store?.state.updateChecks != false else { newest = nil; next = .distantPast; return }
        guard !asking, now > next else { return }
        asking = true
        Task {
            defer { asking = false }
            guard let found = try? await ask() else { next = now.addingTimeInterval(1800); return }
            next = now.addingTimeInterval(6 * 3600)
            let version = found.trimmingCharacters(in: CharacterSet(charactersIn: "vV \n"))
            guard Self.newer(version, than: mine) else { newest = nil; return }
            newest = version; if store?.state.updateTold != version { store?.state.updateTold = version; tell(version) }
        }
    }
}

struct UpdateNote: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var updates: UpdateCheck
    var body: some View {
        if let version = updates.newest {
            Panel {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Nova \(version) is here", systemImage: "arrow.down.circle.fill").font(store.font(17, .bold))
                    Text("To update: 1. Copy the command. 2. Quit Nova. 3. Open Terminal, paste it and press Return. Your games and settings are kept.")
                        .font(store.font(12)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        NovaButton(title: "Copy the command", icon: "doc.on.doc", primary: true) {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(UpdateCheck.command, forType: .string); store.notify("Copied. Now quit Nova and paste it in Terminal.")
                        }
                        NovaButton(title: "See what's new", icon: "arrow.up.right") { NSWorkspace.shared.open(URL(string: "https://github.com/timmy100962/nova-roblox-launcher/releases/latest")!) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
