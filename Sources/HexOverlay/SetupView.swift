import AppKit
import HexOverlayCore
import SwiftUI

/// Set Up Hex Overlay: installs Hex, turns on its meeting settings, checks the providers and asks for a name.
struct SetupView: View {
    let coordinator: Coordinator
    let finish: () -> Void
    @State private var hexVersion: String?
    @State private var downloading = false
    @State private var meetings = MeetingSettings.off

    private enum MeetingSettings: Equatable {
        case off, applying, on
        case failed(String)
    }

    private static let download = URL(string: "https://anoma.ly/hex/download/macos-arm64-dmg")!
    private static let loginCommands = ["claude": "claude auth login", "codex": "codex login"]

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    Text("Set Up Hex Overlay").font(.title2.weight(.semibold))
                }
            }
            Section {
                hexRow
                meetingsRow
                providersRow
                StepRow(status: coordinator.config.name.isEmpty ? .todo : .done, title: "Your Name") {
                    TextField("Your Name", text: coordinator.binding(\.name)).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 180)
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            Button("Start Using Hex Overlay", action: finish)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!ready)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding([.horizontal, .bottom], 20)
        }
        .task { await watchForHex() }
    }

    private var hexRow: some View {
        StepRow(
            status: hexVersion != nil ? .done : downloading ? .waiting : .todo, title: "Install Hex",
            detail: "Hex records and transcribes the call on this Mac."
        ) {
            if let hexVersion {
                Text("Hex \(hexVersion)").foregroundStyle(.secondary)
            } else if downloading {
                Text("Waiting for Hex…").foregroundStyle(.secondary)
            } else {
                Button("Download Hex") {
                    NSWorkspace.shared.open(Self.download)
                    downloading = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var meetingsRow: some View {
        let status: StepStatus =
            switch meetings {
            case .off: .todo
            case .applying: .waiting
            case .on: .done
            case .failed: .failed
            }
        return StepRow(status: status, title: "Set Up Hex for Meetings") {
            if meetings != .on {
                Button("Turn On") { Task { await turnOnMeetings() } }.disabled(hexVersion == nil || meetings == .applying)
            }
        } below: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Meetings")
                Text("Calendar reminders, 1 minute before")
                Text("Stop recording when the call ends")
                if case .failed(let message) = meetings { Text(message).foregroundStyle(.red) }
            }
            .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var providersRow: some View {
        let agents = coordinator.config.agents.filter(\.enabled)
        let results = agents.map { coordinator.probes[$0.id] }
        let status: StepStatus =
            if results.contains(where: { $0 == .running }) { .waiting }
            else if results.allSatisfy({ if case .answered = $0 { true } else { false } }) { .done }
            else if results.contains(where: { if case .failed = $0 { true } else { false } }) { .failed }
            else { .todo }
        return StepRow(status: status, title: "Sign In to Providers") {
            switch status {
            case .todo: Button("Check") { check(agents) }
            case .failed: Button("Check Again") { check(agents) }
            case .waiting, .done: EmptyView()
            }
        } below: {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(agents) { agent in
                    providerLine(agent)
                }
            }
        }
    }

    private func providerLine(_ agent: AgentSpec) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                ProviderIcon(id: agent.id, size: 16)
                Text(agent.name)
                switch coordinator.probes[agent.id] {
                case .running: Text("Checking…").foregroundStyle(.secondary)
                case .answered: Text("Signed In").foregroundStyle(.secondary)
                case .failed: Text("Not Signed In").foregroundStyle(.orange)
                case nil: EmptyView()
                }
            }
            if case .failed(let message) = coordinator.probes[agent.id] {
                Text(message).foregroundStyle(.secondary).lineLimit(2)
                if let command = Self.loginCommands[agent.id] {
                    Text("Run `\(command)` in Terminal.")
                }
            }
        }
        .font(.callout)
    }

    private var ready: Bool {
        let anyProvider = coordinator.config.agents.contains { agent in
            agent.enabled && { if case .answered = coordinator.probes[agent.id] { true } else { false } }()
        }
        return hexVersion != nil && meetings == .on && anyProvider && !coordinator.config.name.isEmpty
    }

    private func check(_ agents: [AgentSpec]) {
        for agent in agents {
            if case .answered = coordinator.probes[agent.id] { continue }
            coordinator.test(agent.id)
        }
    }

    private var hex: Hex { Hex(executable: coordinator.config.hexPath) }

    /// Checks every second for Hex in Applications, so the row turns done once the download is installed.
    private func watchForHex() async {
        while !Task.isCancelled {
            let version = installedHexVersion()
            if version != hexVersion {
                hexVersion = version
                if version != nil { meetings = (try? await hex.hasMeetingSettings()) == true ? .on : .off }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func installedHexVersion() -> String? {
        let executable = URL(fileURLWithPath: coordinator.config.hexPath)
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "installed"
    }

    private func turnOnMeetings() async {
        meetings = .applying
        do {
            try await hex.applyMeetingSettings()
            meetings = try await hex.hasMeetingSettings() ? .on : .failed("Hex didn't keep these settings.")
        } catch {
            meetings = .failed(error.localizedDescription)
        }
    }
}

private enum StepStatus { case todo, waiting, done, failed }

/// One item on the setup checklist: its status, title and action, with optional details underneath.
private struct StepRow<Action: View, Below: View>: View {
    let status: StepStatus
    let title: String
    var detail: String?
    @ViewBuilder let action: Action
    @ViewBuilder var below: Below

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            mark.frame(width: 18)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).fontWeight(.medium)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
                below
            }
            Spacer(minLength: 12)
            action
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var mark: some View {
        switch status {
        case .todo: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .waiting: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        }
    }
}

extension StepRow where Below == EmptyView {
    init(status: StepStatus, title: String, detail: String? = nil, @ViewBuilder action: () -> Action) {
        self.init(status: status, title: title, detail: detail, action: action, below: { EmptyView() })
    }
}
