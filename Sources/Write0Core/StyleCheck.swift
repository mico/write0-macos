import Foundation

/// A prose style rule. Mirrors `STYLE_RULES` in the web app's `constants.ts`; keep both in sync.
public struct StyleRule: Identifiable, Sendable, Hashable {
    public let id: String
    public let label: String
    public let description: String
    /// Higher priority wins when matches overlap.
    public let priority: Int
    let pattern: Pattern

    init(id: String, label: String, description: String, priority: Int, regex: String) {
        self.id = id
        self.label = label
        self.description = description
        self.priority = priority
        self.pattern = Pattern(regex, options: [.caseInsensitive])
    }

    public static func == (lhs: StyleRule, rhs: StyleRule) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

public struct StyleMatch: Equatable, Sendable {
    public let range: NSRange
    public let ruleID: String
}

public enum StyleCheck {
    // These rules are heuristic by necessity; regex checks are a pragmatic tradeoff.
    public static let rules: [StyleRule] = [
        StyleRule(
            id: "passive", label: "Passive Voice",
            description: "Passive voice often makes sentences wordy and vague. Use the active voice.",
            priority: 10,
            regex: #"\b(am|are|is|was|were|be|been|being)\s+(\w+ed|drawn|shown|taken|thrown|eaten|written|seen|done|gone)\b"#),
        StyleRule(
            id: "weak-verb", label: "Weak Verb",
            description: "Weak verbs (be-verbs) describe state, not action. Try a stronger verb.",
            priority: 5,
            regex: #"\b(is|are|was|were|be|been|being)\b"#),
        StyleRule(
            id: "adverb", label: "Adverb",
            description: "Adverbs can be a sign of weak verbs. “She ran quickly” → “She sprinted”.",
            priority: 6,
            regex: #"\b\w{2,}ly\b"#),
        StyleRule(
            id: "filler", label: "Filler Word",
            description: "Filler words add clutter without meaning.",
            priority: 7,
            regex: #"\b(just|very|really|literally|basically|actually|virtually|totally|essentially|absolute|obviously)\b"#),
        StyleRule(
            id: "nominalization", label: "Hidden Verb",
            description: "A light verb + noun phrase (“make a decision” → “decide”). A heuristic, not a dictionary.",
            priority: 4,
            regex: #"\b(?:make|makes|made|making|take|takes|took|taking|give|gives|gave|giving|have|has|had|having|do|does|did|doing|perform|performs|performed|performing|conduct|conducts|conducted|conducting)\b(?:[ \t]+(?:an?|the))?[ \t]+(?:\w+[ \t]+){0,2}\w+(?:tion|sion|ment|ance|ence)s?\b"#),
        StyleRule(
            id: "complex", label: "Complex Word",
            description: "Don’t use a $10 word when a $1 word will do.",
            priority: 6,
            regex: #"\b(utilize|facilitate|implement|endeavor|subsequently|accordingly|commence|approximately|ascertain)\b"#),
        StyleRule(
            id: "cliche", label: "Cliché",
            description: "Clichés are tired phrases. Be original.",
            priority: 8,
            regex: #"\b(at the end of the day|avoid like the plague|better late than never|bite the bullet|break the ice)\b"#),
    ]

    public static func rule(id: String) -> StyleRule? { rules.first { $0.id == id } }

    /// Finds non-overlapping matches (higher priority wins), skipping `excluded` ranges
    /// such as code spans and fenced code.
    public static func matches(
        in text: String, enabled: Set<String>? = nil, excluding excluded: IndexSet = IndexSet()
    ) -> [StyleMatch] {
        let active = rules.filter { enabled?.contains($0.id) ?? true }
        var candidates: [(range: NSRange, rule: StyleRule)] = []
        for rule in active {
            for match in rule.pattern.matches(in: text) where !excluded.intersects(match.range) {
                candidates.append((match.range, rule))
            }
        }
        candidates.sort {
            $0.rule.priority != $1.rule.priority
                ? $0.rule.priority > $1.rule.priority
                : $0.range.location < $1.range.location
        }
        var taken = IndexSet()
        var accepted: [StyleMatch] = []
        for candidate in candidates where !taken.intersects(candidate.range) {
            taken.insert(candidate.range)
            accepted.append(StyleMatch(range: candidate.range, ruleID: candidate.rule.id))
        }
        return accepted.sorted { $0.range.location < $1.range.location }
    }
}
