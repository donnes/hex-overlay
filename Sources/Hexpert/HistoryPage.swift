import HexpertCore
import SwiftUI

struct HistoryPage: View {
    let agents: [AgentSpec]
    @State private var meetings: [MeetingHistory]?

    var body: some View {
        NavigationStack {
            if let meetings, meetings.isEmpty {
                ContentUnavailableView("No Calls Yet", systemImage: "clock")
            } else {
                Form {
                    ForEach(meetings ?? []) { meeting in
                        NavigationLink {
                            MeetingPage(meeting: meeting, agents: agents)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(meeting.title)
                                Text(summary(meeting)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .task { meetings = await HistoryLog(folder: ConfigFile.history).meetings() }
    }

    private func summary(_ meeting: MeetingHistory) -> String {
        let count = meeting.requests.count
        let date = meeting.startedAt.formatted(date: .abbreviated, time: .shortened)
        return "\(date) · \(count == 1 ? "1 question" : "\(count) questions")"
    }
}

private struct MeetingPage: View {
    let meeting: MeetingHistory
    let agents: [AgentSpec]

    var body: some View {
        Form {
            if meeting.requests.isEmpty {
                Text("No questions").foregroundStyle(.secondary)
            }
            ForEach(meeting.requests) { entry in
                Section {
                    let attempts = entry.attempts.filter { $0.outcome != .abstained }
                    if attempts.isEmpty {
                        Text("Nothing to suggest").foregroundStyle(.secondary)
                    }
                    ForEach(Array(attempts.enumerated()), id: \.offset) { _, attempt in
                        AttemptRow(attempt: attempt, name: agents.first { $0.id == attempt.agent }?.name ?? attempt.agent)
                    }
                } header: {
                    header(entry)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(meeting.title)
    }

    private func header(_ entry: MeetingHistory.Entry) -> some View {
        let (title, detail) = entry.request.heading
        return HStack(alignment: .firstTextBaseline) {
            Text("\(Text(title).fontWeight(.semibold))\(detail.map { " · \($0)" } ?? "")")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(entry.at.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

private struct AttemptRow: View {
    let attempt: HistoryEvent.Attempt
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                ProviderIcon(id: attempt.agent, size: 18)
                Text(name).fontWeight(.semibold)
                Spacer()
                Text(status).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            content
        }
        .padding(.vertical, 4)
    }

    private var status: String {
        if attempt.outcome == .stopped { return "Stopped" }
        let seconds = attempt.firstWordsSeconds ?? attempt.seconds
        return Duration.milliseconds(Int(seconds * 1000))
            .formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
    }

    @ViewBuilder private var content: some View {
        let suggestion = Suggestion(attempt.text)
        if attempt.outcome == .failed {
            Text(attempt.error ?? "Failed").foregroundStyle(.red)
        } else if !suggestion.say.isEmpty {
            MarkdownText(markdown: suggestion.say)
            if let note = suggestion.note {
                Label(note, systemImage: "lightbulb").foregroundStyle(.secondary)
            }
        }
    }
}
