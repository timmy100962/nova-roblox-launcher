import SwiftUI
import AppKit
import WebKit
import Security
import Network
import AuthenticationServices

enum SocialKeychain {
    private static func query(_ origin: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.novalauncher.mac.social",
         kSecAttrAccount as String: origin.absoluteString]
    }
    static func read(_ origin: URL) -> String {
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
    let picture: String?
}
private struct SocialHomeResponse: Codable {
    let me: SocialPerson
    let friends: [SocialPerson]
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
    @Published private(set) var message = "Link your Roblox account in Social."
    private let delegate = SocialNoRedirect()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c, delegate: delegate, delegateQueue: nil)
    }()
    private var generation = UUID()
    func refresh(origin: URL, key: String? = nil) async {
        let id = UUID(); generation = id
        let token = SocialKeychain.read(origin)
        guard !token.isEmpty else {
            me = nil; friends = []; message = "Link your Roblox account in Social."; return
        }
        do {
            let base = key == nil ? origin : origin.appendingPathComponent("functions/v1/nova-social")
            var req = URLRequest(url: base.appendingPathComponent("api/home"))
            if let key {
                req.setValue(key, forHTTPHeaderField: "apikey"); req.setValue(token, forHTTPHeaderField: "x-nova-session")
            } else { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
            let (data, response) = try await session.data(for: req)
            guard id == generation else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.userAuthenticationRequired) }
            let result = try JSONDecoder().decode(SocialHomeResponse.self, from: data)
            me = result.me; friends = result.friends; message = friends.isEmpty ? "No accepted Nova friends yet." : ""
        } catch {
            guard id == generation else { return }
            me = nil; friends = []; message = "Could not load Nova friends. Check Social settings."
        }
    }
}

extension LauncherStore {
    var socialOrigin: URL { SocialURL.origin(state.socialOrigin ?? "") ?? URL(string: "http://localhost:8787")! }
    var socialKey: String? {
        guard let key = state.socialPublishableKey, SocialURL.publicKey(key) else { return nil }
        return key
    }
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
    func openSocialProfile(_ username: String) {
        socialFocusUsername = username; navigate(.social)
    }
    var socialInvite: String {
        if let s = state.lastServer, RobloxLinks.validID(s.placeID) != nil, ServerLookup.validServerID(s.serverID) {
            return "https://www.roblox.com/games/start?placeId=\(s.placeID)&gameInstanceId=\(s.serverID)"
        }
        if let game = state.games.filter({ $0.lastLaunched != nil }).max(by: { ($0.lastLaunched ?? .distantPast) < ($1.lastLaunched ?? .distantPast) }) {
            return game.pageURL.absoluteString
        }
        return ""
    }
}

