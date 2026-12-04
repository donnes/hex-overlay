import HexpertCore
import SwiftUI

struct OverlayView: View {
    /// Transparent space around the bar and answers that leaves room for their shadow.
    static let margins = EdgeInsets(top: 28, leading: 44, bottom: 60, trailing: 44)
    /// How far the bar and answers sit from the edges of the screen.
    static let screenGap: CGFloat = 12

    let coordinator: Coordinator
    let openSettings: () -> Void
    @State private var expanded = true

    var body: some View {
        let top = coordinator.config.position.isTop
        VStack(spacing: 8) {
            if !top { answers(top: false) }
            PillBar(coordinator: coordinator, expanded: $expanded, openSettings: openSettings)
            if top { answers(top: true) }
        }
        .padding(Self.margins)
        .fixedSize()
        .animation(.smooth(duration: 0.22), value: expanded)
        .onChange(of: coordinator.cards.last?.id) { expanded = true }
        .environment(\.colorScheme, .dark)
    }

    /// Collapsing hides the answers instead of removing them, because resizing the window during
    /// SwiftUI's animation makes the bar jump. Clicks pass through the transparent area.
    @ViewBuilder private func answers(top: Bool) -> some View {
        if coordinator.meeting != nil {
            AnswerPanel(coordinator: coordinator)
                .opacity(expanded ? 1 : 0)
                .offset(y: expanded ? 0 : top ? -6 : 6)
                .disabled(!expanded)
                .accessibilityHidden(!expanded)
        }
    }
}

private struct Glass<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color(red: 0.094, green: 0.094, blue: 0.11).opacity(0.8))
            }
            .overlay { shape.strokeBorder(.white.opacity(0.09)) }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.4), radius: 18, y: 12)
    }
}

extension View {
    fileprivate func glass(_ shape: some Shape & InsettableShape) -> some View { modifier(Glass(shape: shape)) }
}

// MARK: - Bar

private struct PillBar: View {
    let coordinator: Coordinator
    @Binding var expanded: Bool
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            listening.allowsHitTesting(false)
            divider
            Button(action: { coordinator.ask(.suggest) }) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text("Suggest")
                    Text("⌃⌥Space").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(.white.opacity(0.14), in: .capsule)
            }
            .buttonStyle(.pressable)
            .disabled(coordinator.meeting == nil)
            providers
            divider
            PresetMenu(coordinator: coordinator)
            IconButton(symbol: "gearshape", label: "Settings", action: openSettings)
            if coordinator.meeting != nil {
                IconButton(symbol: expanded == coordinator.config.position.isTop ? "chevron.up" : "chevron.down", label: expanded ? "Hide Answers" : "Show Answers") {
                    expanded.toggle()
                }
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(OverlayDragArea(collapsed: !expanded))
        .glass(Capsule())
    }

    @ViewBuilder private var listening: some View {
        if let meeting = coordinator.meeting {
            HStack(spacing: 6) {
                Image(systemName: "waveform").foregroundStyle(Color(red: 1, green: 0.41, blue: 0.38))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(elapsed(since: meeting.startedAt, at: context.date)).monospacedDigit().foregroundStyle(.white.opacity(0.62))
                }
            }
        } else {
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                Text("Waiting for a Hex meeting")
            }
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var providers: some View {
        HStack(spacing: 4) {
            ForEach(coordinator.config.agents.filter(\.enabled)) { agent in
                let state = coordinator.agentStates[agent.id] ?? .off
                ProviderIcon(id: agent.id, size: 22)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(state.color).frame(width: 6, height: 6)
                            .overlay { Circle().stroke(Color(red: 0.094, green: 0.094, blue: 0.11), lineWidth: 1.5) }
                            .offset(x: 1, y: 1)
                    }
                    .help(state.help(agent.name))
            }
        }
        .padding(.horizontal, 4)
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 18).padding(.horizontal, 6)
    }

    private func elapsed(since start: Date, at now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60) : String(format: "%02d:%02d", minutes, seconds % 60)
    }
}

