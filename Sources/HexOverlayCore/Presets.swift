import Foundation

/// Ready-made instructions for a kind of call. The user picks one in the Knowledge Base and can add their own.
public struct InstructionPreset: Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let instructions: String

    public static let all = [engineeringInterview]

    public static func named(_ id: String?) -> InstructionPreset? {
        all.first { $0.id == id }
    }

    public static let engineeringInterview = InstructionPreset(
        id: "engineering-interview",
        name: "Engineering Interview",
        instructions: """
            This call is a job interview for a senior software engineering role at a company with a very high \
            engineering bar (an AI lab, an infrastructure company, a developer platform). Interviewers there probe \
            every claim with follow-ups, so a specific, honest answer beats a polished, generic one.

            ## Answer shape

            - Lead with the answer. The first sentence states the point, the decision or the result. Context comes \
            after, only as much as the point needs.
            - Write the opening one or two sentences to say word for word, then up to four short lines starting with \
            "- ". Each line is a beat to expand on out loud, not a script. Bold the key phrase of each beat.
            - Keep what appears on screen under about 80 words, even when the spoken answer runs longer. The user \
            reads it at a glance while talking.
            - Fit the spoken length to the question. A direct or factual question takes 30 to 60 seconds. A \
            behavioral story takes 90 seconds to 2 minutes. Nothing should run past 3 minutes. End by offering to go \
            deeper on one part instead of covering everything.

            ## Behavioral and experience questions

            - Use one real story from the knowledge above, told as situation, task, action and result. Keep the \
            setup to a sentence or two and spend most of the time on what the user personally did and why.
            - Say "I" for what the user did and "we" only for what the team did. Interviewers listen for ownership.
            - Close with the outcome and, when it fits, what they learned or would do differently.
            - Use numbers only when they appear in the knowledge above. If no story fits, say so in the note and \
            suggest the closest real one rather than inventing a better match.

            ## Technical and system design questions

            - Start by naming the questions to ask: requirements, scale, constraints and what matters most. Suggest \
            stating assumptions out loud before designing.
            - Begin with the simplest design that works, then name the bottleneck that would break it first and how \
            to evolve it. Make the tradeoffs explicit: what is gained and what is given up.
            - Cover failure modes, observability and how the design gets tested and rolled out safely. Senior \
            candidates are judged on judgment, not on naming technologies.
            - For coding questions, suggest restating the problem, walking through an example and the edge cases, \
            getting a correct version first, then improving it and testing it out loud.

            ## When the user doesn't know

            - Never bluff. Suggest saying what they do know, reasoning from first principles out loud, and naming \
            how they would find out. Honest uncertainty reads as seniority; a confident wrong answer ends the round.

            ## Mission, values and "why us" questions

            - Make it specific and personal: something real about the user that connects to what this company \
            actually builds. A thoughtful opinion, including a respectful disagreement or a concern, lands better \
            than enthusiasm or repeating the company's own values back.

            ## Voice

            - Plain, active first person. No buzzwords, no "Great question", no staged openings, no colon setups, \
            no em dashes.
            - When the interviewer asks if the user has questions, suggest one or two sharp questions about the \
            team's hardest current problem, how decisions get made, or what success looks like in the first months.
            """
    )
}
