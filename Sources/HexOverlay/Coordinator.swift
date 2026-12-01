import Foundation
import HexOverlayCore
import Observation
import os

enum AgentState: Equatable {
    case off
    case starting
    case ready
    case failed(String)
}

enum Answer: Equatable {
    case waiting
    case streaming(String)
    case done(String)
    case abstained
    case failed(String)
    /// Cut off by a newer request or the end of the meeting, with whatever arrived first.
    case stopped(String)
}

/// One request and every provider's answer to it.
struct Card: Identifiable {
    let id = UUID()
    let meeting: String
    let request: Request
    var answers: [String: Answer]
    /// Providers in the order their first words arrived.
    var arrived: [String] = []
    var latency: [String: Duration] = [:]
}

enum ProbeResult: Equatable {
    case running
    case answered(Duration)
    case failed(String)
}

@Observable
final class Coordinator {
    private(set) var config: OverlayConfig
    private(set) var meeting: HexMeeting?
    private(set) var agentStates: [String: AgentState] = [:]
    /// This meeting's requests, oldest first.
    private(set) var cards: [Card] = []
    /// Each provider's session options (model, effort), as it last reported them.
    private(set) var agentOptions: [String: [SessionOption]] = [:]
    private(set) var probes: [String: ProbeResult] = [:]
    private(set) var loadingOptions: Set<String> = []
    private(set) var optionErrors: [String: String] = [:]
    private(set) var knowledgeDocuments: [UUID: [KnowledgeDocument]] = [:]
    @ObservationIgnored var configDidChange: (OverlayConfig) -> Void = { _ in }

    @ObservationIgnored private let logger = Logger(subsystem: "dev.donnes.hex-overlay", category: "coordinator")
    @ObservationIgnored private var environment: [String: String]?
    @ObservationIgnored private var transcript = RollingTranscript()
    @ObservationIgnored private var transcriptModified: Date?
    @ObservationIgnored private var trigger: QuestionTrigger
    @ObservationIgnored private var sessions: [String: AgentSession] = [:]
    @ObservationIgnored private var turns: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var sentLines: [String: Set<TranscriptLine.Key>] = [:]
    /// The instructions each provider is following, so a change mid-meeting goes out with the next request.
    @ObservationIgnored private var sentInstructions: [String: String] = [:]
    @ObservationIgnored private var optionsCache = OptionsCache.load()
    @ObservationIgnored private let history = HistoryLog(folder: ConfigFile.history)
    @ObservationIgnored private var configModified = ConfigFile.store.modified

    init() {
        let config = ConfigFile.load()
        self.config = config
        self.trigger = QuestionTrigger(myNames: config.myNames)
        for agent in config.agents {
            if let cached = optionsCache[agent.id], cached.commandLine == agent.commandLine { agentOptions[agent.id] = cached.options }
        }
        Task { await loadKnowledge() }
        refreshStaleOptions()
    }

    // MARK: - Provider options

    private func refreshStaleOptions() {
        for agent in config.agents {
            let cached = optionsCache[agent.id]
            if cached?.commandLine != agent.commandLine || cached.map({ Date.now.timeIntervalSince($0.fetched) > 86_400 }) == true {
                loadOptions(agent.id)
            }
        }
    }

