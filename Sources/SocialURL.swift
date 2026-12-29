import Foundation
import CryptoKit

enum SocialURL {
    static func origin(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var c = URLComponents(string: trimmed), let scheme = c.scheme?.lowercased(),
              let host = c.host?.lowercased(), !host.isEmpty, c.user == nil, c.password == nil,
              c.query == nil, c.fragment == nil, c.path.isEmpty || c.path == "/",
              scheme == "https" || (scheme == "http" && ["localhost","127.0.0.1","::1","[::1]"].contains(host)) else { return nil }
        c.scheme = scheme; c.host = host; c.path = ""
        return c.url
    }
    static func supabase(_ value: String) -> URL? {
        guard let url = origin(value), url.scheme == "https", url.port == nil,
              let host = url.host, host.range(of: #"^[a-z0-9]{20}\.supabase\.co$"#, options: .regularExpression) != nil else { return nil }
        return url
    }
    static func publicKey(_ value: String) -> Bool {
        if value.range(of: #"^sb_publishable_[A-Za-z0-9_-]{20,}$"#, options: .regularExpression) != nil { return true }
        let parts = value.split(separator: ".")
        guard parts.count == 3 else { return false }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return json["role"] as? String == "anon"
    }
    static func sameOrigin(_ a: URL?, _ b: URL) -> Bool {
        guard let a, let x = URLComponents(url: a, resolvingAgainstBaseURL: false),
              let y = URLComponents(url: b, resolvingAgainstBaseURL: false) else { return false }
        func port(_ c: URLComponents) -> Int { c.port ?? (c.scheme?.lowercased() == "https" ? 443 : 80) }
        return x.scheme?.lowercased() == y.scheme?.lowercased() && x.host?.lowercased() == y.host?.lowercased() && port(x) == port(y)
    }
    static func invite(_ value: String) -> URL? {
        guard value.count <= 500, let c = URLComponents(string: value), c.scheme == "https",
              c.host?.lowercased() == "www.roblox.com", c.user == nil, c.password == nil,
              c.port == nil, c.fragment == nil else { return nil }
        let q = Dictionary((c.queryItems ?? []).compactMap { item in item.value.map { (item.name, $0) } }, uniquingKeysWith: { a, _ in a })
        if c.path == "/share" {
            guard q["type"] == "Server", let code = q["code"], code.range(of: #"^[A-Za-z0-9_-]{1,100}$"#, options: .regularExpression) != nil else { return nil }
            var out = URLComponents(); out.scheme = "https"; out.host = "www.roblox.com"; out.path = "/share"
            out.queryItems = [URLQueryItem(name: "code", value: code), URLQueryItem(name: "type", value: "Server")]
            return out.url
        }
        let parts = c.path.split(separator: "/")
        let place: String?
        if parts.count >= 2, parts[0] == "games", parts[1] != "start" { place = String(parts[1]) }
        else if c.path == "/games/start" { place = q["placeId"] }
        else { return nil }
        guard let place, place.count <= 20, RobloxLinks.validID(place) != nil else { return nil }
        if let instance = q["gameInstanceId"], UUID(uuidString: instance) == nil { return nil }
        if let code = q["privateServerLinkCode"], code.range(of: #"^[A-Za-z0-9_-]{1,100}$"#, options: .regularExpression) == nil { return nil }
        var out = URLComponents(); out.scheme = "https"; out.host = "www.roblox.com"; out.path = "/games/start"
        out.queryItems = [URLQueryItem(name: "placeId", value: place)]
        if let id = q["gameInstanceId"] { out.queryItems?.append(URLQueryItem(name: "gameInstanceId", value: id)) }
        if let code = q["privateServerLinkCode"] { out.queryItems?.append(URLQueryItem(name: "privateServerLinkCode", value: code)) }
        return out.url
    }
}

/// Roblox's official sign-in. Nova gets a one-use code back, never a password or cookie.
struct RobloxSignIn {
    static let scheme = "novalauncher"
    private static let callback = scheme + "://oauth/callback"
    let url: URL, verifier: String
    private let state: String
    init?(clientID: String) {
        guard clientID.range(of: #"^[0-9]{1,30}$"#, options: .regularExpression) != nil else { return nil }
        verifier = Self.random(); state = Self.random()
        var c = URLComponents(string: "https://apis.roblox.com/oauth/v1/authorize")!
        c.queryItems = [URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "redirect_uri", value: Self.callback),
                        URLQueryItem(name: "scope", value: "openid profile"), URLQueryItem(name: "response_type", value: "code"),
                        URLQueryItem(name: "state", value: state), URLQueryItem(name: "code_challenge", value: Self.challenge(verifier)),
                        URLQueryItem(name: "code_challenge_method", value: "S256")]
        url = c.url!
    }
    func code(from answer: URL) -> String? {
        guard answer.absoluteString.hasPrefix(Self.callback + "?"),
              let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems,
              items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else { return nil }
        return code
    }
    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }
    private static func random() -> String { SymmetricKey(size: .bits256).withUnsafeBytes { base64URL(Data($0)) } }
    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// The one line an owner sends a friend: where the service is, its public key, and their one-time code.
struct SocialInvite: Codable, Equatable {
    let url: String, key: String, username: String, code: String
    private static let prefix = "nova1."
    init?(url: String, key: String, username: String, code: String) {
        guard let origin = SocialURL.supabase(url), SocialURL.publicKey(key),
              username.range(of: #"^[A-Za-z0-9_]{1,20}$"#, options: .regularExpression) != nil,
              code.range(of: #"^NOVA(-[0-9A-F]{4}){3}$"#, options: .regularExpression) != nil else { return nil }
        self.url = origin.absoluteString; self.key = key; self.username = username; self.code = code
    }
    init?(text: String) {
        let text = text.filter { !$0.isWhitespace }
        guard text.hasPrefix(Self.prefix), text.count < 4000, let data = Data(base64Encoded: String(text.dropFirst(Self.prefix.count))),
              let raw = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self.init(url: raw.url, key: raw.key, username: raw.username, code: raw.code)
    }
    var text: String { Self.prefix + ((try? JSONEncoder().encode(self))?.base64EncodedString() ?? "") }
}
