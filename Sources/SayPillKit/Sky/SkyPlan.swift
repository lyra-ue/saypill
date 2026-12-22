import Foundation

/// What a step can cause. The AI must name it for every step. Anything but .nothing makes Sky ask first.
public enum SkyEffect: String, Codable, CaseIterable, Sendable {
    case nothing, send, pay, delete, move, run, agree

    /// Paying and deleting can't be undone, so they always need a click on Allow.
    var needsClick: Bool { self == .pay || self == .delete }
    var question: String {
        switch self {
        case .nothing: return "Do this?"
        case .send: return "Send?"
        case .pay: return "Pay?"
        case .delete: return "Delete?"
        case .move: return "Move?"
        case .run: return "Run?"
        case .agree: return "Agree?"
        }
    }
}

/// The only things an AI can do. Nothing here starts a shell or a program that isn't on the list.
public enum SkyAction: Equatable, Sendable {
    case open(String)
    case move(SkyTarget)
    case click(SkyTarget), doubleClick(SkyTarget), rightClick(SkyTarget)
    case scroll(Int)
    case press([String])
    case type(String)
    case wait

    /// Words for the pill and the log. Never includes what is typed, which may be private.
    public var summary: String {
        switch self {
        case .open(let app): return "Open \(app.capitalized)"
        case .move(let t): return "Point at \(t.summary)"
        case .click(let t): return "Click \(t.summary)"
        case .doubleClick(let t): return "Double-click \(t.summary)"
        case .rightClick(let t): return "Right-click \(t.summary)"
        case .scroll(let amount): return amount > 0 ? "Scroll down" : "Scroll up"
        case .press(let keys): return "Press \(keys.map { $0.capitalized }.joined(separator: " + "))"
        case .type(let text): return "Type \(text.count) characters"
        case .wait: return "Wait"
        }
    }
}

/// Where to point: a numbered control Sky found in the window, or a spot on the screenshot.
public enum SkyTarget: Equatable, Sendable {
    case element(Int)
    case point(x: Double, y: Double)
    var summary: String {
        switch self {
        case .element(let n): return "control \(n)"
        case .point(let x, let y): return "at \(Int(x)), \(Int(y))"
        }
    }
}

public struct SkyStep: Equatable, Sendable {
    public var action: SkyAction
    public var effect: SkyEffect
    public init(action: SkyAction, effect: SkyEffect) { self.action = action; self.effect = effect }
}

/// One answer from the AI: something to say, steps to take, or both.
public struct SkyReply: Equatable, Sendable {
    public var say: String
    public var steps: [SkyStep]
    public var done: Bool
}

public enum SkyPlan {
    public struct Rejected: LocalizedError, Equatable { public let errorDescription: String?; init(_ why: String) { errorDescription = why } }

    static let maxSteps = 8
    static let maxTyped = 5_000
    static let scrollLimit = 3_000
    /// Only these keys can be pressed, plus single letters, digits and punctuation.
    static let namedKeys: Set<String> = ["command", "shift", "option", "control", "return", "enter", "tab", "space", "escape", "delete", "forwarddelete",
                                         "up", "down", "left", "right", "home", "end", "pageup", "pagedown",
                                         "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12"]
    static let modifiers: Set<String> = ["command", "shift", "option", "control"]
    static let keyAliases = ["cmd": "command", "⌘": "command", "alt": "option", "opt": "option", "ctrl": "control", "esc": "escape",
                             "backspace": "delete", "arrowup": "up", "arrowdown": "down", "arrowleft": "left", "arrowright": "right"]
    static func isKey(_ k: String) -> Bool {
        if namedKeys.contains(k) { return true }
        guard k.count == 1, let c = k.first, c.isASCII else { return false }
        return c.isLetter || c.isNumber || ",.;/-=[]'\\".contains(c)
    }

