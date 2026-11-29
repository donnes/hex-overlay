import Foundation

/// Answers an agent's `session/request_permission`. The overlay lets agents read past meetings through Hex's
/// read-only MCP tools and refuses everything else: a copilot has no reason to edit files or run commands.
public enum PermissionPolicy {
    static let hexTools = ["list_meetings", "search_transcripts", "get_transcript", "get_meeting_notes", "get_chapters"]

    public static func response(to params: JSONValue) -> JSONValue {
        let description = (try? params["toolCall"]?.encoded()).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let allowed = hexTools.contains { description.contains($0) }
        let wanted = allowed ? ["allow_once", "allow_always"] : ["reject_once", "reject_always"]
        let options = params["options"]?.arrayValue ?? []
        let choice = wanted.lazy.compactMap { kind in options.first { $0["kind"]?.stringValue == kind } }.first
        guard let optionID = choice?["optionId"] else { return ["outcome": ["outcome": "cancelled"]] }
        return ["outcome": ["outcome": "selected", "optionId": optionID]]
    }
}
