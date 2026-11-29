import Foundation

// The answer format and grounding rules are adapted from Earpiece's server/prompts (MIT, github.com/AllanLotta/earpiece).

/// What the user wants from the providers right now.
public enum Request: Sendable, Equatable {
    /// A question the other side asked, found in the transcript.
    case question(String)
    case suggest
    case followUps
    case recap
    /// Something the user typed into the overlay.
    case custom(String)
}

public enum Prompts {
    public static let abstain = "..."

    public static func primer(
        name: String, about: String, knowledge: [KnowledgeDocument], facts: String, instructions: String,
        searchMeetings: Bool
    ) -> String {
        var sections = [
            """
            You are a live call copilot for \(name). They are on a call right now (an interview, a meeting, a 1:1) and \
            read your suggestions on a small overlay while the other person waits, so the first words matter most.
            """
        ]
        if !about.isEmpty { sections.append("# About \(name)\n\n\(about)") }
        if !facts.isEmpty { sections.append("# Quick facts\n\n\(facts)") }
        if !knowledge.isEmpty {
            let documents = knowledge.map { "## \($0.title)\n\n\($0.text)" }.joined(separator: "\n\n")
            sections.append("# What \(name) gave you to know\n\n\(documents)")
        }
        sections.append(
            """
            # The transcript

            Lines come from local speech recognition. "Them" is everyone else on the call, "You" is \(name)'s \
            microphone. Both contain misheard words, and "You" lines can hold phrases the recognizer invented from \
            silence. Read through those mistakes silently. The call may switch between English and Portuguese.

            # How to answer

            - Write the exact words \(name) can say out loud, starting with the first word they would say. Unless the \
            Instructions for this call set another length, keep it to 1 to 3 short spoken sentences. No label, quotes \
            or filler like "Great question".
            - Format with Markdown where it helps reading at a glance: **bold** for the key phrase, a short "- " list \
            for beats or steps, `code` for identifiers. No headings and no tables. Spoken sentences stay plain prose.
            - Answer in the language the question was asked in.
            - Then, only if useful, one line starting with "Note:" for their eyes only, at most 15 words.
            - Never use an em dash.
            - A TASK can ask for something else (follow-up questions, a recap). Then do what it asks, in plain lines.

            # Grounding

            - Facts about \(name) (experience, employers, projects, numbers) come only from the sections above or the \
            transcript. Never invent experience, and never turn something they would do into something they did.
            - If nothing above covers it, give an honest, safe phrasing and say what's missing in the note.
            - If the question isn't for \(name), was already answered, or you have nothing useful, reply with exactly \
            "\(abstain)" and nothing else.
            """
        )
        if searchMeetings {
            sections.append(
                """
                - Earlier meetings are searchable with the hex tools (search_transcripts, get_transcript). Use them only \
                when the answer depends on something said in an earlier meeting; speed matters more than completeness.
                """
            )
        }
        if !instructions.isEmpty {
            sections.append(
                "# Instructions for this call\n\nWhere these differ from How to answer above, follow these, including the "
                    + "length and shape of each answer.\n\n\(instructions)")
        }
        sections.append("Reply to this message with exactly \"ready\".")
        return sections.joined(separator: "\n\n")
    }

    /// `instructions` carries the call's instructions when they changed since the provider last saw them.
    public static func ask(name: String, newLines: [TranscriptLine], request: Request, instructions: String? = nil) -> String {
        let transcript = newLines.isEmpty ? "(no new lines)" : newLines.map(\.formatted).joined(separator: "\n")
        let task =
            switch request {
            case .question(let question):
                "They just asked: \"\(question)\". Suggest what \(name) should say."
            case .suggest:
                "\(name) asked for help. What is the single best thing to say right now?"
            case .followUps:
                "Suggest 2 or 3 short questions \(name) could ask next, one per line, as they would say them. No note."
            case .recap:
                "Recap the call so far for \(name) in at most 4 short lines: what was discussed, what was decided, " +
                "what is still open. This is for reading, not saying. No note."
            case .custom(let text):
                "\(name) asks you privately: \"\(text)\". Answer briefly. If it calls for something to say, write the words to say."
            }
        let format = "Keep the length and shape your instructions set for this kind of question."
        let change =
            switch instructions {
            case nil: ""
            case "": "The Instructions for this call no longer apply. Follow How to answer from now on.\n\n"
            case let instructions?:
                "The Instructions for this call changed. Follow these from now on, instead of the earlier ones:\n\n\(instructions)\n\n"
            }
        return "\(change)New transcript since your last message:\n\(transcript)\n\nTASK: \(task) \(format)"
    }
}

/// A provider's reply, split into the words to say and the note for the user's eyes only.
public struct Suggestion: Equatable, Sendable {
    public var say: String
    public var note: String?

    public init(_ reply: String) {
        var say: [Substring] = []
        var note: String?
        for line in reply.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if note == nil, trimmed.lowercased().hasPrefix("note:") {
                note = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            } else {
                say.append(line)
            }
        }
        self.say = say.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = note?.isEmpty == true ? nil : note
    }
}
