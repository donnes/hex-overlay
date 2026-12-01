import Foundation

/// The settings file the app and its MCP server share.
public struct ConfigStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static let standard = ConfigStore(
        url: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/hex-overlay/config.json"))

    /// Notes agents write for the knowledge base, next to the settings file.
    public var notesFolder: URL { url.deletingLastPathComponent().appending(path: "notes") }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public var modified: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// The saved config, or the defaults when there's no file yet.
    public func load() throws -> OverlayConfig {
        guard exists else { return .defaults(name: OverlayConfig.systemFirstName) }
        return try JSONDecoder().decode(OverlayConfig.self, from: Data(contentsOf: url))
    }

    public func save(_ config: OverlayConfig) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(config).write(to: url, options: .atomic)
    }
}

extension OverlayConfig {
    public static var systemFirstName: String {
        NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
    }
}
