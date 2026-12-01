import Foundation

/// Every request and every provider's attempt at it, appended one JSON object per line to a file per meeting.
public struct HistoryLog: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    public func url(forMeeting id: String) -> URL {
        folder.appending(path: "\(id).jsonl")
    }

    public func append(_ event: HistoryEvent, meeting: String, at date: Date = .now) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.withoutEscapingSlashes]
        var line = try encoder.encode(Line(at: date, event: event))
        line.append(0x0A)

        let url = url(forMeeting: meeting)
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
    }

    private struct Line: Encodable {
        let at: Date
        let event: HistoryEvent

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(at, forKey: .at)
            try event.encode(to: encoder)
        }

        enum CodingKeys: CodingKey { case at }
    }
}

public enum HistoryEvent: Sendable, Encodable {
    case meeting(Meeting)
    /// A provider started for the meeting and read its primer.
    case session(Session)
    case request(Asked)
    case attempt(Attempt)

    public struct Meeting: Sendable, Encodable {
        public let title: String
        public let startedAt: Date
        public let transcript: String

        public init(title: String, startedAt: Date, transcript: URL) {
            self.title = title
            self.startedAt = startedAt
            self.transcript = transcript.path
        }
    }

    public struct Session: Sendable, Encodable {
        public let agent: String
        public let command: String
        public let primer: String

        public init(agent: AgentSpec, primer: String) {
            self.agent = agent.id
            self.command = agent.commandLine
            self.primer = primer
        }
    }

    public struct Asked: Sendable, Encodable {
        public let id: UUID
        public let kind: String
        public let text: String?
        /// Why the question detector fired, when the request came from the transcript.
        public let reasons: [String]?
        public let agents: [String]

        public init(id: UUID, request: Request, reasons: [String], agents: [String]) {
            self.id = id
            (kind, text) =
                switch request {
                case .question(let text): ("question", text)
                case .suggest: ("suggest", nil)
                case .followUps: ("followUps", nil)
                case .recap: ("recap", nil)
                case .custom(let text): ("custom", text)
                }
            self.reasons = reasons.isEmpty ? nil : reasons
            self.agents = agents
        }
    }

    public struct Attempt: Sendable, Encodable {
        public enum Outcome: String, Sendable, Encodable {
            case answered
            case abstained
            case failed
            /// A newer request or the end of the meeting cut it off.
            case stopped
        }

        public let request: UUID
        public let agent: String
        public let options: [String: String]
        public let prompt: String
        public let outcome: Outcome
        public let text: String
        public let error: String?
        public let firstWordsSeconds: Double?
        public let seconds: Double

        public init(
            request: UUID, agent: String, options: [String: String], prompt: String, outcome: Outcome, text: String,
            error: String?, firstWords: Duration?, duration: Duration
        ) {
            self.request = request
            self.agent = agent
            self.options = options
            self.prompt = prompt
            self.outcome = outcome
            self.text = text
            self.error = error
            self.firstWordsSeconds = firstWords.map(\.seconds)
            self.seconds = duration.seconds
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .meeting(let meeting):
            try container.encode("meeting", forKey: .type)
            try meeting.encode(to: encoder)
        case .session(let session):
            try container.encode("session", forKey: .type)
            try session.encode(to: encoder)
        case .request(let asked):
            try container.encode("request", forKey: .type)
            try asked.encode(to: encoder)
        case .attempt(let attempt):
            try container.encode("attempt", forKey: .type)
            try attempt.encode(to: encoder)
        }
    }

    private enum CodingKeys: CodingKey { case type }
}

extension Duration {
    fileprivate var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
