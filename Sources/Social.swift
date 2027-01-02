import SwiftUI
import AppKit
import WebKit
import Security
import Network

enum SocialKeychain {
    private static func query(_ origin: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.novalauncher.mac.social",
         kSecAttrAccount as String: origin.absoluteString]
    }
    /// Async so it runs off the main thread: macOS may ask for the Mac's password first, and Nova would freeze until it's answered.
    static func read(_ origin: URL) async -> String {
        dispatchPrecondition(condition: .notOnQueue(.main))
        var q = query(origin)
        q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func write(_ token: String, origin: URL) -> Bool {
        let q = query(origin)
        if token.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard token.range(of: #"^[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil else { return false }
        let data = Data(token.utf8)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = q; item[kSecValueData as String] = data
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

struct SocialPerson: Codable, Identifiable {
    let id: String
    let username: String
    let display: String
    let roblox: String
    var picture: String? = nil
}
private struct SocialHomeResponse: Codable {
    var me: SocialPerson
    var friends: [SocialPerson]
}
private final class SocialNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
@MainActor
final class SocialHomeClient: ObservableObject {
    @Published private(set) var me: SocialPerson?
    @Published private(set) var friends: [SocialPerson] = []
    @Published private(set) var message = "Add your Roblox account in Social to chat."
    private let delegate = SocialNoRedirect()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c, delegate: delegate, delegateQueue: nil)
    }()
    /// The bio code someone is in the middle of using, so changing page doesn't give them a new one.
    var claims: [URL: String] = [:]
    private var generation = UUID()
    /// Asks the chat server for `path`. A room's messages are at "messages?" and the room's id.
    func get(_ path: String, _ service: SocialService, _ token: String) async throws -> Data {
        let parts = path.split(separator: "?")
        var req = URLRequest(url: service.origin.appendingPathComponent("functions/v1/nova-social/api/\(parts[0])"))
        req.setValue(service.key, forHTTPHeaderField: "apikey"); req.setValue(token, forHTTPHeaderField: "x-nova-session")
        if parts.count > 1 { req.httpMethod = "POST"; req.setValue("application/json", forHTTPHeaderField: "Content-Type"); req.httpBody = try JSONEncoder().encode(["room": String(parts[1])]) }
        let (data, response) = try await session.data(for: req), status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else { throw URLError(status == 401 ? .userAuthenticationRequired : .badServerResponse) }
        return data
    }
    func post(_ path: String, _ body: [String: String], _ service: SocialService, _ token: String) async throws {
        var req = URLRequest(url: service.origin.appendingPathComponent("functions/v1/nova-social/api/\(path)")); req.httpMethod = "POST"; req.httpBody = try JSONEncoder().encode(body)
        req.setValue(service.key, forHTTPHeaderField: "apikey"); req.setValue(token, forHTTPHeaderField: "x-nova-session"); req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard (try await session.data(for: req).1 as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    }
    func refresh(_ service: SocialService?) async {
        let id = UUID(); generation = id
        var token = ""
        if let service { token = await SocialKeychain.read(service.origin) }
        guard id == generation else { return }
        guard let service, !token.isEmpty else {
            me = nil; friends = []; message = "Add your Roblox account in Social to chat."; return
        }
        do {
            let data = try await get("home", service, token)
            guard id == generation else { return }
            var result = try JSONDecoder().decode(SocialHomeResponse.self, from: data)
            let pictures = await ThumbnailService.shared.avatars(for: ([result.me] + result.friends).map(\.roblox))
            guard id == generation else { return }
            result.me.picture = pictures[result.me.roblox]
            for i in result.friends.indices { result.friends[i].picture = pictures[result.friends[i].roblox] }
            me = result.me; friends = result.friends; message = ""
        } catch {
            guard id == generation else { return }
            me = nil; friends = []; message = "Could not load Nova friends. Check Social settings."
        }
    }
}

extension LauncherStore {
    var socialService: SocialService? { SocialService(url: state.socialOrigin, key: state.socialPublishableKey) ?? .builtIn }
    var homeAppearance: LauncherAppearance {
        if let a = state.homeAppearance { return a }
        var a = LauncherAppearance(); a.backgroundKind = .solid; a.color = "#171424"; a.dim = 0
        return a
    }
    func homeBinding<T>(_ key: WritableKeyPath<LauncherAppearance, T>) -> Binding<T> {
        Binding(get: { self.homeAppearance[keyPath: key] }, set: { value in
            var a = self.homeAppearance; a[keyPath: key] = value; self.state.homeAppearance = a
        })
    }
    func openSocialChat(_ id: String) {
        socialFocusID = id; navigate(.social)
    }
}

struct SocialWebView: NSViewRepresentable {
    @EnvironmentObject var store: LauncherStore
    let service: SocialService
    var compact = false
    @Binding var error: String?
    func makeCoordinator() -> Coordinator { Coordinator(store: store, service: service, compact: compact, error: $error) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "nova")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator; view.uiDelegate = context.coordinator
        let coordinator = context.coordinator
        SocialStaticServer.shared.start { result in
            switch result {
            case .success(let url):
                coordinator.pageOrigin = url
                view.load(URLRequest(url: url))
            case .failure:
                coordinator.error.wrappedValue = "Could not start the chat window."
            }
        }
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "nova", contentWorld: .page)
        view.navigationDelegate = nil; view.uiDelegate = nil
    }
    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
        weak var store: LauncherStore?
        let service: SocialService
        var error: Binding<String?>
        var pageOrigin: URL
        let compact: Bool
        init(store: LauncherStore, service: SocialService, compact: Bool, error: Binding<String?>) {
            self.store = store; self.service = service; self.pageOrigin = service.origin
            self.compact = compact; self.error = error
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(SocialURL.sameOrigin(action.request.url, pageOrigin) ? .allow : .cancel)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError e: Error) {
            if (e as NSError).code != NSURLErrorCancelled { error.wrappedValue = "Could not open the chat window." }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { error.wrappedValue = nil }
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor securityOrigin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            let port = securityOrigin.port == 0 ? nil : securityOrigin.port
            var c = URLComponents(); c.scheme = securityOrigin.protocol; c.host = securityOrigin.host; c.port = port
            decisionHandler(type == .microphone && SocialURL.sameOrigin(c.url, pageOrigin) ? .prompt : .deny)
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, SocialURL.sameOrigin(message.frameInfo.request.url, pageOrigin),
                  let body = message.body as? [String: Any], let action = body["action"] as? String else {
                replyHandler(nil, "Invalid page."); return
            }
            switch action {
            case "config":
                replyHandler(["base": service.origin.appendingPathComponent("functions/v1/nova-social").absoluteString,
                              "key": service.key, "compact": compact, "share": store?.state.shareGame != false, "profile": compact ? "" : store?.socialFocusID ?? "",
                              "claim": store?.socialClient.claims[service.origin] ?? "", "read": (store?.state.chatMarks ?? [:]).mapValues(\.id)], nil)
            case "rooms":
                let list = (body["rooms"] as? [[String: Any]] ?? []).prefix(200).compactMap { r in (r["id"] as? String).map { ChatRoom(id: $0, kind: r["kind"] as? String ?? "dm", name: r["name"] as? String, last: r["last"] as? String) } }
                // A chat behind another app's window isn't read yet.
                let looking = compact ? store?.gameOverlay.chatOpen == true && store?.gameOverlay.visible == true : NSApp.isActive
                let seen = (body["seen"] as? [String: String]).flatMap { s in s["room"].map { (room: $0, mark: ChatMark(id: s["id"] ?? "", at: s["at"])) } }
                if let me = body["me"] as? String { store?.chatAlerts.told(list, me: me, seen: looking ? seen : nil) }
                replyHandler(true, nil)
            case "saveClaim": store?.socialClient.claims[service.origin] = body["claim"] as? String; replyHandler(true, nil)
            case "avatars":
                let ids = body["ids"] as? [String] ?? []
                Task { replyHandler(await ThumbnailService.shared.avatars(for: ids), nil) }
            case "readSession": Task { replyHandler(["token": await SocialKeychain.read(service.origin)], nil) }
            case "saveSession":
                guard let token = body["token"] as? String, SocialKeychain.write(token, origin: service.origin) else {
                    replyHandler(nil, "Could not save the session in Keychain."); return
                }
                store?.chatAlerts.signedIn(token)
                if let store { Task { await store.socialClient.refresh(service) } }
                replyHandler(true, nil)
            case "openInvite":
                guard let raw = body["url"] as? String, let url = SocialURL.invite(raw) else {
                    replyHandler(nil, "Invalid Roblox invite."); return
                }
                replyHandler(NSWorkspace.shared.open(url), nil)
            case "joinServer":
                guard let store, let place = body["place"] as? String, let server = body["server"] as? String else { replyHandler(nil, "Invalid server information."); return }
                store.joinServer(place: place, server: server, name: String((body["game"] as? String ?? "").prefix(70))); replyHandler(true, nil)
            case "share": store?.state.shareGame = body["on"] as? Bool == true ? nil : false; store?.chatAlerts.share(); replyHandler(true, nil)
            case "context": let invite = store?.socialInvite; replyHandler(["invite": invite?.link ?? "", "game": invite?.game ?? ""], nil)
            default: replyHandler(nil, "Unknown action.")
            }
        }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            guard SocialURL.sameOrigin(frame.request.url, pageOrigin) else { completionHandler(false); return }
            let alert = NSAlert(); alert.messageText = message; alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Cancel")
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {
            guard SocialURL.sameOrigin(frame.request.url, pageOrigin) else { completionHandler(nil); return }
            let alert = NSAlert(); alert.messageText = prompt
            let field = NSTextField(string: defaultText ?? ""); field.frame = CGRect(x: 0, y: 0, width: 330, height: 24)
            alert.accessoryView = field; alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Cancel")
            completionHandler(alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }
}

struct SocialHub: View {
    @EnvironmentObject var store: LauncherStore
    @State private var draft = ""
    @State private var publicKey = ""
    @State private var setup = false
    @State private var error: String?
    @State private var reload = UUID()
    private var resources: URL? { Bundle.main.resourceURL?.appendingPathComponent("Social/Supabase", isDirectory: true) }
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Nova Chat").font(store.font(19,.bold))
                Spacer()
                NovaButton(title: "Chat server", icon: "gearshape") { setup.toggle() }
                NovaButton(title: "Reload", icon: "arrow.clockwise") { error = nil; reload = UUID() }
            }.padding(.horizontal, 20)
            if setup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Run your own chat server").font(store.font(15,.bold))
                    Text("Most people can skip this. Put the setup files on your own free Supabase project, then enter its address and publishable key. Only people using the same server can chat with each other.")
                        .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                    TextField("https://your-project.supabase.co", text: $draft).textFieldStyle(.nova)
                    SecureField("Publishable or anon key", text: $publicKey).textFieldStyle(.roundedBorder)
                    HStack {
                        NovaButton(title: "Save", icon: "checkmark", primary: true) {
                            let key = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let service = SocialService(url: draft, key: key) else {
                                store.notify("Enter a Supabase project URL and a publishable or anon key."); return
                            }
                            connect(service)
                        }
                        if SocialService.builtIn != nil { NovaButton(title: "Use Nova's server") { connect(nil) } }
                        NovaButton(title: "Copy setup files", icon: "folder") { copySetup() }
                        NovaButton(title: "Setup guide", icon: "book") {
                            if let guide = resources?.appendingPathComponent("SETUP.md") { NSWorkspace.shared.open(guide) }
                        }
                    }
                }.padding(14).background(.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 20)
            }
            if let service = store.socialService, error == nil {
                SocialWebView(service: service, error: $error).id(service.origin.absoluteString + service.key + reload.uuidString + (store.socialFocusID ?? ""))
                    .clipShape(RoundedRectangle(cornerRadius: 26)).padding(.horizontal, 20).padding(.bottom, 14)
            } else {
                Text(error ?? "Nova Chat isn't online yet.").font(store.font(15,.semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            guard let own = SocialService(url: store.state.socialOrigin, key: store.state.socialPublishableKey) else { return }
            draft = own.origin.absoluteString; publicKey = own.key
        }
        .onDisappear { store.socialFocusID = nil }
    }
    private func connect(_ service: SocialService?) {
        store.state.socialOrigin = service?.origin.absoluteString; store.state.socialPublishableKey = service?.key
        store.socialFocusID = nil; error = nil; reload = UUID(); setup = false
        store.state.chatMarks = nil; store.chatAlerts.reload()
    }
    private func copySetup() {
        guard let resources else { return }
        let fm = FileManager.default
        let base = fm.homeDirectoryForCurrentUser.appendingPathComponent(".nova-social", isDirectory: true)
        var destination = base.appendingPathComponent("Supabase")
        do {
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) {
                destination = base.appendingPathComponent("Supabase-" + UUID().uuidString.prefix(8))
            }
            try fm.copyItem(at: resources, to: destination)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch { store.notify("Could not copy the setup files: " + error.localizedDescription) }
    }
}
