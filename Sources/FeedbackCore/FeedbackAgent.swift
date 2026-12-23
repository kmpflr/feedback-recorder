import Foundation

/// The coding agent that receives a session. Recording itself does not depend on either agent.
public enum FeedbackAgent: String, CaseIterable, Sendable {
    case claudeCode = "claude-code"
    case codex

    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }

    public func invocation(of skill: SessionSkill) -> String {
        switch self {
        case .claudeCode: "/\(skill.rawValue)"
        case .codex: "$\(skill.rawValue)"
        }
    }
}

/// What the agent is asked to make of a session. Each is an installed skill.
public enum SessionSkill: String, CaseIterable, Sendable {
    case feedback
    case meetingNotes = "meeting-notes"

    /// As it appears in a sentence: "Copy feedback command".
    public var displayName: String {
        switch self {
        case .feedback: "feedback"
        case .meetingNotes: "meeting notes"
        }
    }
}