struct SocialWebView: NSViewRepresentable {
    @EnvironmentObject var store: LauncherStore
    var compact = false
    @Binding var error: String?
    func makeCoordinator() -> Coordinator { Coordinator(store: store, origin: store.socialOrigin, compact: compact, error: $error) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "nova")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator; view.uiDelegate = context.coordinator
        if store.socialKey != nil {
            let coordinator = context.coordinator
            SocialStaticServer.shared.start { result in
                switch result {
                case .success(let url):
                    coordinator.pageOrigin = url
                    view.load(URLRequest(url: url))
                case .failure:
                    coordinator.error.wrappedValue = "Could not start the local Social window."
                }
            }
            return view
        }
        var c = URLComponents(url: store.socialOrigin, resolvingAgainstBaseURL: false)!
        c.path = "/"
        var query: [URLQueryItem] = []
        if compact { query.append(URLQueryItem(name: "compact", value: "1")) }
        if let username = store.socialFocusUsername, !compact {
            query.append(URLQueryItem(name: "profile", value: username))
        }
        if !query.isEmpty { c.queryItems = query }
        view.load(URLRequest(url: c.url!))
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading(); coordinator.signIn?.cancel()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "nova", contentWorld: .page)
        view.navigationDelegate = nil; view.uiDelegate = nil
    }
    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply, ASWebAuthenticationPresentationContextProviding {
        var signIn: ASWebAuthenticationSession?
        private weak var window: NSWindow?
        weak var store: LauncherStore?
        let origin: URL
        var error: Binding<String?>
        var pageOrigin: URL
        let compact: Bool
        init(store: LauncherStore, origin: URL, compact: Bool, error: Binding<String?>) {
            self.store = store; self.origin = origin; self.pageOrigin = origin
            self.compact = compact; self.error = error
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(SocialURL.sameOrigin(action.request.url, pageOrigin) ? .allow : .cancel)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError e: Error) {
            if (e as NSError).code != NSURLErrorCancelled { error.wrappedValue = "Could not connect to the Nova Social service." }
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
                if let key = store?.socialKey {
                    replyHandler(["mode": "supabase", "base": origin.appendingPathComponent("functions/v1/nova-social").absoluteString,
                                  "key": key, "compact": compact, "profile": store?.socialFocusUsername ?? "",
                                  "username": store?.socialJoin?.username ?? "", "code": store?.socialJoin?.code ?? ""], nil)
                } else { replyHandler(["mode": "legacy"], nil) }
            case "copyInvite":
                guard let key = store?.socialKey, let username = body["username"] as? String, let code = body["code"] as? String,
                      let invite = SocialInvite(url: origin.absoluteString, key: key, username: username, code: code) else {
                    replyHandler(nil, "Invalid invite."); return
                }
                NSPasteboard.general.clearContents()
                replyHandler(NSPasteboard.general.setString(invite.text, forType: .string), nil)
            case "readSession": replyHandler(["token": SocialKeychain.read(origin)], nil)
            case "saveSession":
                guard let token = body["token"] as? String, SocialKeychain.write(token, origin: origin) else {
                    replyHandler(nil, "Could not save the session in Keychain."); return
                }
                if !token.isEmpty { store?.socialJoin = nil }
                if let store { Task { await store.socialClient.refresh(origin: origin, key: store.socialKey) } }
                replyHandler(true, nil)
            case "openAuth":
                guard let raw = body["url"] as? String, let url = URL(string: raw),
                      SocialURL.sameOrigin(url, origin), url.path == "/auth/start",
                      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "state" && ($0.value?.count ?? 0) == 43 }) == true else {
                    replyHandler(nil, "Invalid sign-in link."); return
                }
                replyHandler(NSWorkspace.shared.open(url), nil)
            case "robloxSignIn":
                guard let id = body["clientID"] as? String, let request = RobloxSignIn(clientID: id) else {
                    replyHandler(nil, "Roblox sign-in is not set up correctly on this service."); return
                }
                // The page may only be answered once, whether the window closes, fails to open or finishes.
                var reply: ((Any?, String?) -> Void)? = replyHandler
                window = message.webView?.window
                signIn?.cancel()
                signIn = ASWebAuthenticationSession(url: request.url, callbackURLScheme: RobloxSignIn.scheme) { answer, _ in
                    Task { @MainActor in
                        if let code = answer.flatMap(request.code) { reply?(["code": code, "verifier": request.verifier], nil) }
                        else { reply?(nil, "Roblox sign-in was not finished. Try again.") }
                        reply = nil
                    }
                }
                signIn?.presentationContextProvider = self
                if signIn?.start() != true { reply?(nil, "Could not open Roblox sign-in."); reply = nil }
            case "openInvite":
                guard let raw = body["url"] as? String, let url = SocialURL.invite(raw) else {
                    replyHandler(nil, "Invalid Roblox invite."); return
                }
                replyHandler(NSWorkspace.shared.open(url), nil)
            case "context": replyHandler(["invite": store?.socialInvite ?? ""], nil)
            default: replyHandler(nil, "Unknown action.")
            }
        }
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window ?? ASPresentationAnchor() }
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

