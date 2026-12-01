import Foundation
import HexOverlayCore
import os

enum ConfigFile {
    private static let logger = Logger(subsystem: "dev.donnes.hex-overlay", category: "config")
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    static let url = home.appending(path: ".config/hex-overlay/config.json")
    static let workspace = home.appending(path: "Library/Application Support/HexOverlay/workspace")
    static let history = home.appending(path: "Library/Application Support/HexOverlay/history")

    static func logURL(for name: String) -> URL {
        home.appending(path: "Library/Logs/HexOverlay/\(name).log")
    }

    /// Reads the config, writing the defaults on first launch. A file that doesn't load is left alone.
    static func load() -> OverlayConfig {
        try? FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let firstName = NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
        guard FileManager.default.fileExists(atPath: url.path) else {
            let config = OverlayConfig.defaults(name: firstName)
            save(config)
            return config
        }
        do {
            return try JSONDecoder().decode(OverlayConfig.self, from: Data(contentsOf: url))
        } catch {
            logger.error("Couldn't read \(url.path, privacy: .public), using defaults: \(error.localizedDescription, privacy: .public)")
            return OverlayConfig.defaults(name: firstName)
        }
    }

    static func save(_ config: OverlayConfig) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(config).write(to: url, options: .atomic)
        } catch {
            logger.error("Couldn't save \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The options each provider last reported, so Settings can show models without starting the provider.
enum OptionsCache {
    struct Entry: Codable {
        var commandLine: String
        var fetched: Date
        var options: [SessionOption]
    }

    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Caches/HexOverlay/provider-options.json")

    static func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    static func save(_ entries: [String: Entry]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}