    /// Starts a throwaway session in the background to read the provider's options.
    func loadOptions(_ id: String) {
        guard let spec = config.agents.first(where: { $0.id == id }), !loadingOptions.contains(id) else { return }
        loadingOptions.insert(id)
        Task {
            defer { loadingOptions.remove(id) }
            do {
                let session = try AgentSession(spec: spec, environment: await agentEnvironment(), logURL: ConfigFile.logURL(for: "\(id)-options"))
                defer { Task { await session.stop() } }
                remember(try await session.start(cwd: ConfigFile.workspace, mcpServers: []), for: spec)
            } catch {
                optionErrors[id] = error.localizedDescription
                logger.error("\(id, privacy: .public) options failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func remember(_ options: [SessionOption], for spec: AgentSpec) {
        guard config.agents.first(where: { $0.id == spec.id })?.commandLine == spec.commandLine else { return }
        agentOptions[spec.id] = options
        optionErrors[spec.id] = nil
        optionsCache[spec.id] = OptionsCache.Entry(commandLine: spec.commandLine, fetched: .now, options: options)
        OptionsCache.save(optionsCache)
    }

    private var hex: Hex { Hex(executable: config.hexPath) }

    func run() async {
        var tick = 0
        while !Task.isCancelled {
            if tick % 8 == 0 {
                reloadChangedConfig()
                await checkMeeting()
            }
            if meeting != nil { readTranscript() }
            tick += 1
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func agentEnvironment() async -> [String: String] {
        if let environment { return environment }
        let loaded = await ShellEnvironment.forAgents()
        environment = loaded
        return loaded
    }

    // MARK: - Settings

    func update(_ change: (inout OverlayConfig) -> Void) {
        var changed = config
        change(&changed)
        guard changed != config else { return }
        ConfigFile.save(changed)
        apply(changed)
    }

    /// Picks up changes other programs, such as the MCP server, made to the config file.
    private func reloadChangedConfig() {
        let modified = ConfigFile.store.modified
        guard modified != configModified else { return }
        configModified = modified
        do {
            let saved = try ConfigFile.store.load()
            if saved != config { apply(saved) }
        } catch {
            logger.error("Couldn't reload the config: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func apply(_ changed: OverlayConfig) {
        let old = config
        config = changed
        if config.name != old.name { trigger = QuestionTrigger(myNames: config.myNames) }
        if config.knowledge != old.knowledge { Task { await loadKnowledge() } }
        applyAgentChanges(from: old.agents)
        configDidChange(config)
    }

    func updateAgent(_ id: String, _ change: (inout AgentSpec) -> Void) {
        update { config in
            guard let index = config.agents.firstIndex(where: { $0.id == id }) else { return }
            change(&config.agents[index])
        }
    }

    private func applyAgentChanges(from old: [AgentSpec]) {
        for previous in old where !config.agents.contains(where: { $0.id == previous.id }) {
            stopAgent(previous.id)
            agentOptions[previous.id] = nil
            probes[previous.id] = nil
        }
        for spec in config.agents {
            let previous = old.first { $0.id == spec.id }
            guard previous?.commandLine != spec.commandLine else { continue }
            if previous != nil { agentOptions[spec.id] = nil }
            loadOptions(spec.id)
        }
        guard meeting != nil else { return }
        for spec in config.agents {
            let previous = old.first { $0.id == spec.id }
            if !spec.enabled {
                if sessions[spec.id] != nil { stopAgent(spec.id) }
            } else if previous?.enabled != true || previous?.commandLine != spec.commandLine {
                stopAgent(spec.id)
                startAgent(spec)
            } else if previous?.options != spec.options, let session = sessions[spec.id] {
                for (id, value) in spec.options where previous?.options[id] != value {
                    Task {
                        do { try await session.setOption(id, to: value) } catch {
                            logger.error("\(spec.id, privacy: .public) didn't take \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                        }
                    }
                }
            }
        }
    }

    private func loadKnowledge() async {
        var documents: [UUID: [KnowledgeDocument]] = [:]
        for source in config.knowledge {
            documents[source.id] = await Knowledge.documents(at: source.path)
        }
        knowledgeDocuments = documents
    }

    private var primer: String {
        let knowledge = config.knowledge.filter(\.enabled).flatMap { knowledgeDocuments[$0.id] ?? [] }
        return Prompts.primer(
            name: config.name, about: config.about, knowledge: knowledge, facts: config.facts,
            instructions: config.allInstructions, searchMeetings: config.searchMeetings)
    }

    private var mcpServers: [MCPServer] { config.searchMeetings ? [hex.mcpServer] : [] }

    // MARK: - Meeting

    private func checkMeeting() async {
        let current: HexMeeting?
        do {
            current = try await hex.recordingMeeting()
        } catch {
            logger.error("Couldn't ask Hex for meetings: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard current?.id != meeting?.id else { return }
        if meeting != nil { endMeeting() }
        guard let current else { return }
        await loadKnowledge()
        startMeeting(current)
    }

    private func startMeeting(_ meeting: HexMeeting) {
        logger.info("Meeting started: \(meeting.id, privacy: .public)")
        self.meeting = meeting
        transcript = RollingTranscript()
        transcriptModified = nil
        trigger = QuestionTrigger(myNames: config.myNames)
        cards = []
        record(
            .meeting(.init(title: meeting.title, startedAt: meeting.startedAt, transcript: hex.transcriptURL(for: meeting))),
            meeting: meeting.id)
        for spec in config.agents where spec.enabled { startAgent(spec) }
    }

    private func endMeeting() {
        logger.info("Meeting ended")
        meeting = nil
        for id in Array(sessions.keys) { stopAgent(id) }
    }

    private func readTranscript() {
        guard let meeting else { return }
        let url = hex.transcriptURL(for: meeting)
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard let modified, modified != transcriptModified,
            let contents = try? String(contentsOf: url, encoding: .utf8)
        else { return }
        transcriptModified = modified
        let newLines = transcript.update(with: contents)
        guard !newLines.isEmpty, config.autoSuggest else { return }
        if let question = trigger.evaluate(transcript: transcript.cleaned, newLines: newLines, now: .now) {
            logger.info("Question (\(question.reasons.joined(separator: ","), privacy: .public)): \(question.question, privacy: .private)")
            ask(.question(question.question), reasons: question.reasons)
        }
    }

    // MARK: - Asking

    func ask(_ request: Request, reasons: [String] = []) {
        guard let meeting else { return }
        let ready = config.agents.filter { agentStates[$0.id] == .ready }
        guard !ready.isEmpty else { return }
        let card = Card(
            meeting: meeting.id, request: request, answers: Dictionary(uniqueKeysWithValues: ready.map { ($0.id, Answer.waiting) }))
        cards.append(card)
        record(.request(.init(id: card.id, request: request, reasons: reasons, agents: ready.map(\.id))), meeting: meeting.id)

        let lines = transcript.cleaned
        let asked = ContinuousClock.now
        for spec in ready {
            guard let session = sessions[spec.id] else { continue }
            let unsent = lines.filter { !(sentLines[spec.id]?.contains($0.key) ?? false) }
            sentLines[spec.id, default: []].formUnion(unsent.map(\.key))
            let instructions = config.allInstructions
            let changed = sentInstructions[spec.id] == instructions ? nil : instructions
            sentInstructions[spec.id] = instructions
            let prompt = Prompts.ask(name: config.name, newLines: unsent, request: request, instructions: changed)
            let previous = turns[spec.id]
            turns[spec.id] = Task {
                await session.cancelTurn()
                await previous?.value
                await stream(prompt, to: session, card: card, agent: spec.id, asked: asked)
            }
        }
    }

    private func stream(_ prompt: String, to session: AgentSession, card: Card, agent: String, asked: ContinuousClock.Instant) async {
        var text = ""
        var firstWords: Duration?
        let answer: Answer
        let options = await session.optionValues
        do {
            for try await chunk in try await session.prompt(prompt) {
                if firstWords == nil {
                    firstWords = .now - asked
                    arrived(card: card.id, agent: agent, after: .now - asked)
                }
                text += chunk
                setAnswer(.streaming(text), card: card.id, agent: agent)
            }
            let final = text.trimmingCharacters(in: .whitespacesAndNewlines)
            answer =
                if sessions[agent] !== session { .stopped(text) }
                else if final.isEmpty || final == Prompts.abstain || final == "…" { .abstained }
                else { .done(final) }
        } catch AgentError.cancelled {
            answer = .stopped(text)
        } catch {
            answer = sessions[agent] !== session ? .stopped(text) : .failed(error.localizedDescription)
        }
        setAnswer(answer, card: card.id, agent: agent)

        let (outcome, failure): (HistoryEvent.Attempt.Outcome, String?) =
            switch answer {
            case .done, .streaming, .waiting: (.answered, nil)
            case .abstained: (.abstained, nil)
            case .failed(let message): (.failed, message)
            case .stopped: (.stopped, nil)
            }
        record(
            .attempt(
                .init(
                    request: card.id, agent: agent, options: options, prompt: prompt, outcome: outcome, text: text,
                    error: failure, firstWords: firstWords, duration: .now - asked)),
            meeting: card.meeting)
    }

    private func arrived(card id: UUID, agent: String, after latency: Duration) {
        logger.info("\(agent, privacy: .public) first words after \(latency, privacy: .public)")
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].arrived.append(agent)
        cards[index].latency[agent] = latency
    }

    private func setAnswer(_ answer: Answer, card id: UUID, agent: String) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].answers[agent] = answer
    }

    private func record(_ event: HistoryEvent, meeting: String) {
        do {
            try history.append(event, meeting: meeting)
        } catch {
            logger.error("Couldn't save history for \(meeting, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Agents

    private func startAgent(_ spec: AgentSpec) {
        agentStates[spec.id] = .starting
        sentLines[spec.id] = []
        sentInstructions[spec.id] = config.allInstructions
        let primer = primer
        let mcpServers = mcpServers
        let meetingID = meeting?.id
        let started = ContinuousClock.now
        turns[spec.id] = Task {
            do {
                let session = try AgentSession(spec: spec, environment: await agentEnvironment(), logURL: ConfigFile.logURL(for: spec.id))
                guard !Task.isCancelled else { return await session.stop() }
                sessions[spec.id] = session
                remember(try await session.start(cwd: ConfigFile.workspace, mcpServers: mcpServers), for: spec)
                for try await _ in try await session.prompt(primer) {}
                guard sessions[spec.id] === session else { return }
                agentStates[spec.id] = .ready
                if let meetingID { record(.session(.init(agent: spec, primer: primer)), meeting: meetingID) }
                logger.info("\(spec.id, privacy: .public) ready after \(ContinuousClock.now - started, privacy: .public)")
            } catch {
                guard !Task.isCancelled else { return }
                agentStates[spec.id] = .failed(error.localizedDescription)
                logger.error("\(spec.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func stopAgent(_ id: String) {
        turns.removeValue(forKey: id)?.cancel()
        if let session = sessions.removeValue(forKey: id) {
            Task { await session.stop() }
        }
        agentStates[id] = .off
    }

    /// Times a one-word answer from a fresh session.
    func test(_ id: String) {
        guard let spec = config.agents.first(where: { $0.id == id }), probes[id] != .running else { return }
        probes[id] = .running
        Task {
            do {
                let session = try AgentSession(spec: spec, environment: await agentEnvironment(), logURL: ConfigFile.logURL(for: "\(id)-test"))
                defer { Task { await session.stop() } }
                remember(try await session.start(cwd: ConfigFile.workspace, mcpServers: []), for: spec)
                let asked = ContinuousClock.now
                var latency: Duration?
                for try await _ in try await session.prompt("Reply with exactly: ok") where latency == nil {
                    latency = .now - asked
                }
                probes[id] = .answered(latency ?? .now - asked)
            } catch {
                probes[id] = .failed(error.localizedDescription)
            }
        }
    }

    func shutdown() {
        for id in Array(sessions.keys) { stopAgent(id) }
    }
}