@MainActor
final class LocalSocialService: ObservableObject {
    static let shared = LocalSocialService()
    @Published private(set) var running = false
    @Published var message = ""
    private var process: Process?
    static var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".nova-social", isDirectory: true) }
    static var resources: URL? { Bundle.main.resourceURL?.appendingPathComponent("Social", isDirectory: true) }
    func openFolder() {
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let sample = Self.resources?.appendingPathComponent("service.env.example") {
                let target = Self.folder.appendingPathComponent("service.env")
                if !FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.copyItem(at: sample, to: target)
                    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
                }
            }
            NSWorkspace.shared.open(Self.folder)
        } catch { message = "Could not open the service settings folder." }
    }
    func start() {
        guard process == nil, let resources = Self.resources else { return }
        let env = Self.folder.appendingPathComponent("service.env")
        guard FileManager.default.fileExists(atPath: env.path) else { message = "Open the setup folder first."; return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? [])
            .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        let nodes = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node",
                     home.appendingPathComponent(".volta/bin/node").path] +
            versions.map { nvm.appendingPathComponent($0 + "/bin/node").path }
        guard let node = nodes.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            message = "Install Node.js 22.13 or later to run the local service."; return
        }
        let p = Process(); p.executableURL = URL(fileURLWithPath: node)
        p.arguments = ["--env-file=" + env.path, resources.appendingPathComponent("server.mjs").path]
        p.currentDirectoryURL = Self.folder
        let log = Self.folder.appendingPathComponent("service.log")
        if !FileManager.default.fileExists(atPath: log.path) {
            FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: log) else { message = "Could not open the service log."; return }
        handle.seekToEndOfFile(); p.standardOutput = handle; p.standardError = handle
        p.terminationHandler = { [weak self] _ in
            try? handle.close()
            Task { @MainActor in self?.process = nil; self?.running = false }
        }
        do { try p.run(); process = p; running = true; message = "Local service started. Check service.log if it stops." }
        catch { try? handle.close(); message = "Could not start Node.js." }
    }
    func stop() { process?.terminate() }
}

