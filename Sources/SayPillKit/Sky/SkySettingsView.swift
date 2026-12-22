import SwiftUI

/// Settings → Sky: the key, which AI helps, and when Sky asks first.
struct SkySettingsView: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @State private var key = ""
    @State private var screenAllowed = SkyEyes.screenAllowed

    var body: some View {
        Form {
            Section {
                Picker("Sky key", selection: $settings.skyKey) {
                    Text("Off").tag(TriggerKey?.none)
                    ForEach(TriggerKey.allCases.filter { $0 != settings.trigger }) { Text($0.label).tag(TriggerKey?.some($0)) }
                }
                LabeledContent("Hold the key", value: "Say what to do, then let go")
                LabeledContent("Esc, Stop, or the key again", value: "Stops Sky at once")
            } header: { Text("Do things by voice") } footer: {
                Text("Try “open Downloads”, “scroll down” or “new tab”: these run on this Mac without any AI. For anything else, Sky looks at the screen and asks the AI you choose below.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Permissions") {
                PermissionRow(name: "Screen recording", why: "So Sky can see what you see when you ask it something. Only while it works on a request.",
                              ok: screenAllowed, ask: { SkyEyes.askForScreen(); screenAllowed = SkyEyes.screenAllowed })
            }
            Section {
                Picker("AI", selection: $settings.skyProvider) { ForEach(SkyProvider.allCases) { Text($0.label).tag($0) } }
                TextField("Server", text: $settings.skyEndpoint)
                TextField("Model", text: $settings.skyModel)
                if settings.skyProvider != .local {
                    SecureField("API key", text: $key, prompt: Text(SkyKeychain.read(settings.skyProvider) == nil ? "Paste your key" : "Saved in your keychain"))
                        .onSubmit { SkyKeychain.save(key, for: settings.skyProvider); key = "" }
                    Button("Save Key") { SkyKeychain.save(key, for: settings.skyProvider); key = "" }.disabled(key.isEmpty)
                }
            } header: { Text("Who helps Sky") } footer: {
                Text(settings.skyProvider.leavesMac
                     ? "Your request and a picture of the screen go to this server each time Sky looks. Close private windows first. Your key stays in your keychain."
                     : "Nothing leaves this Mac. Install Ollama, then run “ollama pull \(settings.skyModel)”. A model that understands pictures works best.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Toggle(isOn: $settings.skyAskAlways) {
                    Text("Ask before every step")
                    Text("Sky always asks before it sends, pays, deletes, moves, runs or agrees to something. Paying and deleting need a click.")
                }
            }
        }.formStyle(.grouped)
        .onAppear { screenAllowed = SkyEyes.screenAllowed }
    }
}