    /// Reads the AI's answer. Every step is checked before any of them may run: one bad step rejects them all.
    /// elements is how many numbered controls the AI was shown, size the screenshot it saw.
    public static func parse(_ text: String, elements: Int, size: CGSize) throws -> SkyReply {
        guard let json = jsonObject(in: text) else { throw Rejected("The answer wasn’t JSON") }
        let say = (json["say"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let raw = json["steps"] as? [[String: Any]] ?? []
        guard raw.count <= maxSteps else { throw Rejected("More than \(maxSteps) steps") }
        let steps = try raw.enumerated().map { i, item in try step(item, number: i + 1, elements: elements, size: size) }
        let done = json["done"] as? Bool ?? steps.isEmpty
        guard !say.isEmpty || !steps.isEmpty else { throw Rejected("The answer was empty") }
        return SkyReply(say: say, steps: steps, done: done)
    }

    private static func step(_ item: [String: Any], number: Int, elements: Int, size: CGSize) throws -> SkyStep {
        func reject(_ why: String) -> Rejected { Rejected("Step \(number): \(why)") }
        guard let name = item["action"] as? String else { throw reject("no action") }
        guard let effectName = item["effect"] as? String, let effect = SkyEffect(rawValue: effectName.lowercased()) else { throw reject("it doesn’t say what it causes") }
        func target() throws -> SkyTarget {
            if let n = int(item["element"]) {
                guard n >= 1, n <= elements else { throw reject("there is no control \(n)") }
                return .element(n)
            }
            guard let x = double(item["x"]), let y = double(item["y"]) else { throw reject("no place to point at") }
            guard x >= 0, y >= 0, x <= size.width, y <= size.height else { throw reject("the place is outside the screen") }
            return .point(x: x, y: y)
        }
        let action: SkyAction
        switch name.lowercased() {
        case "open":
            guard let app = (item["app"] as? String)?.trimmingCharacters(in: .whitespaces), !app.isEmpty, SkyApps.find(app) != nil else { throw reject("unknown app") }
            action = .open(app)
        case "move": action = .move(try target())
        case "click": action = .click(try target())
        case "double_click": action = .doubleClick(try target())
        case "right_click": action = .rightClick(try target())
        case "scroll":
            guard let amount = int(item["amount"]), amount != 0, abs(amount) <= scrollLimit else { throw reject("the scroll amount must be between −\(scrollLimit) and \(scrollLimit)") }
            action = .scroll(amount)
        case "press":
            let list = (item["keys"] as? [String]) ?? (item["keys"] as? String).map { $0.split(separator: "+").map(String.init) } ?? []
            let keys = list.map { k -> String in let k = k.trimmingCharacters(in: .whitespaces).lowercased(); return keyAliases[k] ?? k }
            guard !keys.isEmpty, keys.count <= 4, keys.allSatisfy(isKey), keys.filter({ !modifiers.contains($0) }).count == 1 else { throw reject("keys not allowed") }
            action = .press(keys)
        case "type":
            guard let text = item["text"] as? String, !text.isEmpty, text.count <= maxTyped else { throw reject("text missing or too long") }
            action = .type(text)
        case "wait": action = .wait
        default: throw reject("“\(name)” isn’t an action")
        }
        return SkyStep(action: action, effect: effect)
    }

    private static func int(_ v: Any?) -> Int? {
        if let n = v as? Int { return n }
        if let d = v as? Double, d == d.rounded() { return Int(d) }
        return (v as? String).flatMap { Int($0) }
    }
    private static func double(_ v: Any?) -> Double? { (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? String).flatMap { Double($0) } }

    /// Models like to wrap JSON in prose or code fences. Takes the outermost object.
    static func jsonObject(in text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8))) as? [String: Any]
    }

    /// Whether to ask before this step. A setting can make Sky ask more, never less.
    static func mustAsk(_ step: SkyStep, askAlways: Bool) -> Bool { askAlways || step.effect != .nothing }
}