struct SocialHub: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject private var local = LocalSocialService.shared
    @State private var draft = ""
    @State private var publicKey = ""
    @State private var invite = ""
    @State private var useSupabase = true
    @State private var setup = false
    @State private var error: String?
    @State private var reload = UUID()
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Nova Social").font(store.font(19,.bold))
                Spacer()
                NovaButton(title: "Service settings", icon: "gearshape") { setup.toggle() }
                NovaButton(title: "Reload", icon: "arrow.clockwise") { error = nil; reload = UUID() }
            }.padding(.horizontal, 20)
            if setup {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Connection", selection: $useSupabase) {
                            Text("Supabase").tag(true)
                            Text("Local / existing service").tag(false)
                        }.pickerStyle(.segmented)
                        if useSupabase {
                            Text("Join with an invite").font(store.font(15,.bold))
                            HStack {
                                TextField("Paste the invite you were sent", text: $invite).textFieldStyle(.roundedBorder)
                                NovaButton(title: "Join", icon: "person.badge.plus", primary: true) {
                                    guard let join = SocialInvite(text: invite) else { store.notify("That invite isn't complete. Copy the whole line and try again."); return }
                                    store.socialJoin = join; invite = ""; draft = join.url; publicKey = join.key
                                    connect(join.url, key: join.key)
                                }
                            }
                            Divider()
                            Text("Run your own").font(store.font(15,.bold))
                            Text("Put the setup files on your Supabase project, then enter its project URL and publishable key. You invite each person by Roblox username.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.65))
                            TextField("https://your-project.supabase.co", text: $draft).textFieldStyle(.roundedBorder)
                            SecureField("Publishable or anon key", text: $publicKey).textFieldStyle(.roundedBorder)
                            HStack {
                                NovaButton(title: "Save connection", icon: "checkmark", primary: true) {
                                    let key = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard let url = SocialURL.supabase(draft), SocialURL.publicKey(key) else {
                                        store.notify("Enter a Supabase project URL and a publishable or anon key."); return
                                    }
                                    connect(url.absoluteString, key: key)
                                }
                                NovaButton(title: "Copy setup files", icon: "folder") { copySetup() }
                                NovaButton(title: "Setup guide", icon: "book") { openGuide("Supabase/SETUP.md") }
                            }
                        } else {
                            Text("Service address").font(store.font(15,.bold))
                            Text("Connect to your trusted existing Nova Social service or the local test address.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.65))
                            TextField("https://your-service.example", text: $draft).textFieldStyle(.roundedBorder)
                            NovaButton(title: "Save address", icon: "checkmark", primary: true) {
                                guard let url = SocialURL.origin(draft) else { store.notify("Use an HTTPS address or localhost."); return }
                                connect(url.absoluteString, key: nil)
                            }
                            Divider()
                            Text("Local service setup").font(store.font(15,.bold))
                            Text("Register a Roblox OAuth app and configure the local environment file. Node.js 22.13 or later is required. Voice also needs a TURN relay.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.65))
                            HStack {
                                NovaButton(title: "Open setup folder", icon: "folder") { local.openFolder() }
                                NovaButton(title: local.running ? "Stop local service" : "Start local service", icon: "terminal") {
                                    if local.running { local.stop() } else { local.start() }
                                }
                                NovaButton(title: "Setup guide", icon: "book") { openGuide("SETUP.md") }
                            }
                            if !local.message.isEmpty { Text(local.message).font(store.font(12)).foregroundStyle(store.accent) }
                        }
                    }.padding(14)
                }.frame(maxHeight: 350).background(.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 20).layoutPriority(1)
            }
            if let error {
                VStack(spacing: 10) {
                    Text(error).font(store.font(15,.semibold))
                    Text("Open Service settings to connect or start a configured local service.")
                        .font(store.font(12)).foregroundStyle(.white.opacity(0.65))
                    NovaButton(title: "Service settings") { setup = true }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SocialWebView(error: $error).id(store.socialOrigin.absoluteString + (store.socialKey ?? "") + reload.uuidString + (store.socialFocusUsername ?? ""))
                    .clipShape(RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 20).padding(.bottom, 14)
            }
        }
        .onAppear {
            useSupabase = store.socialKey != nil || store.state.socialOrigin == nil
            draft = useSupabase && store.socialKey == nil ? "" : store.socialOrigin.absoluteString
            publicKey = store.socialKey ?? ""
            if store.state.socialOrigin == nil { setup = true; error = "Set up Nova Social to connect." }
        }
        .onDisappear { store.socialFocusUsername = nil }
    }
    private func connect(_ origin: String, key: String?) {
        store.state.socialOrigin = origin; store.state.socialPublishableKey = key
        store.socialFocusUsername = nil; error = nil; reload = UUID(); setup = false
    }
    private func openGuide(_ path: String) {
        if let url = LocalSocialService.resources?.appendingPathComponent(path) { NSWorkspace.shared.open(url) }
    }
    private func copySetup() {
        guard let source = LocalSocialService.resources?.appendingPathComponent("Supabase") else { return }
        let fm = FileManager.default
        let base = LocalSocialService.folder
        var destination = base.appendingPathComponent("Supabase")
        do {
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) {
                destination = base.appendingPathComponent("Supabase-" + UUID().uuidString.prefix(8))
            }
            try fm.copyItem(at: source, to: destination)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch { store.notify("Could not copy the setup files: " + error.localizedDescription) }
    }
}

struct HUDSocialView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var error: String?
    @State private var reload = UUID()
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                NovaButton(title: "Full Social", icon: "arrow.up.right.square") { store.gameOverlay.openSettings(.social) }
                NovaButton(title: "Reload") { error = nil; reload = UUID() }
            }.padding(.horizontal, 8)
            if let error {
                Text(error).font(store.font(11)).padding(10)
            } else {
                SocialWebView(compact: true, error: $error).id(store.socialOrigin.absoluteString + (store.socialKey ?? "") + reload.uuidString)
            }
        }
    }
}
