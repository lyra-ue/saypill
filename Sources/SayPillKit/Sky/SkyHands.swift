import AppKit
import Carbon.HIToolbox

/// Does one checked step: mouse, keyboard, opening an app. Every event carries a mark so Sky's own Esc watcher ignores it.
@MainActor
enum SkyHands {
    /// Set on every event Sky sends.
    static let mark: Int64 = 0x5359_4B59  // "SKY"

    static func perform(_ action: SkyAction, in view: SkyView) async throws {
        switch action {
        case .open(let name):
            try open(name)
            try await Task.sleep(for: .milliseconds(900))
        case .move(let t): move(to: try point(t, view))
        case .click(let t): try click(t, view, button: .left, count: 1)
        case .doubleClick(let t): try click(t, view, button: .left, count: 2)
        case .rightClick(let t): try click(t, view, button: .right, count: 1)
        case .scroll(let amount): scroll(amount)
        case .press(let keys): try press(keys)
        case .type(let text):
            guard !IsSecureEventInputEnabled() else { throw SkyBrain.Failure(errorDescription: "A password field is active, so Sky won’t type") }
            await paste(text)
        case .wait: try await Task.sleep(for: .milliseconds(400))
        }
        try await Task.sleep(for: .milliseconds(250))  // let the app catch up before the next step
    }

    static func open(_ name: String) throws {
        let missing = SkyBrain.Failure(errorDescription: "Sky can’t open “\(name)”")
        switch SkyApps.find(name) {
        case .folder(let folder)?:
            guard let url = FileManager.default.urls(for: folder, in: .userDomainMask).first else { throw missing }
            NSWorkspace.shared.open(url)
        case .bundle(let id)?:
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { throw SkyBrain.Failure(errorDescription: "\(name.capitalized) isn’t installed") }
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        case .named(let app)?:
            let url = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: "\($0)/\(app).app") }
                .first { FileManager.default.fileExists(atPath: $0.path) }
            guard let url else { throw missing }
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        case nil: throw missing
        }
    }

    private static func point(_ target: SkyTarget, _ view: SkyView) throws -> CGPoint {
        if case .element(let n) = target, view.controls.indices.contains(n - 1), !SkyEyes.stillThere(view.controls[n - 1]) {
            throw SkyBrain.Failure(errorDescription: "The screen changed, so Sky stopped")
        }
        guard let p = view.screenPoint(target), view.display.insetBy(dx: -1, dy: -1).contains(p) else { throw SkyBrain.Failure(errorDescription: "That place is outside the screen") }
        return p
    }

    private static func post(_ event: CGEvent?) {
        guard let event else { return }
        event.setIntegerValueField(.eventSourceUserData, value: mark)
        event.post(tap: .cghidEventTap)
    }

    static func move(to p: CGPoint) { post(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)) }

    private static func click(_ target: SkyTarget, _ view: SkyView, button: CGMouseButton, count: Int) throws {
        let p = try point(target, view)
        move(to: p)
        let (down, up): (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        for n in 1...count {
            for type in [down, up] {
                let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                post(e)
            }
        }
    }

    private static func scroll(_ amount: Int) {
        // Positive means down, which is a negative wheel value.
        var left = amount
        while left != 0 {
            let piece = max(-400, min(400, left)); left -= piece
            post(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-piece), wheel2: 0, wheel3: 0))
        }
    }

    static let codes: [String: Int] = [
        "return": kVK_Return, "enter": kVK_ANSI_KeypadEnter, "tab": kVK_Tab, "space": kVK_Space, "escape": kVK_Escape, "delete": kVK_Delete,
        "forwarddelete": kVK_ForwardDelete, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow,
        "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6, "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I,
        "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
        "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, ";": kVK_ANSI_Semicolon, "/": kVK_ANSI_Slash, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal,
        "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, "'": kVK_ANSI_Quote, "\\": kVK_ANSI_Backslash,
    ]
    static let flags: [String: CGEventFlags] = ["command": .maskCommand, "shift": .maskShift, "option": .maskAlternate, "control": .maskControl]

    static func press(_ keys: [String]) throws {
        let mods = keys.compactMap { flags[$0] }.reduce(CGEventFlags()) { $0.union($1) }
        guard let main = keys.first(where: { flags[$0] == nil }), let code = codes[main] else { throw SkyBrain.Failure(errorDescription: "Unknown key") }
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = mods
            post(e)
        }
    }

    /// Types by pasting, like dictation does, and gives the clipboard back afterwards.
    private static func paste(_ text: String) async {
        let loan = ClipboardLoan(text, on: .general)
        try? press(["command", "v"])
        for _ in 0..<24 where !loan.wasRead { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(300))
        loan.giveBack()
    }
}
