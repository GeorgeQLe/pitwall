import Foundation
import PitwallAppSupport
import PitwallCore
import XCTest

final class LocalProviderSnapshotLoaderTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("pitwall-loader-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    func testCodexSessionsAreDetectedFromOneFile() throws {
        try write("{}", to: ".codex/sessions/2026/01/a.jsonl")
        try write("{}", to: ".codex/sessions/2026/02/b.jsonl")

        let files = try loader().loadCodexSnapshot().files

        XCTAssertEqual(files.keys.filter { $0.hasPrefix("sessions/") }.count, 1)
    }

    func testCodexLogHintIsFoundWhenTheReadLimitSplitsACharacter() throws {
        let limit = 128 * 1_024
        let hint = "rate-limit "
        let padding = String(repeating: "x", count: limit - hint.utf8.count - 1)
        try write(hint + padding + "é", to: ".codex/logs/app.log")

        let files = try loader().loadCodexSnapshot().files

        XCTAssertEqual(files["logs/app.log"], "rate-limit")
    }

    func testGeminiTokenCountIsReadFromALongSession() throws {
        let messages = String(repeating: "m", count: 300 * 1_024)
        try write(
            "{\"messages\":\"\(messages)\",\"tokenCount\":4321}",
            to: ".gemini/tmp/project/chats/session-1.json"
        )

        let snapshot = try loader().loadGeminiSnapshot()

        XCTAssertEqual(snapshot.files["tmp/project/chats/session-1.json"], "{\"tokenCount\":4321}")
        XCTAssertEqual(try tokenCount(in: snapshot), "4321")
    }

    func testGeminiTokenCountComesFromTheLatestSession() throws {
        for index in 0..<20 {
            let url = try write(
                "{\"tokenCount\":\(index)}",
                to: ".gemini/tmp/project-\(index % 3)/chats/session-\(index).json"
            )
            // Session 7 is the newest; names and creation order do not matter.
            let age = TimeInterval(((index + 13) % 20 + 1) * -60)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1_800_000_000 + age)],
                ofItemAtPath: url.path
            )
        }

        XCTAssertEqual(try tokenCount(in: loader().loadGeminiSnapshot()), "7")
    }

    private func loader() -> LocalProviderSnapshotLoader {
        LocalProviderSnapshotLoader(environment: [:], homeDirectory: home)
    }

    private func tokenCount(in snapshot: LocalProviderFileSnapshot) throws -> String? {
        try GeminiLocalDetector().detect(from: snapshot).payloads.first?.values["tokenCountObserved"]
    }

    @discardableResult
    private func write(_ text: String, to path: String) throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
        return url
    }
}
