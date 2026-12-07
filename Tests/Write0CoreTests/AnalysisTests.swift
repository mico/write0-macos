import Foundation
import Testing

@testable import Write0Core

@Suite struct StyleCheckTests {
    @Test func higherPriorityWinsOverlaps() {
        // "was written" is passive (10) and contains the weak verb "was" (5).
        let matches = StyleCheck.matches(in: "The book was written quickly.")
        let ids = matches.map(\.ruleID)
        #expect(ids == ["passive", "adverb"])
    }

    @Test func respectsEnabledRules() {
        let matches = StyleCheck.matches(in: "It is very good.", enabled: ["filler"])
        #expect(matches.map(\.ruleID) == ["filler"])
    }

    @Test func skipsExcludedRanges() {
        let text = "`really` really"
        var excluded = IndexSet()
        excluded.insert(integersIn: 0..<8)
        let matches = StyleCheck.matches(in: text, excluding: excluded)
        #expect(matches.count == 1)
        #expect(matches.first?.range == NSRange(location: 9, length: 6))
    }

    @Test func hiddenVerbs() {
        let matches = StyleCheck.matches(in: "We will make a decision.", enabled: ["nominalization"])
        #expect(matches.count == 1)
    }
}

@Suite struct MarkdownSyntaxTests {
    @Test func headingMarkersHang() {
        let scan = MarkdownSyntax.scan("## Title\nBody")
        #expect(scan.lines.first?.kind == .heading(level: 2, markerLength: 3))
        #expect(scan.spans.contains(SyntaxSpan(range: NSRange(location: 0, length: 3), kind: .headingMarker)))
    }

    @Test func emphasisMarkupIsMarked() {
        let scan = MarkdownSyntax.scan("a **b** _c_")
        #expect(scan.spans.contains(SyntaxSpan(range: NSRange(location: 4, length: 1), kind: .bold)))
        #expect(scan.spans.contains(SyntaxSpan(range: NSRange(location: 9, length: 1), kind: .italic)))
        #expect(scan.markupIndexes.contains(2))
        #expect(!scan.markupIndexes.contains(4))
    }

    @Test func codeFencesSuppressInlineSyntax() {
        let scan = MarkdownSyntax.scan("```\n**not bold**\n```\n**bold**")
        #expect(scan.fenceCount == 2)
        let bold = scan.spans.filter { $0.kind == .bold }
        #expect(bold.count == 1)
        #expect(scan.codeIndexes.contains(5))
    }

    @Test func listsAndTasks() {
        let scan = MarkdownSyntax.scan("- [x] done\n12. item")
        #expect(scan.lines[0].kind == .listItem(prefixLength: 6))
        #expect(scan.lines[1].kind == .listItem(prefixLength: 4))
        #expect(scan.spans.contains { $0.kind == .taskMarker(checked: true) })
    }

    @Test func links() {
        let scan = MarkdownSyntax.scan("[iA](https://ia.net)")
        #expect(scan.spans.contains(SyntaxSpan(range: NSRange(location: 1, length: 2), kind: .linkText)))
        #expect(scan.spans.contains(SyntaxSpan(range: NSRange(location: 5, length: 14), kind: .url)))
    }
}

@Suite struct TextAnalysisTests {
    @Test func stats() {
        let stats = TextStats("Hello there.  How are you?\n\nFine")
        #expect(stats.words == 6)
        #expect(stats.sentences == 3)
        #expect(stats.readingMinutes == 1)
        #expect(TextStats("").readingMinutes == 0)
    }

    @Test func partsOfSpeech() {
        let tagger = PartsOfSpeechTagger()
        let words = tagger.tag("The quick fox runs happily.\n\nAnd sleeps.")
        let classes = Set(words.map(\.wordClass))
        #expect(classes.contains(.noun))
        #expect(classes.contains(.verb))
        // Offsets of later paragraphs are document-relative.
        let text = "The quick fox runs happily.\n\nAnd sleeps." as NSString
        #expect(words.allSatisfy { $0.range.end <= text.length })
        #expect(words.contains { text.substring(with: $0.range) == "sleeps" })
    }

    @Test func sentenceFinder() {
        let text = "One. Two is here. Three."
        let paragraph = NSRange(location: 0, length: (text as NSString).length)
        let sentence = SentenceFinder.sentence(in: text, paragraph: paragraph, containing: 7)
        #expect((text as NSString).substring(with: sentence).hasPrefix("Two is here."))
    }
}
