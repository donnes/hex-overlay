import Foundation

public struct HexMeeting: Sendable, Equatable {
    public let id: String
    public let title: String
    public let startedAt: Date
}

/// Reads Hex's meetings: which one is recording, through the `hex` CLI, and its live transcript file.
public struct Hex: Sendable {
    public let executable: String

    public init(executable: String) {
        self.executable = executable
    }

    public static let meetingsFolder = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/hex/meetings")

    public func transcriptURL(for meeting: HexMeeting) -> URL {
        Self.meetingsFolder.appending(path: meeting.id).appending(path: "transcript.rolling.ndjson")
    }

    public var mcpServer: MCPServer {
        MCPServer(name: "hex", command: executable, args: ["mcp"])
    }

    /// The meeting Hex is recording now, if any.
    @concurrent public func recordingMeeting() async throws -> HexMeeting? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["meetings", "list", "--json", "--limit", "1"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return try Self.recordingMeeting(fromListJSON: data)
    }

    static func recordingMeeting(fromListJSON data: Data) throws -> HexMeeting? {
        let list = try JSONValue.decode(data)
        guard let meeting = list["meetings"]?.arrayValue?.first, meeting["in_progress"]?.boolValue == true,
            let id = meeting["id"]?.stringValue
        else { return nil }
        let started = meeting["timestamp_ms"].flatMap { if case .number(let ms) = $0 { ms } else { nil } }
        return HexMeeting(
            id: id, title: meeting["title"]?.stringValue ?? "Meeting",
            startedAt: started.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .now)
    }
}

public enum ShellEnvironment {
    static let apiKeys = ["ANTHROPIC_API_KEY", "OPENAI_API_KEY", "XAI_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY"]

    /// The environment for agent processes. An app opened from Finder gets a bare PATH, so this takes the one
    /// the user's interactive login shell builds (where tools like mise add agent CLIs). Provider API keys are
    /// removed so each agent runs on the user's subscription login instead of billing an API key.
    @concurrent public static func forAgents() async -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        if let path = loginShellPath(shell: environment["SHELL"] ?? "/bin/zsh") { environment["PATH"] = path }
        for key in apiKeys { environment[key] = nil }
        return environment
    }

    private static func loginShellPath(shell: String) -> String? {
        let marker = "__HEX_OVERLAY_PATH__"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-ilc", "printf '\(marker)%s\(marker)' \"$PATH\""]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let parts = String(decoding: data, as: UTF8.self).components(separatedBy: marker)
        return parts.count >= 3 && !parts[1].isEmpty ? parts[1] : nil
    }
}
