import Foundation
import Testing

@testable import HexOverlayCore

struct TranscriptTests {
    let header = #"{"covered_ms":{"system":2499280,"microphone":2499280}}"#
    let first = #"{"source":"system","start_ms":69260,"end_ms":70200,"text":"Tudo bem?"}"#
    let second = #"{"source":"microphone","start_ms":72240,"end_ms":78520,"text":"Sem problema."}"#

    @Test func `a rewrite reports only new and changed lines`() {
        var transcript = RollingTranscript()
        #expect(transcript.update(with: [header, first].joined(separator: "\n")).map(\.text) == ["Tudo bem?"])
        #expect(transcript.update(with: [header, first].joined(separator: "\n")).isEmpty)

        let revised = first.replacing("Tudo bem?", with: "Tudo bem, Donald?")
        let changes = transcript.update(with: [header, revised, second].joined(separator: "\n"))
        #expect(changes.map(\.text) == ["Tudo bem, Donald?", "Sem problema."])
        #expect(transcript.lines.count == 2)
    }

    @Test func `cleaning drops the recognizer's back-to-back repeats`() {
        var transcript = RollingTranscript()
        let noise = (0..<4).map { #"{"source":"microphone","start_ms":\#(81100 + $0 * 1000),"end_ms":\#(82000 + $0 * 1000),"text":"I'm so pretty soft."}"# }
        let them = #"{"source":"system","start_ms":82300,"end_ms":84400,"text":"Então, podendo criar regras"}"#
        _ = transcript.update(with: (noise + [them]).joined(separator: "\n"))
        #expect(transcript.cleaned.map(\.text) == ["I'm so pretty soft.", "Então, podendo criar regras"])
    }
}

struct QuestionDetectorTests {
    // Lines Hex wrote while replaying a real interview, and synthetic ones from the first latency test.
    @Test(arguments: [
        "Okay, that makes a lot of sense. And in terms of salary expectations, do you have like a specific number or range in mind that would be ideal for you?",
        "Você já trabalhou com contas a receber antes? Como foi essa experiência?",
        "especially making the language models behave well in Arabic. So given all of that, how would you approach building a feature?",
        "Hi, thanks for joining today. Can you tell me a bit about your background?",
        "Beleza. E quando você poderia começar?",
    ])
    func `questions for the user are detected`(text: String) {
        #expect(QuestionDetector.analyze(text) != nil)
    }

    @Test(arguments: [
        "Mm-hmm.",
        "Absolutely. Absolutely.",
        "Let me explain how our process works.",
        "e o nosso foco, lógico, é em pagamentos, né?",
        "Can everyone hear me?",
        "Ele trabalhou com empresas de investimento nos Estados Unidos",
    ])
    func `statements, backchannels and audio checks are not questions`(text: String) {
        #expect(QuestionDetector.analyze(text) == nil)
    }

    @Test func `the user's name makes a statement a request`() {
        #expect(QuestionDetector.analyze("Donald, walk us through the payments flow.", myNames: ["Donald"]) != nil)
    }
}

struct QuestionTriggerTests {
    func line(_ source: TranscriptLine.Source, _ second: Int, _ text: String) -> TranscriptLine {
        TranscriptLine(source: source, startMs: second * 1000, endMs: second * 1000 + 2000, text: text)
    }

    @Test func `a question fires once, even when later lines repeat it`() {
        var trigger = QuestionTrigger(myNames: [])
        let start = Date(timeIntervalSince1970: 0)
        let ask = line(.system, 93, "And in terms of salary expectations, do you have a specific range in mind?")
        #expect(trigger.evaluate(transcript: [ask], newLines: [ask], now: start) != nil)

        let again = line(.system, 120, "So in terms of salary expectations, do you have a specific range in mind?")
        #expect(trigger.evaluate(transcript: [ask, again], newLines: [again], now: start.addingTimeInterval(30)) == nil)
    }

