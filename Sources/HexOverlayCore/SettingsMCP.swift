import Foundation

/// A Model Context Protocol server on stdio that lets agents set up the overlay: the user's profile, quick facts,
/// instructions, knowledge sources and general settings. It edits the config file, which the running app reloads.
public struct SettingsMCP: Sendable {
    let store: ConfigStore
    let version: String
    let workingDirectory: URL

    static let protocolVersions = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]

    public init(store: ConfigStore, version: String, workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) {
        self.store = store
        self.version = version
        self.workingDirectory = workingDirectory
    }

    /// Answers newline-delimited JSON-RPC messages on stdin until it closes.
    public func run() async {
        var line = Data()
        do {
            for try await byte in FileHandle.standardInput.bytes {
                guard byte == UInt8(ascii: "\n") else {
                    line.append(byte)
                    continue
                }
                if let reply = await reply(to: line), let data = try? reply.encoded() {
                    FileHandle.standardOutput.write(data + Data("\n".utf8))
                }
                line.removeAll(keepingCapacity: true)
            }
        } catch {}
    }

    func reply(to line: Data) async -> JSONValue? {
        guard !line.allSatisfy({ $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\r") }) else { return nil }
        guard let message = try? JSONValue.decode(line) else {
            return ["jsonrpc": "2.0", "id": nil, "error": ["code": -32700, "message": "Parse error"]]
        }
        guard let method = message["method"]?.stringValue, let id = message["id"] else { return nil }
        do {
            return ["jsonrpc": "2.0", "id": id, "result": try await result(for: method, params: message["params"] ?? [:])]
        } catch {
            return ["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(error.code)), "message": .string(error.message)]]
        }
    }

    struct RPCError: Error {
        let code: Int
        let message: String
    }

    func result(for method: String, params: JSONValue) async throws(RPCError) -> JSONValue {
        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.stringValue ?? ""
            let version = Self.protocolVersions.contains(requested) ? requested : Self.protocolVersions.last!
            return [
                "protocolVersion": .string(version),
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "hex-overlay", "title": "Hex Overlay", "version": .string(self.version)],
                "instructions": """
                    Hex Overlay suggests what the user can say during a call, using answers from several AI agents. \
                    These tools set what those agents know: the user's profile, quick facts, instructions and \
                    knowledge files. Read the settings before changing them. Profile, facts and knowledge reach the \
                    agents when the next meeting starts; instructions apply from the next question.
                    """,
            ]
        case "ping":
            return [:]
        case "tools/list":
            return ["tools": .array(Tool.allCases.map(\.definition))]
        case "tools/call":
            guard let name = params["name"]?.stringValue, let tool = Tool(rawValue: name) else {
                throw RPCError(code: -32602, message: "Unknown tool \(params["name"]?.stringValue ?? "")")
            }
            do {
                let output = try await call(tool, arguments: params["arguments"] ?? [:])
                return ["content": [["type": "text", "text": .string(Self.text(output))]]]
            } catch {
                return ["content": [["type": "text", "text": .string(error.localizedDescription)]], "isError": true]
            }
        default:
            throw RPCError(code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tools

    enum Tool: String, CaseIterable {
        case getSettings = "get_settings"
        case updateSettings = "update_settings"
        case addKnowledge = "add_knowledge"
        case removeKnowledge = "remove_knowledge"
        case writeNote = "write_note"

        var definition: JSONValue {
            ["name": .string(rawValue), "description": .string(description), "inputSchema": inputSchema]
        }

        private var description: String {
            switch self {
            case .getSettings:
                "Read Hex Overlay's settings: the user's profile, quick facts, instructions, instruction presets, knowledge sources with how many files and tokens each one gives the agents, and the overlay's behavior."
            case .updateSettings:
                "Change any of Hex Overlay's settings. Pass only the ones to change. Text settings replace the whole value, so read them first to keep what's there."
            case .addKnowledge:
                "Add files or folders whose text every agent reads before a call, such as a resume, a job description or notes about the company. Reads Markdown, plain text, CSV, JSON, YAML and PDF; a folder adds its readable files, including subfolders."
            case .removeKnowledge:
                "Stop sharing files or folders with the agents. The files themselves are left alone."
            case .writeNote:
                "Save a Markdown note to the knowledge base, such as research about the company or the people on the call. Writing a note with the title of an existing one replaces it; get_settings lists the notes."
            }
        }

        private var inputSchema: JSONValue {
            switch self {
            case .getSettings:
                ["type": "object", "properties": [:]]
            case .updateSettings:
                [
                    "type": "object",
                    "properties": [
                        "name": text("The user's name as others say it in a call. Its first word spots questions meant for them."),
                        "about": text("A short description of the user: role, experience, what they're known for."),
                        "facts": text("Quick facts the agents treat as true, one per line, such as numbers, dates, rates and availability."),
                        "instructions": text("The user's own instructions for how to answer, sent after the preset's."),
                        "preset": [
                            "type": ["string", "null"],
                            "description": "The id of an instruction preset from get_settings, or null for none.",
                        ],
                        "searchMeetings": flag("Let the agents search earlier meetings recorded in Hex."),
                        "autoSuggest": flag("Suggest an answer whenever the other side asks a question."),
                        "hideFromSharing": flag("Keep the overlay out of screen shares and recordings."),
                        "allSpaces": flag("Show the overlay on every desktop Space."),
                        "position": [
                            "type": "string", "enum": .array(OverlayPosition.allCases.map { .string($0.rawValue) }),
                            "description": "Where the overlay sits on screen.",
                        ],
                    ],
                    "additionalProperties": false,
                ]
            case .writeNote:
                [
                    "type": "object",
                    "properties": [
                        "title": text("The note's title, which is also its file name."),
                        "text": text("The note in Markdown."),
                    ],
                    "required": ["title", "text"],
                    "additionalProperties": false,
                ]
            case .addKnowledge, .removeKnowledge:
                [
                    "type": "object",
                    "properties": [
                        "paths": [
                            "type": "array", "items": ["type": "string"], "minItems": 1,
                            "description": "Absolute paths of files or folders. A leading ~ means the home folder.",
                        ]
                    ],
                    "required": ["paths"],
                    "additionalProperties": false,
                ]
            }
        }

        private func text(_ description: String) -> JSONValue {
            ["type": "string", "description": .string(description)]
        }

        private func flag(_ description: String) -> JSONValue {
            ["type": "boolean", "description": .string(description)]
        }
    }

    struct ToolError: LocalizedError {
        let errorDescription: String?

        init(_ message: String) { errorDescription = message }
    }

    func call(_ tool: Tool, arguments: JSONValue) async throws -> JSONValue {
        var config = try store.load()
        switch tool {
        case .getSettings:
            return await settings(config)
        case .updateSettings:
            guard case .object(let changes) = arguments else { throw ToolError("Pass the settings to change as an object.") }
            for (key, value) in changes { try Self.set(key, to: value, in: &config) }
        case .addKnowledge:
            let paths = try paths(arguments)
            let missing = paths.filter { !FileManager.default.fileExists(atPath: $0) }
            guard missing.isEmpty else { throw ToolError("Nothing at \(missing.joined(separator: ", ")).") }
            for path in paths {
                if let index = config.knowledge.firstIndex(where: { resolve($0.path) == path }) {
                    config.knowledge[index].enabled = true
                } else {
                    config.knowledge.append(KnowledgeSource(path: Self.abbreviated(path)))
                }
            }
        case .removeKnowledge:
            let paths = try paths(arguments)
            let unknown = paths.filter { path in !config.knowledge.contains { resolve($0.path) == path } }
            guard unknown.isEmpty else {
                let sources = config.knowledge.map(\.path).joined(separator: ", ")
                throw ToolError("Not a knowledge source: \(unknown.joined(separator: ", ")). Sources: \(sources.isEmpty ? "none" : sources).")
            }
            config.knowledge.removeAll { paths.contains(resolve($0.path)) }
        case .writeNote:
            guard let title = arguments["title"]?.stringValue.map(Self.fileName), !title.isEmpty,
                let text = arguments["text"]?.stringValue
            else { throw ToolError("Pass a title and the note's text.") }
            try FileManager.default.createDirectory(at: store.notesFolder, withIntermediateDirectories: true)
            try text.write(to: store.notesFolder.appending(path: "\(title).md"), atomically: true, encoding: .utf8)
            let notes = Self.abbreviated(store.notesFolder.standardizedFileURL.path)
            if let index = config.knowledge.firstIndex(where: { $0.path == notes }) {
                config.knowledge[index].enabled = true
            } else {
                config.knowledge.append(KnowledgeSource(path: notes))
            }
        }
        try store.save(config)
        return await settings(config)
    }

    static func set(_ key: String, to value: JSONValue, in config: inout OverlayConfig) throws {
        func text() throws -> String {
            guard let text = value.stringValue else { throw ToolError("\(key) takes text.") }
            return text
        }
        func flag() throws -> Bool {
            guard let flag = value.boolValue else { throw ToolError("\(key) takes true or false.") }
            return flag
        }
        switch key {
        case "name": config.name = try text()
        case "about": config.about = try text()
        case "facts": config.facts = try text()
        case "instructions": config.instructions = try text()
        case "preset":
            if value == .null || value == "" {
                config.preset = nil
            } else if let preset = InstructionPreset.named(value.stringValue) {
                config.preset = preset.id
            } else {
                throw ToolError("No preset \(value.stringValue ?? "that"). Presets: \(InstructionPreset.all.map(\.id).joined(separator: ", ")).")
            }
        case "searchMeetings": config.searchMeetings = try flag()
        case "autoSuggest": config.autoSuggest = try flag()
        case "hideFromSharing": config.hideFromSharing = try flag()
        case "allSpaces": config.allSpaces = try flag()
        case "position":
            guard let position = value.stringValue.flatMap(OverlayPosition.init(rawValue:)) else {
                throw ToolError("position takes one of \(OverlayPosition.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            config.position = position
        default:
            throw ToolError("There's no setting \(key).")
        }
    }

    private func paths(_ arguments: JSONValue) throws -> [String] {
        let values = arguments["paths"]?.arrayValue ?? []
        let paths = values.compactMap(\.stringValue).filter { !$0.isEmpty }
        guard !paths.isEmpty, paths.count == values.count else { throw ToolError("Pass paths, a list of files or folders.") }
        return paths.map(resolve)
    }

    /// The absolute path, with ~ expanded and relative paths taken from the working directory.
    func resolve(_ path: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: workingDirectory).absoluteURL.standardizedFileURL.path
    }

    /// Paths in the home folder start with ~, like the ones Settings adds.
    static func abbreviated(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    func settings(_ config: OverlayConfig) async -> JSONValue {
        var knowledge: [JSONValue] = []
        for source in config.knowledge {
            let documents = await Knowledge.documents(at: source.path)
            knowledge.append([
                "path": .string(source.path), "enabled": .bool(source.enabled), "files": .number(Double(documents.count)),
                "tokens": .number(Double(documents.reduce(0) { $0 + $1.tokens })),
            ])
        }
        return [
            "name": .string(config.name),
            "about": .string(config.about),
            "facts": .string(config.facts),
            "preset": config.preset.map(JSONValue.string) ?? .null,
            "instructions": .string(config.instructions),
            "knowledge": .array(knowledge),
            "searchMeetings": .bool(config.searchMeetings),
            "autoSuggest": .bool(config.autoSuggest),
            "hideFromSharing": .bool(config.hideFromSharing),
            "allSpaces": .bool(config.allSpaces),
            "position": .string(config.position.rawValue),
            "notes": .array(noteTitles().map(JSONValue.string)),
            "presets": .array(
                InstructionPreset.all.map { ["id": .string($0.id), "name": .string($0.name), "instructions": .string($0.instructions)] }),
        ]
    }

    /// A title as a file name: no slashes or colons, which macOS paths and Finder reserve.
    static func fileName(_ title: String) -> String {
        title.replacing(/[\/:]/, with: "-").trimmingCharacters(in: .whitespacesAndNewlines.union(["."]))
    }

    private func noteTitles() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: store.notesFolder.path)) ?? []
        return files.filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) }.sorted()
    }

    static func text(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
