import Foundation

/// Turns raw key events into dictation actions. No system calls, so it can be tested.
///   hold the key            -> record while held
///   key + Space, double tap -> hands-free until the key is pressed again
///   Esc                     -> discard
///   key + anything else     -> it was a normal shortcut (Fn + arrow), so discard
public struct HotkeyMachine {
    public enum Action: Equatable, Sendable { case begin, lock, finish, cancel }
    public enum State: Equatable { case idle, holding(since: TimeInterval), locked }

    static let space: UInt16 = 49, escape: UInt16 = 53
    static let tapLimit = 0.35, doubleTapGap = 0.5

    public private(set) var state = State.idle
    public private(set) var triggerIsDown = false
    private var lastTap: TimeInterval?
    private var swallowed: Set<UInt16> = []

    public init() {}

    public mutating func trigger(down: Bool, at time: TimeInterval) -> [Action] {
        guard down != triggerIsDown else { return [] }
        triggerIsDown = down
        switch (state, down) {
        case (.idle, true):
            let isDoubleTap = lastTap.map { time - $0 < Self.doubleTapGap } ?? false
            lastTap = nil
            state = isDoubleTap ? .locked : .holding(since: time)
            return isDoubleTap ? [.begin, .lock] : [.begin]
        case (.holding(let since), false):
            state = .idle
            guard time - since < Self.tapLimit else { return [.finish] }
            lastTap = time
            return [.cancel]
        case (.locked, true):
            state = .idle
            return [.finish]
        default:
            return []
        }
    }

    /// `swallow` keeps the key from also reaching the app you dictate into.
    public mutating func key(_ code: UInt16, down: Bool) -> (actions: [Action], swallow: Bool) {
        guard down else { return ([], swallowed.remove(code) != nil) }
        switch (state, code) {
        case (.holding, Self.space):
            state = .locked
            swallowed.insert(code)
            return ([.lock], true)
        case (.locked, Self.space) where triggerIsDown:  // key repeat of the locking Space
            return ([], true)
        case (.holding, Self.escape), (.locked, Self.escape):
            state = .idle
            swallowed.insert(code)
            return ([.cancel], true)
        case (.holding, _):
            state = .idle
            return ([.cancel], false)
        default:
            return ([], swallowed.contains(code))
        }
    }

    /// A click on the floating bar: start hands-free, or stop.
    public mutating func click() -> [Action] {
        lastTap = nil
        if state == .idle { state = .locked; return [.begin, .lock] }
        state = .idle
        return [.finish]
    }

    /// The recording ended for another reason.
    public mutating func reset() { state = .idle; lastTap = nil }
}
