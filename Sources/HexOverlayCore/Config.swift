import Foundation

/// An ACP agent the overlay can run: a command that speaks the Agent Client Protocol over stdio.
public struct AgentSpec: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var command: String
    public var args: [String]
    public var enabled: Bool
    /// Values for the agent's session config options (such as "model"), keyed by option id.
    public var options: [String: String]

    public init(id: String, name: String, command: String, args: [String] = [], enabled: Bool, options: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.command = command
        self.args = args
        self.enabled = enabled
        self.options = options
    }

    /// The command and its arguments as one line, split on spaces.
    public var commandLine: String {
        get { ([command] + args).joined(separator: " ") }
        set {
            let parts = newValue.split(whereSeparator: \.isWhitespace).map(String.init)
            command = parts.first ?? ""
            args = Array(parts.dropFirst())
        }
    }

    public static let claude = AgentSpec(
        id: "claude", name: "Claude", command: "npx", args: ["-y", "@agentclientprotocol/claude-agent-acp@0.113.0"], enabled: true)
    public static let codex = AgentSpec(
        id: "codex", name: "Codex", command: "npx", args: ["-y", "@agentclientprotocol/codex-acp@2.12.1"], enabled: true)

    /// Agents offered under Add Provider, with the launch commands from the ACP registry.
    public static let presets = [
        AgentSpec(id: "antigravity", name: "Antigravity", command: "agy", args: ["acp"], enabled: true),
        AgentSpec(id: "grok", name: "Grok", command: "grok", args: ["agent", "stdio"], enabled: true),
        AgentSpec(id: "gemini", name: "Gemini CLI", command: "npx", args: ["-y", "@google/gemini-cli@0.61.0", "--acp"], enabled: true),
        AgentSpec(id: "copilot", name: "GitHub Copilot", command: "npx", args: ["-y", "@github/copilot@1.0.88", "--acp"], enabled: true),
        AgentSpec(id: "cursor", name: "Cursor", command: "cursor-agent", args: ["acp"], enabled: true),
    ]
}

/// A file or folder whose text goes into every provider's context.
public struct KnowledgeSource: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var path: String
    public var enabled: Bool

    public init(id: UUID = UUID(), path: String, enabled: Bool = true) {
        self.id = id
        self.path = path
        self.enabled = enabled
    }
}

/// Where the overlay sits on screen. It snaps to the nearest one when dragged.
public enum OverlayPosition: String, Codable, Sendable, CaseIterable {
    case topLeft, topCenter, topRight, bottomLeft, bottomCenter, bottomRight

    public enum Column: Sendable { case left, center, right }

    public init(column: Column, top: Bool) {
        self =
            switch column {
            case .left: top ? .topLeft : .bottomLeft
            case .center: top ? .topCenter : .bottomCenter
            case .right: top ? .topRight : .bottomRight
            }
    }

    public var column: Column {
        switch self {
        case .topLeft, .bottomLeft: .left
        case .topCenter, .bottomCenter: .center
        case .topRight, .bottomRight: .right
        }
    }

    public var isTop: Bool { [.topLeft, .topCenter, .topRight].contains(self) }
}

public struct OverlayConfig: Codable, Sendable, Equatable {
    /// The user's name, as the other side would say it. Used in prompts and to spot questions addressed to them.
    public var name: String
    public var about: String
    public var facts: String
    /// The id of the chosen `InstructionPreset`, if any.
    public var preset: String?
    /// The user's own instructions, sent after the preset's.
    public var instructions: String
    public var knowledge: [KnowledgeSource]
    public var searchMeetings: Bool
    public var autoSuggest: Bool
    public var hideFromSharing: Bool
    public var allSpaces: Bool
    public var position: OverlayPosition
    public var hexPath: String
    public var agents: [AgentSpec]
    /// Whether the user finished Set Up Hex Overlay.
    public var setupComplete: Bool

    public static func defaults(name: String) -> OverlayConfig {
        OverlayConfig(
            name: name,
            about: "",
            facts: "",
            preset: nil,
            instructions: "",
            knowledge: [],
            searchMeetings: true,
            autoSuggest: true,
            hideFromSharing: true,
            allSpaces: true,
            position: .topCenter,
            hexPath: "/Applications/Hex.app/Contents/MacOS/hex",
            agents: [.claude, .codex],
            setupComplete: false
        )
    }

    /// The preset's instructions followed by the user's own.
    public var allInstructions: String {
        [InstructionPreset.named(preset)?.instructions ?? "", instructions]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    public var myNames: [String] {
        name.split(separator: " ").first.map { [String($0)] } ?? []
    }
}

extension OverlayConfig {
    /// Settings missing from the file, such as ones added in a later version, take their default values.
    /// A config from before setup existed counts as set up.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults(name: "")
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
            try container.decodeIfPresent(T.self, forKey: key) ?? fallback
        }
        name = try value(.name, defaults.name)
        about = try value(.about, defaults.about)
        facts = try value(.facts, defaults.facts)
        preset = try container.decodeIfPresent(String.self, forKey: .preset)
        instructions = try value(.instructions, defaults.instructions)
        knowledge = try value(.knowledge, defaults.knowledge)
        searchMeetings = try value(.searchMeetings, defaults.searchMeetings)
        autoSuggest = try value(.autoSuggest, defaults.autoSuggest)
        hideFromSharing = try value(.hideFromSharing, defaults.hideFromSharing)
        allSpaces = try value(.allSpaces, defaults.allSpaces)
        position = try value(.position, defaults.position)
        hexPath = try value(.hexPath, defaults.hexPath)
        agents = try value(.agents, defaults.agents)
        setupComplete = try value(.setupComplete, true)
    }
}
