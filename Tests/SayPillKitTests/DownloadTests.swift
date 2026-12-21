import Foundation
import Testing
@testable import SayPillKit

/// Needs the internet: NETWORK_TESTS=1 swift test
@Suite(.enabled(if: ProcessInfo.processInfo.environment["NETWORK_TESTS"] != nil)) struct DownloadTests {
    private func model(_ files: [String]) -> SpeechModel {
        SpeechModel(id: "test-\(UUID())", name: "Test", note: "", repo: "FluidInference/cohere-transcribe-2.0-nano-coreml", subfolder: "q8/",
                    files: files, megabytes: 17, load: { _ in throw CancellationError() })
    }
    @Test func downloadsAndChecks() async throws {
        let m = model(["vocab.json", "cohere_cross_kv.mlmodelc"])   // one plain file, one folder with a checksummed file
        defer { try? FileManager.default.removeItem(at: m.folder) }
        #expect(!m.isInstalled)
        try await ModelDownloader.download(m) { _ in }
        #expect(m.isInstalled)
        for file in ["vocab.json", "cohere_cross_kv.mlmodelc/weights/weight.bin"] {
            #expect(FileManager.default.contentsEqual(atPath: m.folder.appendingPathComponent(file).path,
                                                      andPath: SpeechModel.with(id: "nano").folder.appendingPathComponent(file).path))
        }
    }
    @Test func missingFilesLeaveNothingBehind() async {
        let m = model(["does-not-exist.json"])
        await #expect(throws: (any Error).self) { try await ModelDownloader.download(m) { _ in } }
        #expect(!FileManager.default.fileExists(atPath: m.folder.path))
    }
}
