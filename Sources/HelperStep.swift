import Foundation
import CoreGraphics

/// A key with the keys held down with it, such as cmd+t.
struct HelperKey: Equatable {
    enum Holding: String, CaseIterable {
        case control = "⌃", option = "⌥", shift = "⇧", command = "⌘"
        init?(name: String) {
            switch name {
            case "ctrl", "control": self = .control
            case "alt", "option", "opt": self = .option
            case "shift": self = .shift
            case "cmd", "command", "super", "meta", "win": self = .command
            default: return nil
            }
        }
        var flag: CGEventFlags {
            switch self {
            case .control: return .maskControl
            case .option: return .maskAlternate
            case .shift: return .maskShift
            case .command: return .maskCommand
            }
        }
    }
    let name: String, code: UInt16, holding: [Holding]
    var label: String { holding.map(\.rawValue).joined() + name }

    static let returnKey = HelperKey("return")!
    // shortcut: letter places on a US keyboard, look them up from the current layout if shortcuts go wrong on others.
    private static let codes: [String: UInt16] = {
        var all: [String: UInt16] = ["`": 50, "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53, "home": 115,
                                     "page_up": 116, "pageup": 116, "end": 119, "page_down": 121, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126]
        for (letter, code) in zip("asdfhgzxcv", 0...9) { all[String(letter)] = UInt16(code) }
        for (letter, code) in zip("bqweryt123465=97-80]ou[ip", 11...35) { all[String(letter)] = UInt16(code) }
        for (letter, code) in zip("lj'k;\\,/nm.", 37...47) { all[String(letter)] = UInt16(code) }
        return all
    }()
    static func holding(_ text: String) -> [Holding]? {
        let names = text.lowercased().split(separator: "+").map(String.init), keys = names.compactMap(Holding.init(name:))
        return keys.count == names.count ? Holding.allCases.filter(keys.contains) : nil
    }
    init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last, let code = Self.codes[last.lowercased()], let holding = Self.holding(parts.dropLast().joined(separator: "+")) else { return nil }
        self.code = code; self.holding = holding; name = last.count == 1 ? last.uppercased() : last.capitalized
    }
}

/// One thing the screen helper does. Places are in the pixels of the picture the AI saw, from the top left.
enum HelperStep: Equatable {
    case look, wait(Double), open(String), type(String), key(HelperKey, times: Int), hold(HelperKey, Double)
    case click(CGPoint, count: Int, right: Bool, holding: [HelperKey.Holding]), scroll(CGPoint?, x: Int, y: Int)

    /// Reads one of Claude's computer actions. Anything unknown, incomplete or oversized is refused.
    init?(name: String, input: [String: Any]) {
        let text = input["text"] as? String
        var place: CGPoint? {
            guard let c = input["coordinate"] as? [Any], c.count == 2, let x = (c[0] as? NSNumber)?.doubleValue, let y = (c[1] as? NSNumber)?.doubleValue else { return nil }
            return CGPoint(x: x, y: y)
        }
        switch name {
        case "screenshot": self = .look
        case "wait": self = .wait(min(5, max(0, (input["duration"] as? NSNumber)?.doubleValue ?? 1)))
        case "left_click", "right_click", "double_click", "triple_click":
            guard let place, let holding = HelperKey.holding(text ?? "") else { return nil }
            self = .click(place, count: name == "double_click" ? 2 : name == "triple_click" ? 3 : 1, right: name == "right_click", holding: holding)
        case "type":
            guard let text, !text.isEmpty, text.count <= 2000 else { return nil }
            self = .type(text)
        case "key":
            guard let key = HelperKey(text ?? "") else { return nil }
            self = .key(key, times: min(20, max(1, (input["repeat"] as? NSNumber)?.intValue ?? 1)))
        case "hold_key":
            guard let key = HelperKey(text ?? "") else { return nil }
            self = .hold(key, min(5, max(0.05, (input["duration"] as? NSNumber)?.doubleValue ?? 0.5)))
        case "scroll":
            let amount = min(20, max(1, (input["scroll_amount"] as? NSNumber)?.intValue ?? 3))
            switch input["scroll_direction"] as? String {
            case "up": self = .scroll(place, x: 0, y: amount)
            case "down": self = .scroll(place, x: 0, y: -amount)
            case "left": self = .scroll(place, x: amount, y: 0)
            case "right": self = .scroll(place, x: -amount, y: 0)
            default: return nil
            }
        default: return nil
        }
    }
    /// Looking and waiting change nothing, so only the others need a yes.
    var acts: Bool {
        switch self {
        case .look, .wait: return false
        default: return true
        }
    }
    var place: CGPoint? {
        switch self {
        case .click(let place, _, _, _): return place
        case .scroll(let place, _, _): return place
        default: return nil
        }
    }
    var label: String {
        switch self {
        case .look: return "Look at the screen"
        case .wait: return "Wait a moment"
        case .open(let name): return "Open \(name)"
        case .type(let text): return "Type “\(text.replacingOccurrences(of: "\n", with: "⏎"))”"
        case .key(let key, let times): return "Press \(key.label)" + (times > 1 ? " \(times) times" : "")
        case .hold(let key, let seconds): return "Hold \(key.label) for \(seconds.formatted()) s"
        case .click(_, let count, let right, let holding):
            return holding.map(\.rawValue).joined() + (right ? "Right-click" : count == 1 ? "Click" : count == 2 ? "Double-click" : "Triple-click") + " in the circle"
        case .scroll(_, let x, let y): return "Scroll " + (y > 0 ? "up" : y < 0 ? "down" : x > 0 ? "left" : "right")
        }
    }
}

