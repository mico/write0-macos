import Foundation

/// Small cached wrapper around `NSRegularExpression` that works in UTF-16 `NSRange`s,
/// which is what AppKit's text system speaks.
final class Pattern: @unchecked Sendable {
    let regex: NSRegularExpression

    init(_ pattern: String, options: NSRegularExpression.Options = []) {
        // Patterns are compile-time constants; a failure here is a programming error.
        regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    func firstMatch(in string: String) -> NSTextCheckingResult? {
        let ns = string as NSString
        return regex.firstMatch(in: string, range: NSRange(location: 0, length: ns.length))
    }

    func matches(in string: String, range: NSRange? = nil) -> [NSTextCheckingResult] {
        let ns = string as NSString
        return regex.matches(in: string, range: range ?? NSRange(location: 0, length: ns.length))
    }

    /// Returns capture groups (index 0 = whole match) or `nil` when there is no match.
    func groups(in string: String) -> [String?]? {
        guard let match = firstMatch(in: string) else { return nil }
        let ns = string as NSString
        return (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
    }

    func test(_ string: String) -> Bool { firstMatch(in: string) != nil }

    func replace(in string: String, with template: String) -> String {
        let ns = string as NSString
        return regex.stringByReplacingMatches(
            in: string, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }
}

extension NSRange {
    public var end: Int { location + length }

    public func intersects(_ other: NSRange) -> Bool {
        NSIntersectionRange(self, other).length > 0
    }
}

extension IndexSet {
    public mutating func insert(_ range: NSRange) {
        guard range.length > 0 else { return }
        insert(integersIn: range.location..<range.end)
    }

    public func intersects(_ range: NSRange) -> Bool {
        guard range.length > 0 else { return false }
        return intersects(integersIn: range.location..<range.end)
    }
}
