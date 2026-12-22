import Foundation
import Testing
@testable import SayPillKit

@Suite struct SkyPlanTests {
    let size = CGSize(width: 1280, height: 800)

    @Test func readsAValidAnswer() throws {
        let text = """
        Sure! {"say":"Opening the reviews","steps":[{"action":"click","element":2,"effect":"nothing"},
        {"action":"scroll","amount":600,"effect":"nothing"},{"action":"press","keys":["cmd","L"],"effect":"nothing"},
        {"action":"type","text":"pink camera","effect":"nothing"},{"action":"click","x":640,"y":400.5,"effect":"send"}],"done":false}
        """
        let reply = try SkyPlan.parse(text, elements: 3, size: size)
        #expect(reply.say == "Opening the reviews" && !reply.done)
        #expect(reply.steps.map(\.action) == [.click(.element(2)), .scroll(600), .press(["command", "l"]), .type("pink camera"), .click(.point(x: 640, y: 400.5))])
        #expect(reply.steps.last?.effect == .send)
    }

    @Test func oneBadStepRejectsAll() {
        let bad = [
            #"{"steps":[{"action":"click","element":1,"effect":"nothing"},{"action":"shell","cmd":"rm -rf ~","effect":"nothing"}]}"#,
            #"{"steps":[{"action":"click","element":9,"effect":"nothing"}]}"#,
            #"{"steps":[{"action":"click","x":5000,"y":10,"effect":"nothing"}]}"#,
            #"{"steps":[{"action":"click","element":1}]}"#,
            #"{"steps":[{"action":"click","element":1,"effect":"maybe"}]}"#,
            #"{"steps":[{"action":"scroll","amount":99999,"effect":"nothing"}]}"#,
            #"{"steps":[{"action":"press","keys":["command","option"],"effect":"nothing"}]}"#,
            #"{"steps":[{"action":"press","keys":["command","a","b"],"effect":"nothing"}]}"#,
            #"{"steps":[{"action":"open","app":"/bin/sh","effect":"nothing"}]}"#,
            #"{"say":""}"#,
            "no json here",
        ]
        for text in bad { #expect(throws: SkyPlan.Rejected.self, "\(text)") { try SkyPlan.parse(text, elements: 3, size: size) } }
        let nine = "{\"steps\":[" + Array(repeating: #"{"action":"wait","effect":"nothing"}"#, count: 9).joined(separator: ",") + "]}"
        #expect(throws: SkyPlan.Rejected.self) { try SkyPlan.parse(nine, elements: 0, size: size) }
    }

    @Test func answerOnlyIsDone() throws {
        let reply = try SkyPlan.parse(#"{"say":"It’s 21 °C in Berlin"}"#, elements: 0, size: size)
        #expect(reply.done && reply.steps.isEmpty)
    }

    @Test func asksBeforeAnythingWithAnEffect() {
        #expect(!SkyPlan.mustAsk(SkyStep(action: .scroll(100), effect: .nothing), askAlways: false))
        #expect(SkyPlan.mustAsk(SkyStep(action: .scroll(100), effect: .nothing), askAlways: true))
        for effect in SkyEffect.allCases where effect != .nothing { #expect(SkyPlan.mustAsk(SkyStep(action: .wait, effect: effect), askAlways: false)) }
        #expect(SkyEffect.pay.needsClick && SkyEffect.delete.needsClick && !SkyEffect.send.needsClick)
    }

    @Test func typedTextStaysOutOfSummaries() {
        #expect(SkyAction.type("my secret").summary == "Type 9 characters")
    }
}

@Suite struct SkyBuiltInTests {
    let none: (String) -> Bool = { _ in false }
    @Test func localCommands() {
        #expect(SkyBuiltIn.parse("Open Downloads.", installed: none)?.action == .open("downloads"))
        #expect(SkyBuiltIn.parse("please open safari", installed: none)?.action == .open("safari"))
        #expect(SkyBuiltIn.parse("Scroll down", installed: none)?.action == .scroll(600))
        #expect(SkyBuiltIn.parse("scroll up please", installed: none)?.action == .scroll(-600))
        #expect(SkyBuiltIn.parse("New tab", installed: none)?.action == .press(["command", "t"]))
        #expect(SkyBuiltIn.parse("Open Figma", installed: { $0 == "Figma" })?.action == .open("figma"))
    }
    @Test func everythingElseGoesToTheAI() {
        for said in ["Open the reviews for this camera", "open", "scroll to the comments", "copy the second paragraph", "What’s on my screen?"] {
            #expect(SkyBuiltIn.parse(said, installed: { _ in false }) == nil, "\(said)")
        }
    }
    @Test func appsAreOnlyFoundByName() {
        #expect(SkyApps.find("../../bin/sh", installed: SkyApps.installedApp) == nil)
        #expect(SkyApps.find("the Mail app", installed: { _ in false }) == .bundle("com.apple.mail"))
        #expect(SkyApps.find("my documents folder", installed: { _ in false }) == .folder(.documentDirectory))
    }
}

@Suite struct SkyBrainTests {
    let look = SkyLook(jpeg: Data([0xFF, 0xD8]), size: CGSize(width: 1280, height: 800), controls: ["1 button “Send” at 10,20"], app: "Mail")

    @Test func localStaysOnThisMac() throws {
        let brain = SkyBrain(provider: .local, endpoint: "http://localhost:11434/v1/", model: "qwen3-vl:8b", key: nil)
        let request = try brain.request(request: "send it", history: [], look: look)
        #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        #expect(body["model"] as? String == "qwen3-vl:8b")
        let far = SkyBrain(provider: .local, endpoint: "https://example.com/v1", model: "x", key: nil)
        #expect(throws: SkyBrain.Failure.self) { try far.request(request: "hi", history: [], look: look) }
    }

    @Test func anthropicRequest() throws {
        let brain = SkyBrain(provider: .anthropic, endpoint: SkyProvider.anthropic.defaultEndpoint, model: "claude-sonnet-5-5", key: "test-key")
        let request = try brain.request(request: "send it", history: ["Done: Click control 1"], look: look)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let content = ((body["messages"] as! [[String: Any]])[0]["content"]) as! [[String: Any]]
        #expect(content.map { $0["type"] as! String } == ["image", "text"])
        #expect((content[1]["text"] as! String).contains("Done: Click control 1"))
        let noKey = SkyBrain(provider: .anthropic, endpoint: SkyProvider.anthropic.defaultEndpoint, model: "m", key: nil)
        #expect(throws: SkyBrain.Failure.self) { try noKey.request(request: "hi", history: [], look: look) }
    }

    @Test func readsAnswers() throws {
        let openAI = Data(#"{"choices":[{"message":{"content":"{\"say\":\"hi\"}"}}]}"#.utf8)
        #expect(try SkyBrain.answer(from: openAI, provider: .local) == #"{"say":"hi"}"#)
        let anthropic = Data(#"{"content":[{"type":"text","text":"{\"say\":\"hi\"}"}]}"#.utf8)
        #expect(try SkyBrain.answer(from: anthropic, provider: .anthropic) == #"{"say":"hi"}"#)
        #expect(throws: SkyBrain.Failure.self) { try SkyBrain.answer(from: Data(#"{"error":{"message":"overloaded"}}"#.utf8), provider: .anthropic) }
    }

    @Test func screenshotPixelsMapToScreenPoints() {
        let display = CGRect(x: 1512, y: 0, width: 2560, height: 1440), image = CGSize(width: 1280, height: 720)
        #expect(SkyView.toScreen(x: 640, y: 360, image: image, display: display) == CGPoint(x: 2792, y: 720))
        #expect(SkyView.toImage(CGPoint(x: 2792, y: 720), image: image, display: display) == CGPoint(x: 640, y: 360))
    }
}
