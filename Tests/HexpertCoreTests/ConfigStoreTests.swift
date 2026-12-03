import Foundation
import Testing

@testable import HexpertCore

final class ConfigStoreTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "config-store-\(UUID())")

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func `moving in a legacy folder keeps its settings and repoints knowledge inside it`() throws {
        let legacy = ConfigStore(url: root.appending(path: "hex-overlay/config.json"))
        var config = OverlayConfig.defaults(name: "Donald")
        config.knowledge = [
            KnowledgeSource(path: legacy.notesFolder.path),
            KnowledgeSource(path: "~/Documents/resume.pdf"),
        ]
        try legacy.save(config)
        try FileManager.default.createDirectory(at: legacy.notesFolder, withIntermediateDirectories: true)
        try Data("Acme".utf8).write(to: legacy.notesFolder.appending(path: "Acme.md"))

        let store = ConfigStore(url: root.appending(path: "hexpert/config.json"))
        try store.moveIn(from: legacy.url.deletingLastPathComponent())

        var expected = config
        expected.knowledge[0].path = store.notesFolder.path
        #expect(try store.load() == expected)
        #expect(FileManager.default.fileExists(atPath: store.notesFolder.appending(path: "Acme.md").path))
        #expect(!legacy.exists)
    }
}
