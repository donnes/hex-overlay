import AppKit
import HexpertCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, providers, presets, knowledge, history, shortcuts

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .providers: "Providers"
        case .presets: "Presets"
        case .knowledge: "Knowledge Base"
        case .history: "History"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .providers: "sparkles"
        case .presets: "text.book.closed.fill"
        case .knowledge: "book.fill"
        case .history: "clock.fill"
        case .shortcuts: "command"
        }
    }

    var color: Color {
        switch self {
        case .general: Color(white: 0.56)
        case .providers: Color(red: 0.37, green: 0.36, blue: 0.9)
        case .presets: Color(red: 0.75, green: 0.35, blue: 0.95)
        case .knowledge: .orange
        case .history: .blue
        case .shortcuts: Color(white: 0.39)
        }
    }

    var keywords: String {
        switch self {
        case .general: "name about hex screen sharing spaces suggest automatically"
        case .providers: "claude codex grok gemini antigravity copilot cursor model effort command test agent"
        case .presets: (["instructions"] + InstructionPreset.all.map(\.name)).joined(separator: " ")
        case .knowledge: "memories files folders facts context earlier meetings resume notes"
        case .history: "meetings calls questions answers past previous transcript"
        case .shortcuts: "keyboard hotkey"
        }
    }
}

struct SettingsView: View {
    let coordinator: Coordinator
    let showTitle: (String) -> Void
    @State private var page: SettingsPage? = .general
    @State private var search = ""

    var body: some View {
        NavigationSplitView {
            List(pages, selection: $page) { row($0) }
            .searchable(text: $search, placement: .sidebar, prompt: "Search Settings")
            .navigationSplitViewColumnWidth(220)
            .onChange(of: search) {
                if let first = pages.first, page.map(pages.contains) != true { page = first }
            }
        } detail: {
            let page = page ?? .general
            Group {
                switch page {
                case .general: GeneralPage(coordinator: coordinator)
                case .providers: ProvidersPage(coordinator: coordinator)
                case .presets: PresetsPage(coordinator: coordinator)
                case .knowledge: KnowledgePage(coordinator: coordinator)
                case .history: HistoryPage(agents: coordinator.config.agents)
                case .shortcuts: ShortcutsPage()
                }
            }
            .formStyle(.grouped)
        }
        .onChange(of: page, initial: true) { showTitle((page ?? .general).title) }
    }

    private var pages: [SettingsPage] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return SettingsPage.allCases }
        return SettingsPage.allCases.filter { "\($0.title) \($0.keywords)".lowercased().contains(query) }
    }

    private func row(_ page: SettingsPage) -> some View {
        Label { Text(page.title) } icon: { SettingsTile(symbol: page.symbol, color: page.color) }
            .tag(page)
    }
}

/// The name of a setting, dimmed so the values beside it stand out.
private struct RowLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(Color.primary.opacity(0.7))
    }
}

struct SettingsTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white)
            }
    }
}

extension Coordinator {
    func binding<Value>(_ keyPath: WritableKeyPath<OverlayConfig, Value>) -> Binding<Value> {
        Binding(get: { self.config[keyPath: keyPath] }, set: { value in self.update { $0[keyPath: keyPath] = value } })
    }
}

// MARK: - General

