import AppKit

/// saypill-dev sky "<request>": looks at the screen, asks the AI and prints the checked steps. Never runs them.
/// Uses the AI chosen in Settings → Sky, or SKY_PROVIDER, SKY_MODEL and SKY_ENDPOINT.
public enum SkyDev {
    @MainActor
    public static func dryRun(_ request: String) async throws {
        if let step = SkyBuiltIn.parse(request) { print("built-in, no AI: \(step.action.summary)"); return }
        let settings = Settings(), env = ProcessInfo.processInfo.environment
        let provider = env["SKY_PROVIDER"].flatMap(SkyProvider.init(rawValue:)) ?? settings.skyProvider
        let brain = SkyBrain(provider: provider, endpoint: env["SKY_ENDPOINT"] ?? (provider == settings.skyProvider ? settings.skyEndpoint : provider.defaultEndpoint),
                             model: env["SKY_MODEL"] ?? (provider == settings.skyProvider ? settings.skyModel : provider.defaultModel),
                             key: env["SKY_KEY"] ?? SkyKeychain.read(provider))
        guard SkyEyes.screenAllowed else { SkyEyes.askForScreen(); print("allow screen recording for the terminal, then run again"); exit(1) }
        let view = try await SkyEyes.look()
        print("app: \(view.look.app), screenshot \(Int(view.look.size.width))×\(Int(view.look.size.height)), \(view.controls.count) controls, \(view.look.jpeg.count / 1024) KB")
        let started = Date()
        let text = try await brain.ask(request, history: [], look: view.look)
        print("\(brain.provider.rawValue)/\(brain.model) answered in \(String(format: "%.1f", Date().timeIntervalSince(started))) s:\n\(text)\n")
        let reply = try SkyPlan.parse(text, elements: view.controls.count, size: view.look.size)
        print("say: \(reply.say)\ndone: \(reply.done)")
        for (i, step) in reply.steps.enumerated() {
            let ask = SkyPlan.mustAsk(step, askAlways: settings.skyAskAlways) ? "  [asks first: \(step.effect.rawValue)]" : ""
            print("\(i + 1). \(step.action.summary)\(ask)")
        }
    }
}