/// Apps and folders Sky may open, by the names people say. Only these, never a path or a command.
public enum SkyApps {
    static let known: [String: String] = [
        "safari": "com.apple.Safari", "mail": "com.apple.mail", "calendar": "com.apple.iCal", "notes": "com.apple.Notes", "messages": "com.apple.MobileSMS",
        "finder": "com.apple.finder", "music": "com.apple.Music", "photos": "com.apple.Photos", "maps": "com.apple.Maps", "reminders": "com.apple.reminders",
        "system settings": "com.apple.systempreferences", "settings": "com.apple.systempreferences", "textedit": "com.apple.TextEdit", "preview": "com.apple.Preview",
        "calculator": "com.apple.calculator", "app store": "com.apple.AppStore", "facetime": "com.apple.FaceTime", "contacts": "com.apple.AddressBook",
        "chrome": "com.google.Chrome", "google chrome": "com.google.Chrome", "firefox": "org.mozilla.firefox", "arc": "company.thebrowser.Browser",
        "slack": "com.tinyspeck.slackmacgap", "discord": "com.hnc.Discord", "spotify": "com.spotify.client", "zoom": "us.zoom.xos", "notion": "notion.id",
        "terminal": "com.apple.Terminal", "visual studio code": "com.microsoft.VSCode", "vs code": "com.microsoft.VSCode", "telegram": "ru.keepcoder.Telegram",
        "whatsapp": "net.whatsapp.WhatsApp", "pages": "com.apple.iWork.Pages", "numbers": "com.apple.iWork.Numbers", "keynote": "com.apple.iWork.Keynote",
    ]
    static let folders: [String: FileManager.SearchPathDirectory] = ["downloads": .downloadsDirectory, "documents": .documentDirectory, "desktop": .desktopDirectory,
                                                                     "pictures": .picturesDirectory, "applications": .applicationDirectory]

    public enum Place: Equatable { case bundle(String), named(String), folder(FileManager.SearchPathDirectory) }

    /// Also finds an installed app by its exact name, such as “Figma”, but only one in an Applications folder.
    public static func find(_ name: String, installed: (String) -> Bool = installedApp) -> Place? {
        let key = name.lowercased().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .replacingOccurrences(of: "^(the|my) ", with: "", options: .regularExpression)
            .replacingOccurrences(of: " (app|folder)$", with: "", options: .regularExpression)
        guard !key.isEmpty else { return nil }
        if let folder = folders[key] { return .folder(folder) }
        if let id = known[key] { return .bundle(id) }
        let plain = key.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return installed(plain) ? .named(plain) : nil
    }

    public static func installedApp(_ name: String) -> Bool {
        guard !name.contains("/"), !name.contains("..") else { return false }
        return ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"].contains { FileManager.default.fileExists(atPath: "\($0)/\(name).app") }
    }
}

/// Requests Sky handles on this Mac without asking any AI. Nothing is sent anywhere for these.
public enum SkyBuiltIn {
    public static func parse(_ said: String, installed: (String) -> Bool = SkyApps.installedApp) -> SkyStep? {
        let text = said.lowercased().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .replacingOccurrences(of: "^(please |can you |could you |hey sky,? |sky,? )+", with: "", options: .regularExpression)
            .replacingOccurrences(of: ",? please$", with: "", options: .regularExpression)
        let words = text.split(separator: " ").map(String.init)
        guard let first = words.first else { return nil }
        let rest = words.dropFirst().joined(separator: " ")
        func keys(_ k: String...) -> SkyStep { SkyStep(action: .press(k), effect: .nothing) }
        switch first {
        case "open", "launch", "start":
            guard !rest.isEmpty, SkyApps.find(rest, installed: installed) != nil else { return nil }
            return SkyStep(action: .open(rest), effect: .nothing)
        case "scroll":
            if rest.hasPrefix("down") { return SkyStep(action: .scroll(600), effect: .nothing) }
            if rest.hasPrefix("up") { return SkyStep(action: .scroll(-600), effect: .nothing) }
            return nil
        case "copy" where ["", "that", "this"].contains(rest): return keys("command", "c")
        case "paste" where ["", "that", "it"].contains(rest): return keys("command", "v")
        case "undo" where ["", "that"].contains(rest): return keys("command", "z")
        case "new" where rest == "tab": return keys("command", "t")
        case "close" where ["tab", "window", "this tab", "this window"].contains(rest): return keys("command", "w")
        case "go" where rest == "back": return keys("command", "[")
        default: return nil
        }
    }
}