    @Test func `only new lines from the other side can fire`() {
        var trigger = QuestionTrigger(myNames: [])
        let ask = line(.system, 10, "Can you tell me about your background?")
        let mine = line(.microphone, 14, "Sure.")
        #expect(trigger.evaluate(transcript: [ask, mine], newLines: [mine], now: .now) == nil)
    }

    @Test func `a question asked right after another one fires on its own`() {
        var trigger = QuestionTrigger(myNames: ["Donald"])
        let asked = Date.now
        let earlier = line(.system, 53, "Next one. If a screen in a mobile app feels slow, where would you start to make it faster?")
        #expect(trigger.evaluate(transcript: [earlier], newLines: [earlier], now: asked) != nil)
        let next = line(.system, 87, "How do you decide when a feature is ready to ship?")
        let fired = trigger.evaluate(transcript: [earlier, next], newLines: [next], now: asked.addingTimeInterval(34))
        #expect(fired?.question == "How do you decide when a feature is ready to ship?")
    }

    @Test func `the window joins the fragments Hex splits a question into`() {
        let lines = [
            line(.system, 59, "especially making the language models behave well in Arabic. So given all of that, how would you"),
            line(.microphone, 60, "Yeah."),
            line(.system, 64, "approach building a feature?"),
        ]
        #expect(QuestionTrigger.recentWindow(lines).hasSuffix("how would you approach building a feature?"))
    }
}

struct HexTests {
    @Test func `only an in-progress meeting counts as recording`() throws {
        let recording = #"{"meetings":[{"id":"1795901338730-39547","in_progress":true,"status":"recording","timestamp_ms":1795901338730,"title":"Standup"}],"version":1}"#
        let finished = #"{"meetings":[{"id":"1795784406059-39547","in_progress":false,"status":"complete","title":"Interview"}],"version":1}"#
        #expect(try Hex.recordingMeeting(fromListJSON: Data(recording.utf8)) == HexMeeting(id: "1795901338730-39547", title: "Standup", startedAt: Date(timeIntervalSince1970: 1_795_901_338.730)))
        #expect(try Hex.recordingMeeting(fromListJSON: Data(finished.utf8)) == nil)
    }

