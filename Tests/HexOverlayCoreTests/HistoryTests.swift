import Foundation
import Testing

@testable import HexOverlayCore

struct HistoryTests {
    @Test func `each event appends a typed line to the meeting's file`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = HistoryLog(folder: folder)
        let request = UUID()

        try log.append(
            .request(.init(id: request, request: .question("Why Swift?"), reasons: ["question_mark"], agents: ["claude"])),
            meeting: "m1")
        try log.append(
            .attempt(
                .init(
                    request: request, agent: "claude", options: ["model": "opus"], prompt: "TASK", outcome: .stopped,
                    text: "Because", error: nil, firstWords: .milliseconds(1500), duration: .seconds(3))),
            meeting: "m1")

        let lines = try String(contentsOf: log.url(forMeeting: "m1"), encoding: .utf8).split(separator: "\n")
        let events = try lines.map { try JSONValue.decode(Data($0.utf8)) }
        #expect(events.count == 2)
        #expect(events[0]["type"]?.stringValue == "request")
        #expect(events[0]["text"]?.stringValue == "Why Swift?")
        #expect(events[0]["at"]?.stringValue != nil)
        #expect(events[1]["type"]?.stringValue == "attempt")
        #expect(events[1]["request"]?.stringValue == request.uuidString)
        #expect(events[1]["outcome"]?.stringValue == "stopped")
        #expect(events[1]["firstWordsSeconds"] == .number(1.5))
    }
}