private struct GeneralPage: View {
    let coordinator: Coordinator

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsTile(symbol: "waveform", color: Color(red: 0.37, green: 0.36, blue: 0.9), size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hex").fontWeight(.semibold)
                        Text(hexDetail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if hexInstalled {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Label("Not Found", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }
            Section("Profile") {
                TextField(text: coordinator.binding(\.name)) { RowLabel("Name") }
                VStack(alignment: .leading, spacing: 8) {
                    RowLabel("About You")
                    TextEditor(text: coordinator.binding(\.about))
                        .font(.body)
                        .frame(minHeight: 72)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                }
            }
            Section("Suggestions") {
                Toggle(isOn: coordinator.binding(\.autoSuggest)) { RowLabel("Suggest when someone asks you a question") }
            }
            Section("Overlay") {
                Picker(selection: coordinator.binding(\.position)) {
                    ForEach(OverlayPosition.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    RowLabel("Position")
                }
                Toggle(isOn: coordinator.binding(\.hideFromSharing)) { RowLabel("Hide from screen sharing") }
                Toggle(isOn: coordinator.binding(\.allSpaces)) { RowLabel("Show on every Space and over full-screen apps") }
            }
        }
    }

    private var hexInstalled: Bool { FileManager.default.isExecutableFile(atPath: coordinator.config.hexPath) }

    private var hexDetail: String {
        guard hexInstalled else { return coordinator.config.hexPath }
        return coordinator.meeting.map { "Recording · \($0.title)" } ?? "Waiting for a meeting"
    }
}

extension OverlayPosition {
    var title: String {
        switch self {
        case .topLeft: "Top Left"
        case .topCenter: "Top Center"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomCenter: "Bottom Center"
        case .bottomRight: "Bottom Right"
        }
    }
}

// MARK: - Providers

private struct ProvidersPage: View {
    let coordinator: Coordinator
    @State private var selected: String?
    @State private var addingCustom = false

    var body: some View {
        Form {
            Section {
                ForEach(coordinator.config.agents) { agent in
                    ProviderRow(coordinator: coordinator, agent: agent, expanded: selected == agent.id) {
                        withAnimation(.snappy(duration: 0.2)) { selected = selected == agent.id ? nil : agent.id }
                    }
                }
            } header: {
                HStack {
                    Text("Ask these providers")
                    Spacer()
                    addMenu
                }
            }
        }
        .sheet(isPresented: $addingCustom) {
            CustomProviderSheet { spec in
                coordinator.update { $0.agents.append(spec) }
                selected = spec.id
            }
        }
    }

    private var addMenu: some View {
        Menu {
            ForEach(AgentSpec.presets.filter { preset in !coordinator.config.agents.contains { $0.id == preset.id } }) { preset in
                Button {
                    coordinator.update { $0.agents.append(preset) }
                    selected = preset.id
                } label: {
                    Label { Text(preset.name) } icon: { Image(nsImage: ProviderIcon.menuImage(preset.id)) }
                }
            }
            Divider()
            Button("Custom Command…", systemImage: "terminal") { addingCustom = true }
        } label: {
            Label("Add Provider", systemImage: "plus")
        }
        .fixedSize()
    }
}

private struct ProviderRow: View {
    let coordinator: Coordinator
    let agent: AgentSpec
    let expanded: Bool
    let select: () -> Void
    @State private var command = ""
    @FocusState private var editingCommand: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ProviderIcon(id: agent.id, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.name).fontWeight(.semibold)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                state
                Toggle("Ask \(agent.name)", isOn: Binding(
                    get: { agent.enabled }, set: { on in coordinator.updateAgent(agent.id) { $0.enabled = on } }))
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .contentShape(.rect)
            .onTapGesture(perform: select)
            if expanded { detail }
        }
        .padding(.vertical, 2)
    }

    private var options: [SessionOption]? {
        coordinator.agentOptions[agent.id]?.filter { $0.category == "model" || $0.category == "thought_level" }
    }

    private func value(of option: SessionOption) -> String { agent.options[option.id] ?? option.currentValue }

    private var subtitle: String? {
        guard agent.enabled else { return "Off" }
        let names = (options ?? []).compactMap { option in option.choices.first { $0.value == value(of: option) }?.name }
        return names.isEmpty ? nil : names.joined(separator: " · ")
    }

