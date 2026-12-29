import Foundation
import Network

// Serves only the bundled Social interface on loopback. A localhost origin lets WebKit
// request microphone permission when a user explicitly starts a call.
@MainActor
final class SocialStaticServer {
    static let shared = SocialStaticServer()
    private var listener: NWListener?
    private var address: URL?
    private var waiting: [(Result<URL, Error>) -> Void] = []
    func start(_ completion: @escaping (Result<URL, Error>) -> Void) {
        if let address { completion(.success(address)); return }
        waiting.append(completion)
        guard listener == nil else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let l = try NWListener(using: parameters)
            listener = l
            l.newConnectionHandler = { connection in
                connection.start(queue: .main)
                Self.receive(connection, accumulated: Data())
            }
            l.stateUpdateHandler = { [weak self, weak l] state in MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    guard let port = l?.port, let url = URL(string: "http://127.0.0.1:\(port.rawValue)/") else { return }
                    self.address = url
                    let callbacks = self.waiting; self.waiting = []
                    callbacks.forEach { $0(.success(url)) }
                case .failed(let error):
                    self.listener = nil; self.address = nil
                    let callbacks = self.waiting; self.waiting = []
                    callbacks.forEach { $0(.failure(error)) }
                default: break
                }
            } }
            l.start(queue: .main)
        } catch {
            listener = nil
            let callbacks = waiting; waiting = []
            callbacks.forEach { $0(.failure(error)) }
        }
    }
    nonisolated private static func receive(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, done, error in
            var buffer = accumulated
            if let data { buffer.append(data) }
            guard buffer.count <= 16384, error == nil else { connection.cancel(); return }
            if buffer.range(of: Data("\r\n\r\n".utf8)) == nil {
                if done { connection.cancel() } else { receive(connection, accumulated: buffer) }
                return
            }
            let line = String(decoding: buffer, as: UTF8.self).components(separatedBy: "\r\n").first ?? ""
            let parts = line.split(separator: " ")
            let path = parts.count >= 2 ? String(parts[1]).components(separatedBy: "?")[0] : ""
            let files = ["/": ("index.html", "text/html; charset=utf-8"),
                         "/index.html": ("index.html", "text/html; charset=utf-8"),
                         "/app.js": ("app.js", "text/javascript; charset=utf-8"),
                         "/style.css": ("style.css", "text/css; charset=utf-8")]
            var content = Data("Not found".utf8), type = "text/plain", status = "404 Not Found"
            if parts.first == "GET", let (file, mime) = files[path],
               let url = Bundle.main.resourceURL?.appendingPathComponent("Social/public").appendingPathComponent(file),
               let data = try? Data(contentsOf: url) {
                content = data; type = mime; status = "200 OK"
            }
            let header = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(content.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' https://tr.rbxcdn.com; media-src 'self' blob:; connect-src 'self' https://*.supabase.co; frame-ancestors 'none'; base-uri 'none'\r\nConnection: close\r\n\r\n"
            var reply = Data(header.utf8); reply.append(content)
            connection.send(content: reply, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