extension AgentState {
    var color: Color {
        switch self {
        case .off: Color(white: 0.5)
        case .starting: .orange
        case .ready: Color(red: 0.19, green: 0.82, blue: 0.35)
        case .failed: .red
        }
    }

    func help(_ name: String) -> String {
        switch self {
        case .off: "\(name) is off"
        case .starting: "\(name) is starting"
        case .ready: "\(name) is ready"
        case .failed(let message): "\(name) failed: \(message)"
        }
    }
}

private struct PresetMenu: View {
    let coordinator: Coordinator
    @State private var hovering = false

    private var preset: InstructionPreset? { InstructionPreset.named(coordinator.config.preset) }

    var body: some View {
        Menu {
            Picker("Preset", selection: coordinator.binding(\.preset)) {
                Label("No Preset", systemImage: "nosign").tag(String?.none)
                ForEach(InstructionPreset.all) { Label($0.name, systemImage: $0.symbol).tag(String?.some($0.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: preset?.symbol ?? "text.book.closed")
                Text(preset?.name ?? "No Preset")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .foregroundStyle(.white.opacity(hovering ? 1 : 0.62))
            .background(.white.opacity(hovering ? 0.1 : 0), in: .capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .accessibilityLabel("Preset")
    }
}

private struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 28
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let highlighted = hovering && isEnabled
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: size, height: size)
                .foregroundStyle(.white.opacity(isEnabled ? (highlighted ? 1 : 0.62) : 0.2))
                .background(.white.opacity(highlighted ? 0.1 : 0), in: .circle)
        }
        .buttonStyle(.pressable)
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    fileprivate static var pressable: PressableStyle { PressableStyle() }
}

// MARK: - Answers

extension Request {
    var heading: (title: String, detail: String?) {
        switch self {
        case .question(let text): ("They asked", text)
        case .suggest: ("What should I say?", nil)
        case .followUps: ("Follow-up questions", nil)
        case .recap: ("Recap", nil)
        case .custom(let text): ("You asked", text)
        }
    }
}

private struct AnswerPanel: View {
    let coordinator: Coordinator
    /// The card on screen, or nil to follow the newest.
    @State private var selected: UUID?
    @State private var question = ""

    var body: some View {
        let cards = coordinator.cards
        let index = selected.flatMap { id in cards.firstIndex { $0.id == id } } ?? cards.count - 1
        VStack(spacing: 0) {
            if cards.indices.contains(index) {
                header(cards[index].request, pager: pager(cards, at: index))
                answers(cards[index])
            }
            footer
        }
        .frame(width: 600)
        .foregroundStyle(.white)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onChange(of: cards.last?.id) { selected = nil }
    }

    @ViewBuilder private func pager(_ cards: [Card], at index: Int) -> some View {
        if cards.count > 1 {
            HStack(spacing: 2) {
                IconButton(symbol: "chevron.left", label: "Earlier Question", size: 22) { selected = cards[index - 1].id }
                    .disabled(index == 0)
                Text("\(index + 1) of \(cards.count)").monospacedDigit()
                IconButton(symbol: "chevron.right", label: "Later Question", size: 22) { selected = cards[index + 1].id }
                    .disabled(index == cards.count - 1)
            }
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func header(_ request: Request, pager: some View) -> some View {
        let (title, detail) = request.heading
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "text.bubble").foregroundStyle(.white.opacity(0.45))
            Text("\(Text(title).fontWeight(.semibold).foregroundStyle(.white.opacity(0.75)))\(detail.map { " · \($0)" } ?? "")")
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            pager
        }
        .font(.system(size: 12.5))
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 14)
    }

    @ViewBuilder private func answers(_ card: Card) -> some View {
        let agents = coordinator.config.agents
        let failed = agents.map(\.id).filter { if case .failed = card.answers[$0] { !card.arrived.contains($0) } else { false } }
        let shown = (card.arrived + failed).filter { card.answers[$0] != .abstained }
        let waiting = agents.filter { card.answers[$0.id] == .waiting }

        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element) { index, id in
                    if index > 0 { Divider().overlay(.white.opacity(0.07)) }
                    AnswerCard(
                        agent: agents.first { $0.id == id }, id: id, answer: card.answers[id] ?? .waiting,
                        latency: card.latency[id])
                }
            }
            .padding(.top, 4)
        }
        .scrollIndicators(.never)
        .frame(maxHeight: 430)

        if !waiting.isEmpty {
            WaitingRow(agents: waiting)
        } else if shown.isEmpty {
            let stopped = card.answers.values.contains { if case .stopped = $0 { true } else { false } }
            Text(stopped ? "Stopped before answering" : "Nothing to suggest")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.4))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Chip(symbol: "text.bubble", title: "What should I say?") { coordinator.ask(.suggest) }
            Chip(symbol: "arrow.turn.down.right", title: "Follow-up questions") { coordinator.ask(.followUps) }
            Chip(symbol: "list.bullet", title: "Recap") { coordinator.ask(.recap) }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.4))
                TextField("Ask about the call", text: $question)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        coordinator.ask(.custom(text))
                        question = ""
                    }
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(0.06), in: .rect(cornerRadius: 8))
            .padding(.leading, 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(alignment: .top) {
            if !coordinator.cards.isEmpty { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
        }
    }
}