    @Test func `meeting settings count as set only when Hex reports every one`() throws {
        func reply(stopWhenCallEnds: Bool) -> Data {
            Data(#"""
                {"settings":[
                {"key":"meetings.enabled","value":true,"kind":"bool"},
                {"key":"meetings.stop_when_call_ends","value":\#(stopWhenCallEnds),"kind":"bool"},
                {"key":"meetings.default_policy","value":"ask","kind":"choice"},
                {"key":"meetings.calendar.remind","value":true,"kind":"bool"},
                {"key":"meetings.calendar.lead_minutes","value":"1","kind":"choice","choices":["0","1","2","5"]}
                ],"status":"settings","version":4}
                """#.utf8)
        }
        #expect(try Hex.hasMeetingSettings(fromGetJSON: reply(stopWhenCallEnds: true)))
        #expect(try !Hex.hasMeetingSettings(fromGetJSON: reply(stopWhenCallEnds: false)))
    }
}

struct PermissionPolicyTests {
    let options: JSONValue = [
        ["optionId": "allow", "kind": "allow_once", "name": "Allow"],
        ["optionId": "reject", "kind": "reject_once", "name": "Reject"],
    ]

    @Test func `hex meeting tools are allowed and everything else is refused`() {
        let hexCall: JSONValue = ["toolCall": ["title": "mcp__hex__search_transcripts", "kind": "other"], "options": options]
        let shellCall: JSONValue = ["toolCall": ["title": "rm -rf build", "kind": "execute"], "options": options]
        #expect(PermissionPolicy.response(to: hexCall)["outcome"]?["optionId"] == "allow")
        #expect(PermissionPolicy.response(to: shellCall)["outcome"]?["optionId"] == "reject")
    }
}

struct SuggestionTests {
    @Test func `the note line is split from the words to say`() {
        let reply = Suggestion("I'm targeting around 120 thousand a year.\nWhat range do you have approved?\nNote: 120k is the target in your notes.")
        #expect(reply.say == "I'm targeting around 120 thousand a year.\nWhat range do you have approved?")
        #expect(reply.note == "120k is the target in your notes.")
        #expect(Suggestion("Sure, happy to.").note == nil)
    }
}

struct SessionOptionTests {
    @Test func `select options are read, including grouped choices`() throws {
        let result = try JSONValue.decode(Data(#"""
            {"sessionId":"s","configOptions":[
              {"id":"model","name":"Model","category":"model","type":"select","currentValue":"default",
               "options":[{"value":"default","name":"Default"},{"value":"haiku","name":"Haiku 5.5"}]},
              {"id":"effort","name":"Effort","category":"thought_level","type":"select","currentValue":"low",
               "options":[{"group":"g","name":"Levels","options":[{"value":"low","name":"Low"},{"value":"high","name":"High"}]}]},
              {"id":"flag","name":"Flag","type":"boolean","currentValue":true}
            ]}
            """#.utf8))
        let options = SessionOption.list(from: result)
        #expect(options.map(\.id) == ["model", "effort"])
        #expect(options[0].choices.map(\.value) == ["default", "haiku"])
        #expect(options[1].choices.map(\.name) == ["Low", "High"])
    }
}

struct OverlayConfigTests {
    @Test func `a config file from an older version keeps its settings and fills in new ones`() throws {
        let old = #"{"name":"Donald","about":"","hexPath":"/hex","agents":[{"id":"agy","name":"Antigravity","command":"agy","args":["acp"],"enabled":true,"options":{}}]}"#
        let config = try JSONDecoder().decode(OverlayConfig.self, from: Data(old.utf8))
        #expect(config.agents.map(\.id) == ["agy"])
        #expect(config.position == .topCenter)
        #expect(config.autoSuggest)
    }
}

struct InstructionTests {
    @Test func `the chosen preset and the user's own instructions reach the providers in that order`() throws {
        var config = OverlayConfig.defaults(name: "Donald")
        config.preset = InstructionPreset.engineeringInterview.id
        config.instructions = "Never mention my current employer's customers."
        let primer = Prompts.primer(
            name: config.name, about: "", knowledge: [], facts: "", instructions: config.allInstructions, searchMeetings: false)
        let preset = try #require(primer.range(of: "## Answer shape"))
        let own = try #require(primer.range(of: "Never mention my current employer's customers."))
        #expect(preset.lowerBound < own.lowerBound)
        #expect(OverlayConfig.defaults(name: "Donald").allInstructions.isEmpty)
    }

    @Test func `instructions switched mid-meeting go out with the next request`() {
        let preset = InstructionPreset.engineeringInterview.instructions
        let switched = Prompts.ask(name: "Donald", newLines: [], request: .suggest, instructions: preset)
        let cleared = Prompts.ask(name: "Donald", newLines: [], request: .suggest, instructions: "")
        let unchanged = Prompts.ask(name: "Donald", newLines: [], request: .suggest)
        #expect(switched.contains(preset))
        #expect(cleared.contains("no longer apply"))
        #expect(!unchanged.contains("Instructions for this call"))
    }
}

struct MarkdownTests {
    @Test func `a reply splits into paragraphs, headings, lists and code`() {
        let reply = """
            I'd start by **measuring** before changing anything.
            Then I'd fix the biggest cost.

            ## Beats
            - Profile a *release* build
            * Check the JS thread
            1. Cut re-renders
            ```
            let x = 1
            ```
            """
        #expect(MarkdownBlock.parse(reply) == [
            .paragraph("I'd start by **measuring** before changing anything. Then I'd fix the biggest cost."),
            .heading("Beats"),
            .bullet("Profile a *release* build"),
            .bullet("Check the JS thread"),
            .numbered("1", "Cut re-renders"),
            .code("let x = 1"),
        ])
    }
}
