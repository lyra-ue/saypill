import AppKit
import os

/// Runs one spoken request: built-in command first, otherwise rounds with the AI until it's done, stopped or out of rounds.
///   Stop always works: Esc, the Stop button, or the Sky key. Each stop raises epoch, and old work checks it before acting.
///   Every step of a round is checked before the first one runs. Steps that could cost something are asked about first.
@MainActor
final class SkyAgent {
    enum Answer { case allow, stop }

    static let maxRounds = 20
    /// Asking waits this long for an answer, then stops.
    static let askSeconds = 24.0

    private let settings: Settings
    /// Shows a status, a question or a final note in the pill.
    var show: (DictationController.Phase?) -> Void = { _ in }
    private(set) var epoch = 0
    private(set) var isRunning = false
    private var waiting: CheckedContinuation<Answer, Never>?
    private var escWatcher: Any?
    private let log = Logger(subsystem: "io.universaleverything.saypill", category: "sky")

    init(settings: Settings) { self.settings = settings }

    func stop() {
        epoch += 1
        answer(.stop)
        if isRunning { finish("Stopped") }
    }

    func answer(_ a: Answer) { waiting?.resume(returning: a); waiting = nil }

    func run(_ said: String) {
        let request = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { show(.message("Didn’t hear anything")); return }
        epoch += 1
        let mine = epoch
        isRunning = true
        watchEsc()
        Task {
            do {
                try await work(request, epoch: mine)
            } catch is CancellationError {
            } catch {
                if mine == epoch { finish(error.localizedDescription) }
            }
        }
    }

    private func work(_ request: String, epoch mine: Int) async throws {
        func current() throws { if mine != epoch { throw CancellationError() } }
        // RUN-1 in Opensky's words: built-in commands never need an AI and send nothing.
        if let step = SkyBuiltIn.parse(request) {
            show(.sky(step.action.summary))
            let view = SkyView(look: SkyLook(jpeg: Data(), size: .zero, controls: [], app: ""), controls: [], display: .zero, pid: nil)
            try await SkyHands.perform(step.action, in: view)
            try current()
            finish(step.action.summary + " ✓")
            return
        }
        guard SkyEyes.screenAllowed else { SkyEyes.askForScreen(); throw SkyBrain.Failure(errorDescription: "Allow screen recording for SayPill, then try again") }
        let brain = SkyBrain(provider: settings.skyProvider, endpoint: settings.skyEndpoint, model: settings.skyModel, key: SkyKeychain.read(settings.skyProvider))
        var history: [String] = []
        for round in 1...Self.maxRounds {
            try current()
            show(.sky(round == 1 ? "Looking…" : "Looking again…"))
            let view = try await SkyEyes.look()
            try current()
            show(.sky("Thinking…"))
            var reply: SkyReply
            let text = try await brain.ask(request, history: history, look: view.look)
            try current()
            do {
                reply = try SkyPlan.parse(text, elements: view.controls.count, size: view.look.size)
            } catch {
                // One chance to correct a rejected answer. Nothing from the rejected one runs.
                log.info("rejected: \(error.localizedDescription, privacy: .public)")
                let again = try await brain.ask(request, history: history + ["Your last answer was rejected: \(error.localizedDescription). Answer again with valid JSON."], look: view.look)
                try current()
                reply = try SkyPlan.parse(again, elements: view.controls.count, size: view.look.size)
            }
            if !reply.say.isEmpty { history.append("You said: \(reply.say)") }
            for step in reply.steps {
                try current()
                if SkyPlan.mustAsk(step, askAlways: settings.skyAskAlways) {
                    show(.skyAsk(question(for: step), needsClick: step.effect.needsClick))
                    guard await ask(epoch: mine) == .allow else { throw mine == epoch ? SkyBrain.Failure(errorDescription: "Stopped. Nothing else was done") : CancellationError() }
                    try current()
                }
                show(.sky(step.action.summary))
                try await SkyHands.perform(step.action, in: view)
                history.append("Done: \(describe(step.action, view))")
            }
            if reply.done || reply.steps.isEmpty {
                try current()
                finish(reply.say.isEmpty ? "Done ✓" : reply.say)
                return
            }
        }
        // RUN-5: never go on forever.
        throw SkyBrain.Failure(errorDescription: "Paused after \(Self.maxRounds) rounds. Ask again to go on")
    }

    private func question(for step: SkyStep) -> String { "\(step.effect.question) \(step.action.summary)" }

    /// For the AI's next round. Says what was typed, because the AI wrote it anyway.
    private func describe(_ action: SkyAction, _ view: SkyView) -> String {
        switch action {
        case .type(let text): return "typed “\(text.prefix(200))”"
        case .click(.element(let n)), .doubleClick(.element(let n)), .rightClick(.element(let n)), .move(.element(let n)):
            let name = view.controls.indices.contains(n - 1) ? " “\(view.controls[n - 1].name)”" : ""
            return action.summary + name
        default: return action.summary
        }
    }

    private func ask(epoch mine: Int) async -> Answer {
        let timeout = Task { try? await Task.sleep(for: .seconds(Self.askSeconds)); if mine == epoch { answer(.stop) } }
        defer { timeout.cancel() }
        return await withCheckedContinuation { waiting = $0 }
    }

    private func finish(_ note: String) {
        isRunning = false
        if let escWatcher { NSEvent.removeMonitor(escWatcher) }
        escWatcher = nil
        show(.message(note))
    }

    /// Esc anywhere stops Sky. Keys Sky presses itself carry its mark and don't count.
    private func watchEsc() {
        guard escWatcher == nil else { return }
        escWatcher = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, event.cgEvent?.getIntegerValueField(.eventSourceUserData) != SkyHands.mark else { return }
            MainActor.assumeIsolated { self?.stop() }
        }
    }
}