private struct AnswerCard: View {
    let agent: AgentSpec?
    let id: String
    let answer: Answer
    let latency: Duration?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ProviderLabel(id: id, name: agent?.name ?? id)
                Spacer()
                if case .stopped = answer {
                    Text("Stopped").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.4))
                } else if let latency {
                    Text(latency.formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1))))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }

    @ViewBuilder private var content: some View {
        switch answer {
        case .streaming(let text), .done(let text), .stopped(let text):
            let suggestion = Suggestion(text)
            MarkdownText(markdown: suggestion.say)
                .font(.system(size: 14.5))
                .foregroundStyle(.white.opacity(0.92))
            if let note = suggestion.note {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "lightbulb")
                    Text(note)
                }
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 2)
            }
        case .failed(let message):
            Text(message).font(.system(size: 12.5)).foregroundStyle(.red.opacity(0.9)).lineLimit(3)
        case .waiting, .abstained:
            EmptyView()
        }
    }
}

/// A reply's Markdown with every block at the same size: paragraphs, headings, lists and code.
struct MarkdownText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(MarkdownBlock.parse(markdown).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text): inline(text)
                case .heading(let text): inline(text).fontWeight(.semibold)
                case .bullet(let text): item("•", text)
                case .numbered(let number, let text): item("\(number).", text)
                case .code(let text):
                    Text(text)
                        .font(.system(size: 13, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.foreground.opacity(0.06), in: .rect(cornerRadius: 6))
                }
            }
        }
        .lineSpacing(2)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: text, options: options)) ?? AttributedString(text))
    }

    private func item(_ marker: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(marker).foregroundStyle(.secondary).frame(minWidth: 12, alignment: .trailing)
            inline(text)
        }
    }
}

private struct ProviderLabel: View {
    let id: String
    let name: String

    var body: some View {
        HStack(spacing: 7) {
            ProviderIcon(id: id, size: 20)
            Text(name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }
}

private struct WaitingRow: View {
    let agents: [AgentSpec]

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.mini)
            Text("Waiting on")
            ForEach(agents) { agent in
                ProviderLabel(id: agent.id, name: agent.name).opacity(0.75)
            }
        }
        .font(.system(size: 12.5))
        .foregroundStyle(.white.opacity(0.4))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
    }
}

private struct Chip: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11))
                Text(title)
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.82))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(.white.opacity(hovering ? 0.14 : 0.08), in: .capsule)
        }
        .buttonStyle(.pressable)
        .onHover { hovering = $0 }
    }
}
