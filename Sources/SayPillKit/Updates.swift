import AppKit
import os
import Sparkle

/// Looks once a day for a new version. Only the published app does this: a build of your own has no update address.
@MainActor
final class Updates: NSObject, ObservableObject, @preconcurrency SPUStandardUserDriverDelegate {
    /// The version that is waiting to be installed.
    @Published private(set) var waiting: String?
    let isAvailable: Bool
    private let isBusy: () -> Bool
    private var sparkle: SPUStandardUpdaterController?
    private let log = Logger(subsystem: "io.universaleverything.saypill", category: "updates")

    /// `isBusy`: someone is dictating, so no window should appear now. `start: false` is for pictures and tests.
    init(info: [String: Any]? = Bundle.main.infoDictionary, start: Bool = true, isBusy: @escaping () -> Bool = { false }) {
        self.isBusy = isBusy; isAvailable = Self.isPublished(info)
        super.init()
        guard isAvailable, start else { return }
        sparkle = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        log.info("update check on: \(self.automatic)")
    }

    static func isPublished(_ info: [String: Any]?) -> Bool { info?["SUFeedURL"] is String && info?["SUPublicEDKey"] is String }

    var automatic: Bool {
        get { sparkle?.updater.automaticallyChecksForUpdates ?? false }
        set { objectWillChange.send(); sparkle?.updater.automaticallyChecksForUpdates = newValue }
    }

    @objc func check() {
        NSApp.activate(ignoringOtherApps: true)
        sparkle?.checkForUpdates(nil)
    }

    // SayPill has no Dock icon, so a window could go unnoticed. The menu shows the update as well.
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { !isBusy() }
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        waiting = update.displayVersionString
        log.info("update found: \(update.displayVersionString, privacy: .public), window shown: \(handleShowingUpdate)")
    }
    func standardUserDriverWillFinishUpdateSession() { waiting = nil }
}
