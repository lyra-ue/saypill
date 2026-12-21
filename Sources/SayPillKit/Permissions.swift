import AppKit
import ApplicationServices

/// SayPill asks once for access to all apps: to notice the dictation key and to paste wherever the cursor is.
/// Always checked fresh, because access can change at any time.
enum Permissions {
    static var allApps: Bool { check(ask: false) }
    /// macOS shows its question. The answer arrives later, so this returns nothing.
    static func askForAllApps() {
        // Shows nothing by itself, but puts SayPill under "Recently Requested" in System Settings (seen by developers on macOS 27.3).
        if #available(macOS 27.3, *) { _ = CGRequestPostEventAccess() }
        _ = check(ask: true)
    }

    /// The process that shows macOS's question, and whether it has a window open right now.
    static var questionIsOpen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowOwnerName as String] as? String == "universalAccessAuthWarn" }
    }

    private static func check(ask: Bool) -> Bool {
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": ask]
        if #available(macOS 27.3, *) { options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = kAXTrustedCheckTargetAllApplications as String }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
