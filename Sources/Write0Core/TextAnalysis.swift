import Foundation
import NaturalLanguage

public struct TextStats: Equatable, Sendable {
    public let words: Int
    public let characters: Int
    public let sentences: Int
    /// Minutes at 200 words per minute, matching the web app.
    public var readingMinutes: Int { Int((Double(words) / 200).rounded(.up)) }

    public init(_ text: String) {
        var words = 0
        var inWord = false
        var sentences = 0
        var sawWordSinceTerminator = false
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                inWord = false
            } else {
                if !inWord { words += 1 }
                inWord = true
                if ".!?".unicodeScalars.contains(scalar) {
                    if sawWordSinceTerminator { sentences += 1 }
                    sawWordSinceTerminator = false
                } else if CharacterSet.alphanumerics.contains(scalar) {
                    sawWordSinceTerminator = true
                }
            }
        }
        if sawWordSinceTerminator { sentences += 1 }
        self.words = words
        self.characters = text.count
        self.sentences = sentences
    }
}

/// Word classes highlighted by Syntax Highlight (in the spirit of iA Writer's
/// parts-of-speech highlighting).
public enum WordClass: String, CaseIterable, Sendable, Identifiable {
    case adjective, noun, adverb, verb, conjunction

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized + "s" }

    init?(_ tag: NLTag) {
        switch tag {
        case .adjective: self = .adjective
        case .noun: self = .noun
        case .adverb: self = .adverb
        case .verb: self = .verb
        case .conjunction: self = .conjunction
        default: return nil
        }
    }
}

public struct TaggedWord: Equatable, Sendable {
    public let range: NSRange
    public let wordClass: WordClass
}

/// Tags parts of speech paragraph by paragraph and caches results by paragraph text, so
/// re-tagging after a keystroke only does work for the paragraph that changed.
public final class PartsOfSpeechTagger {
    private var cache: [String: [TaggedWord]] = [:]
    private let tagger = NLTagger(tagSchemes: [.lexicalClass])

    public init() {}

    public func tag(_ text: String) -> [TaggedWord] {
        let ns = text as NSString
        var output: [TaggedWord] = []
        var seen = Set<String>()
        ns.enumerateSubstrings(
            in: NSRange(location: 0, length: ns.length), options: [.byParagraphs]
        ) { paragraph, range, _, _ in
            guard let paragraph, !paragraph.isEmpty else { return }
            seen.insert(paragraph)
            let local = self.cache[paragraph] ?? self.tagParagraph(paragraph)
            self.cache[paragraph] = local
            for word in local {
                output.append(
                    TaggedWord(
                        range: NSRange(location: range.location + word.range.location, length: word.range.length),
                        wordClass: word.wordClass))
            }
        }
        // Keep the cache bounded to roughly the current document.
        if cache.count > seen.count * 2 + 64 {
            cache = cache.filter { seen.contains($0.key) }
        }
        return output
    }

    private func tagParagraph(_ paragraph: String) -> [TaggedWord] {
        tagger.string = paragraph
        var words: [TaggedWord] = []
        tagger.enumerateTags(
            in: paragraph.startIndex..<paragraph.endIndex, unit: .word, scheme: .lexicalClass,
            options: [.omitWhitespace, .omitPunctuation, .omitOther]
        ) { tag, range in
            if let tag, let wordClass = WordClass(tag) {
                words.append(TaggedWord(range: NSRange(range, in: paragraph), wordClass: wordClass))
            }
            return true
        }
        return words
    }
}

public enum SentenceFinder {
    /// The sentence containing `location` within `paragraph` (a range in `text`).
    public static func sentence(in text: String, paragraph: NSRange, containing location: Int) -> NSRange {
        let ns = text as NSString
        let paragraphText = ns.substring(with: paragraph)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = paragraphText
        var found = paragraph
        let target = max(0, location - paragraph.location)
        tokenizer.enumerateTokens(in: paragraphText.startIndex..<paragraphText.endIndex) { range, _ in
            let local = NSRange(range, in: paragraphText)
            // A caret sitting right after a sentence's final space belongs to the next sentence.
            if target >= local.location, target < local.end || local.end == (paragraphText as NSString).length {
                found = NSRange(location: paragraph.location + local.location, length: local.length)
                return false
            }
            return true
        }
        return found
    }
}
