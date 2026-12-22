import AppKit
import ApplicationServices
import ScreenCaptureKit

/// A control Sky found in the window in front, with its place in screen points (top-left origin).
struct SkyControl {
    let element: AXUIElement
    let role: String, name: String
    let frame: CGRect
}

/// What Sky saw, and how to turn screenshot pixels back into screen points.
struct SkyView {
    let look: SkyLook
    let controls: [SkyControl]
    /// The shared display in global screen points.
    let display: CGRect
    let pid: pid_t?

    func screenPoint(_ target: SkyTarget) -> CGPoint? {
        switch target {
        case .element(let n):
            guard controls.indices.contains(n - 1) else { return nil }
            let c = controls[n - 1]
            return CGPoint(x: c.frame.midX, y: c.frame.midY)
        case .point(let x, let y):
            return Self.toScreen(x: x, y: y, image: look.size, display: display)
        }
    }

    static func toScreen(x: Double, y: Double, image: CGSize, display: CGRect) -> CGPoint {
        CGPoint(x: display.minX + x * display.width / image.width, y: display.minY + y * display.height / image.height)
    }
    static func toImage(_ p: CGPoint, image: CGSize, display: CGRect) -> CGPoint {
        CGPoint(x: (p.x - display.minX) * image.width / display.width, y: (p.y - display.minY) * image.height / display.height)
    }
}

/// Looks at the screen: one screenshot of the display you're using, and the controls of the window in front.
@MainActor
enum SkyEyes {
    /// The longest side of the screenshot the AI gets. Smaller is faster and cheaper; 1280 keeps buttons readable.
    static let longestSide = 1280.0
    static let maxControls = 120

    static var screenAllowed: Bool { CGPreflightScreenCaptureAccess() }
    static func askForScreen() { _ = CGRequestScreenCaptureAccess() }

    static func look() async throws -> SkyView {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let screen, let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { throw SkyBrain.Failure(errorDescription: "No screen found") }
        let id = CGDirectDisplayID(number.uint32Value), bounds = CGDisplayBounds(id)
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw SkyBrain.Failure(errorDescription: "Allow screen recording in Settings → Sky") }
        let mine = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
        let scale = min(1, longestSide / max(bounds.width, bounds.height))
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        let config = SCStreamConfiguration()
        config.width = Int(size.width); config.height = Int(size.height); config.showsCursor = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { throw SkyBrain.Failure(errorDescription: "Couldn’t read the screen") }
        let app = NSWorkspace.shared.frontmostApplication
        let controls = app.map { controlsInFront(of: $0.processIdentifier) }?.filter { bounds.intersects($0.frame) } ?? []
        let lines = controls.enumerated().map { i, c in
            let p = SkyView.toImage(CGPoint(x: c.frame.midX, y: c.frame.midY), image: size, display: bounds)
            return "\(i + 1) \(c.role) “\(c.name)” at \(Int(p.x)),\(Int(p.y))"
        }
        let look = SkyLook(jpeg: jpeg, size: size, controls: lines, app: app?.localizedName ?? "unknown")
        return SkyView(look: look, controls: controls, display: bounds, pid: app?.processIdentifier)
    }

    static let wanted: Set<String> = [kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXTextFieldRole, kAXTextAreaRole,
                                      kAXComboBoxRole, kAXSliderRole, kAXTabGroupRole, "AXLink", "AXSearchField", kAXMenuItemRole, kAXCellRole, kAXStaticTextRole]

    /// Walks the focused window breadth-first and keeps named, visible controls. Password fields are left out.
    static func controlsInFront(of pid: pid_t) -> [SkyControl] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let window = element(app, kAXFocusedWindowAttribute) else { return [] }
        var queue = [window], found: [SkyControl] = [], visited = 0
        while !queue.isEmpty, found.count < maxControls, visited < 2_000 {
            let node = queue.removeFirst(); visited += 1
            let role = string(node, kAXRoleAttribute) ?? ""
            if string(node, kAXSubroleAttribute) == kAXSecureTextFieldSubrole { continue }
            if wanted.contains(role), let frame = frame(node), frame.width > 2, frame.height > 2 {
                let name = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute].lazy
                    .compactMap { string(node, $0) }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
                if !name.isEmpty || role != kAXStaticTextRole {
                    found.append(SkyControl(element: node, role: role.replacingOccurrences(of: "AX", with: "").lowercased(),
                                            name: String(name.replacingOccurrences(of: "\n", with: " ").prefix(60)), frame: frame))
                }
            }
            if let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] { queue.append(contentsOf: children.prefix(200)) }
        }
        return found
    }

    /// Checks that a numbered control is still where it was, so a changed screen never gets a blind click.
    static func stillThere(_ control: SkyControl) -> Bool {
        guard let now = frame(control.element) else { return false }
        return abs(now.midX - control.frame.midX) < 4 && abs(now.midY - control.frame.midY) < 4
    }

    private static func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }
    private static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attribute(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private static func string(_ e: AXUIElement, _ name: String) -> String? { attribute(e, name) as? String }
    private static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = attribute(e, kAXPositionAttribute), let s = attribute(e, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}