/// What the AI may do by itself while it plays. Everything else still needs a yes.
enum HelperPlay {
    private static let money = #"\b(buy|bought|purchase|robux|pay|trade|trading|gift|donate|sell|subscribe|premium|confirm|delete)\b|\br\$"#
    /// Words on screen that mean a click could cost or give away something.
    static func risky(_ words: [String]) -> Bool { words.contains { $0.range(of: money, options: [.regularExpression, .caseInsensitive]) != nil } }
    /// The move, jump and item keys. Chat starts with / or Return, and shortcuts could leave the game.
    static func free(_ step: HelperStep) -> Bool {
        let keys = Set("WASDEFQRCZX1234567890").union([])
        func plain(_ key: HelperKey) -> Bool { key.holding.isEmpty && (key.name.count == 1 ? keys.contains(Character(key.name)) : ["Space", "Left", "Right", "Up", "Down"].contains(key.name)) }
        switch step {
        case .look, .wait, .scroll: return true
        case .key(let key, _), .hold(let key, _): return plain(key)
        case .click(_, _, _, let holding): return holding.isEmpty
        case .open, .type: return false
        }
    }
}

/// What someone typed to the free helper. Apple's small model is good at finding the right button but not at planning, so Nova reads the rest itself.
enum HelperRequest: Equatable {
    case open(String), type(String), press(HelperKey), scroll(Int), ask, play, find(String)

    init(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func after(_ starts: [String]) -> String? {
            starts.first { text.lowercased().hasPrefix($0 + " ") }.map { String(text.dropFirst($0.count + 1)).trimmingCharacters(in: .whitespaces) }
        }
        if let typed = after(["type", "write"]) { self = .type(typed); return }
        if text.range(of: #"\b(play|farm|grind|win|beat)\b.*\bfor me\b"#, options: [.regularExpression, .caseInsensitive]) != nil { self = .play; return }
        if text.hasSuffix("?") || after(["what", "whats", "what's", "who", "where", "when", "why", "how", "which", "is", "are", "read", "explain", "tell me", "summarize", "describe"]) != nil { self = .ask; return }
        if text.lowercased().hasSuffix(" please") { text = String(text.dropLast(7)) }
        if let app = after(["open", "launch"]) { self = .open(app); return }
        if let way = after(["scroll"])?.lowercased(), let first = ["down": -5, "up": 5][way] { self = .scroll(first); return }
        if let name = after(["press", "hit"]) { self = HelperKey(name).map { .press($0) } ?? .find(name); return }
        self = .find(after(["click on", "click", "tap on", "tap", "select", "choose"]) ?? text)
    }
    static func website(_ text: String) -> URL? {
        let lower = text.lowercased(), address = lower.hasPrefix("https://") || lower.hasPrefix("http://") ? text : "https://" + text
        guard !text.contains(" "), let url = URL(string: address), let host = url.host, host.contains("."), url.user == nil, !lower.contains("file:") else { return nil }
        return url
    }
    /// The name on screen that the request spells out in full, the longest one if there are more. Nil when that isn't clear.
    static func match(_ request: String, in names: [String]) -> Int? {
        func words(_ text: String) -> Set<String> { Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let wanted = words(request), sizes = names.map { words($0).isSubset(of: wanted) ? words($0).count : 0 }
        guard let most = sizes.max(), most > 0, sizes.filter({ $0 == most }).count == 1 else { return nil }
        return sizes.firstIndex(of: most)
    }
    /// Adds the closest other text to names that appear more than once.
    static func names(_ texts: [String], at places: [CGPoint]) -> [String] {
        let repeated = Dictionary(grouping: texts, by: { $0 }).filter { $0.value.count > 1 }.keys
        return texts.indices.map { i in
            guard repeated.contains(texts[i]) else { return texts[i] }
            let near = texts.indices.filter { !repeated.contains(texts[$0]) }
                .min { hypot(places[$0].x - places[i].x, places[$0].y - places[i].y) < hypot(places[$1].x - places[i].x, places[$1].y - places[i].y) }
            return near.map { "\(texts[i]) (\(texts[$0]))" } ?? texts[i]
        }
    }
}