    @ViewBuilder private var state: some View {
        switch coordinator.agentStates[agent.id] ?? .off {
        case .off: EmptyView()
        case .starting: Text("Starting").font(.caption).foregroundStyle(.secondary)
        case .ready: Label("Ready", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .failed(let message):
            Label("Failed", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red).help(message)
        }
    }

    private var detail: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 10) {
            if let options {
                ForEach(options) { option in
                    GridRow {
                        RowLabel(option.name)
                        Picker(option.name, selection: Binding(
                            get: { value(of: option) },
                            set: { new in coordinator.updateAgent(agent.id) { $0.options[option.id] = new } }
                        )) {
                            ForEach(option.choices, id: \.value) { Text($0.name).tag($0.value) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            } else if let message = coordinator.optionErrors[agent.id], !coordinator.loadingOptions.contains(agent.id) {
                GridRow {
                    RowLabel("Model")
                    Text(message).font(.caption).foregroundStyle(.red).lineLimit(3)
                }
            } else {
                GridRow {
                    RowLabel("Model")
                    ProgressView().controlSize(.small)
                }
            }
            GridRow {
                RowLabel("Command")
                TextField("Command", text: $command)
                    .labelsHidden()
                    .font(.system(.body, design: .monospaced))
                    .focused($editingCommand)
                    .onSubmit(saveCommand)
                    .onChange(of: editingCommand) { if !editingCommand { saveCommand() } }
            }
            GridRow {
                RowLabel("Connection")
                HStack(spacing: 10) {
                    Button("Test", systemImage: "bolt.fill") { coordinator.test(agent.id) }
                        .disabled(coordinator.probes[agent.id] == .running)
                    switch coordinator.probes[agent.id] {
                    case .running: ProgressView().controlSize(.small)
                    case .answered(let latency):
                        Label(
                            "Answered in \(latency.formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1))))",
                            systemImage: "checkmark"
                        )
                        .foregroundStyle(.green)
                    case .failed(let message): Text(message).font(.caption).foregroundStyle(.red).lineLimit(3)
                    case nil: EmptyView()
                    }
                    Spacer()
                    Button("Remove Provider", role: .destructive) {
                        coordinator.update { $0.agents.removeAll { $0.id == agent.id } }
                    }
                }
            }
        }
        .padding(.leading, 40)
        .onAppear {
            command = agent.commandLine
            if coordinator.agentOptions[agent.id] == nil { coordinator.loadOptions(agent.id) }
        }
    }

    private func saveCommand() {
        guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { return command = agent.commandLine }
        coordinator.updateAgent(agent.id) { $0.commandLine = command }
    }
}

private struct CustomProviderSheet: View {
    let add: (AgentSpec) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var command = ""

    var body: some View {
        Form {
            Section("Custom Provider") {
                TextField("Name", text: $name)
                TextField("ACP Command", text: $command, prompt: Text("my-agent --acp"))
                    .font(.system(.body, design: .monospaced))
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add Provider") {
                    var spec = AgentSpec(id: "custom-\(UUID().uuidString.prefix(8).lowercased())", name: name, command: "", enabled: true)
                    spec.commandLine = command
                    add(spec)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

// MARK: - Presets

private struct PresetsPage: View {
    let coordinator: Coordinator
    @State private var showPreset = false

    var body: some View {
        Form {
            Section {
                PresetRow(
                    name: "No Preset", summary: "Only your own instructions", symbol: "nosign", color: Color(white: 0.56),
                    selected: coordinator.config.preset == nil
                ) { coordinator.update { $0.preset = nil } }
                ForEach(InstructionPreset.all) { preset in
                    PresetRow(
                        name: preset.name, summary: preset.summary, symbol: preset.symbol, color: color(preset),
                        selected: coordinator.config.preset == preset.id
                    ) { coordinator.update { $0.preset = preset.id } }
                }
            }
            Section("Instructions") {
                if let preset = InstructionPreset.named(coordinator.config.preset) {
                    DisclosureGroup(isExpanded: $showPreset) {
                        PresetText(markdown: preset.instructions).padding(.top, 6)
                    } label: {
                        RowLabel("\(preset.name) Instructions")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                            .onTapGesture { withAnimation { showPreset.toggle() } }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    RowLabel("Your Instructions")
                    TextEditor(text: coordinator.binding(\.instructions))
                        .font(.body)
                        .frame(minHeight: 72)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                }
            }
        }
        .onChange(of: coordinator.config.preset) { showPreset = false }
    }

    private func color(_ preset: InstructionPreset) -> Color {
        let index = InstructionPreset.all.firstIndex(of: preset) ?? 0
        return KnowledgePage.palette[index % KnowledgePage.palette.count]
    }
}

private struct PresetRow: View {
    let name: String
    let summary: String
    let symbol: String
    let color: Color
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                SettingsTile(symbol: symbol, color: color, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).fontWeight(.semibold)
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Knowledge Base

private struct KnowledgePage: View {
    let coordinator: Coordinator
    @State private var dropping = false

    static let budget = 120_000
    static let palette: [Color] = [
        Color(red: 0.75, green: 0.35, blue: 0.95), Color(red: 1, green: 0.27, blue: 0.23), Color(red: 0.04, green: 0.52, blue: 1),
        Color(red: 0.39, green: 0.82, blue: 1), .orange, Color(red: 0.19, green: 0.69, blue: 0.78), .yellow, .pink,
    ]
    static let factsColor = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let instructionsColor = Color(red: 0.37, green: 0.36, blue: 0.9)

    var body: some View {
        Form {
            Section {
                meter
            } footer: {
                if coordinator.meeting != nil {
                    Text("Sources and quick facts reach providers when the next meeting starts.")
                }
            }
            Section {
                ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                    SourceRow(
                        coordinator: coordinator, source: source, color: color(index),
                        documents: coordinator.knowledgeDocuments[source.id])
                }
                dropZone
            } header: {
                HStack {
                    Text("Sources")
                    Spacer()
                    Button("Add Files", systemImage: "doc") { choose(folders: false) }
                    Button("Add Folder", systemImage: "folder") { choose(folders: true) }
                }
            }
            Section("Quick facts") {
                TextEditor(text: coordinator.binding(\.facts))
                    .font(.body)
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
            }
            Section("Earlier meetings") {
                Toggle(isOn: coordinator.binding(\.searchMeetings)) {
                    HStack(spacing: 10) {
                        SettingsTile(symbol: "clock.arrow.circlepath", color: Color(red: 0.37, green: 0.36, blue: 0.9))
                        RowLabel("Let providers search earlier Hex meetings")
                    }
                }
            }
        }
    }

    private var sources: [KnowledgeSource] { coordinator.config.knowledge }

    private func color(_ index: Int) -> Color { Self.palette[index % Self.palette.count] }

    private func tokens(_ source: KnowledgeSource) -> Int {
        (coordinator.knowledgeDocuments[source.id] ?? []).reduce(0) { $0 + $1.tokens }
    }

    private var meter: some View {
        let segments = sources.enumerated().filter { $0.element.enabled }.map { (color($0.offset), tokens($0.element), $0.element) }
        let factsTokens = coordinator.config.facts.count / 4
        let instructionsTokens = coordinator.config.allInstructions.count / 4
        let used = segments.reduce(factsTokens + instructionsTokens) { $0 + $1.1 }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Context loaded into each provider").fontWeight(.semibold)
                Spacer()
                Text("\(used.tokenCount) of \(Self.budget.tokenCount) tokens")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(used > Self.budget ? .orange : .secondary)
            }
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    Self.instructionsColor.frame(width: proxy.size.width * min(1, Double(instructionsTokens) / Double(Self.budget)))
                    ForEach(segments, id: \.2.id) { segment in
                        segment.0.frame(width: proxy.size.width * min(1, Double(segment.1) / Double(Self.budget)))
                    }
                    Self.factsColor.frame(width: proxy.size.width * min(1, Double(factsTokens) / Double(Self.budget)))
                }
            }
            .frame(height: 8)
            .background(.quaternary)
            .clipShape(.capsule)
            FlowLayout(spacing: 14) {
                if instructionsTokens > 0 { legend(Self.instructionsColor, "Instructions") }
                ForEach(segments, id: \.2.id) { segment in legend(segment.0, name(segment.2)) }
                legend(Self.factsColor, "Quick facts")
            }
        }
        .padding(.vertical, 4)
    }

    private func legend(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var dropZone: some View {
        Label("Drop files or folders", systemImage: "plus")
            .foregroundStyle(dropping ? .primary : .secondary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(dropping ? Color.accentColor.opacity(0.08) : .clear, in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(dropping ? Color.accentColor : .secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .dropDestination(for: URL.self) { urls, _ in
                add(urls)
                return true
            } isTargeted: { dropping = $0 }
    }

    private func choose(folders: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !folders
        panel.canChooseDirectories = folders
        panel.allowsMultipleSelection = true
        panel.prompt = folders ? "Add Folder" : "Add Files"
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    private func add(_ urls: [URL]) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        coordinator.update { config in
            for url in urls where url.isFileURL {
                let path = url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
                guard !config.knowledge.contains(where: { $0.path == path }) else { continue }
                config.knowledge.append(KnowledgeSource(path: path))
            }
        }
    }
}

/// A preset's Markdown, with its "## " lines shown as headings.
private struct PresetText: View {
    let markdown: String

    var body: some View {
        Text(styled)
            .font(.callout)
            .lineSpacing(3)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var styled: AttributedString {
        var text = AttributedString()
        for line in markdown.split(separator: "\n") {
            let isHeading = line.hasPrefix("## ")
            if !text.characters.isEmpty { text += AttributedString(isHeading ? "\n\n" : "\n") }
            var part = AttributedString(String(isHeading ? line.dropFirst(3) : line))
            if isHeading { part.font = .callout.weight(.semibold) }
            text += part
        }
        return text
    }
}

private func name(_ source: KnowledgeSource) -> String { (source.path as NSString).lastPathComponent }

private struct SourceRow: View {
    let coordinator: Coordinator
    let source: KnowledgeSource
    let color: Color
    let documents: [KnowledgeDocument]?

    var body: some View {
        Toggle(isOn: Binding(get: { source.enabled }, set: { on in update { $0.enabled = on } })) {
            HStack(spacing: 10) {
                SettingsTile(symbol: isFolder ? "folder.fill" : "doc.text.fill", color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(source)).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Remove Source", role: .destructive) { remove() }
        }
    }

    private var url: URL { URL(fileURLWithPath: (source.path as NSString).expandingTildeInPath) }

    private var isFolder: Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

    private var detail: String {
        guard let documents else { return "Reading…" }
        guard !documents.isEmpty else { return isFolder ? "No readable files" : "Can't read this file" }
        let tokens = documents.reduce(0) { $0 + $1.tokens }.tokenCount + " tokens"
        return isFolder ? "\(source.path) · \(documents.count) files · \(tokens)" : tokens
    }

    private func update(_ change: (inout KnowledgeSource) -> Void) {
        coordinator.update { config in
            guard let index = config.knowledge.firstIndex(where: { $0.id == source.id }) else { return }
            change(&config.knowledge[index])
        }
    }

    private func remove() {
        coordinator.update { $0.knowledge.removeAll { $0.id == source.id } }
    }
}

extension Int {
    fileprivate var tokenCount: String {
        self >= 1000 ? (Double(self) / 1000).formatted(.number.precision(.fractionLength(0...1))) + "k" : "\(self)"
    }
}

/// Lays children out in rows, wrapping to the next row when one is full.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, point) in rows(width: bounds.width, subviews: subviews).origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + 6
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, CGSize(width: widest, height: y + rowHeight))
    }
}

// MARK: - Shortcuts

private struct ShortcutsPage: View {
    var body: some View {
        Form {
            Section {
                shortcut("Suggest Now", ["⌃", "⌥", "Space"])
                shortcut("Show or Hide Overlay", ["⌃", "⌥", "O"])
            }
        }
    }

    private func shortcut(_ title: String, _ keys: [String]) -> some View {
        LabeledContent {
            HStack(spacing: 3) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 12))
                        .frame(minWidth: 22, minHeight: 22)
                        .padding(.horizontal, key.count > 1 ? 6 : 0)
                        .background(.quaternary, in: .rect(cornerRadius: 5))
                }
            }
        } label: {
            RowLabel(title)
        }
    }
}
