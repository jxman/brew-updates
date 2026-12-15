import Foundation
import Testing

/// The bundled `brew-askpass.sh` prints the typed password to stdout, so it must only run when
/// sudo started it. These tests start it from a test process instead, which must be refused.
@Suite("brew-askpass.sh")
struct AskpassScriptTests {
    private static let script = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "BrewUpdates/Resources/brew-askpass.sh")

    @Test func refusesToPromptWhenSudoIsNotTheParent() async throws {
        #expect(FileManager.default.isExecutableFile(atPath: Self.script.path))
        let result = try await ProcessRunner.run(URL(filePath: "/bin/sh"), arguments: [Self.script.path], environment: [:])
        #expect(result.exitCode == 1)
        #expect(result.stdoutText.isEmpty)
    }
}
