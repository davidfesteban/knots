import Foundation

/// Native selections refer to visible UTF-16 offsets. Files and toolbar actions use Markdown offsets.
struct Prose {
    struct Run {
        let marker: NSRange
        let full: NSRange
        let visible: NSRange
        let heading: Bool
    }
    let source: String
    var text: String
    var runs = [Run]()
    private var hidden = [NSRange]()
    private static let titles = try! NSRegularExpression(pattern: #"(?m)^(#{1,3} )([^\r\n]*)"#)
    private static let bold = try! NSRegularExpression(pattern: #"\*\*([^*\r\n]+)\*\*"#)

    init(_ source: String, literal: Bool = false) {
        self.source = source
        text = source
        if literal { return }
        let full = NSRange(location: 0, length: source.utf16.count)
        let headings = Self.titles.matches(in: source, range: full)
        let strong = Self.bold.matches(in: source, range: full)
        for h in headings { hidden.append(h.range(at: 1)) }
        for b in strong {
            hidden.append(NSRange(location: b.range.location, length: 2))
            hidden.append(NSRange(location: NSMaxRange(b.range) - 2, length: 2))
        }
        guard !hidden.isEmpty else { return }
        hidden.sort { $0.location < $1.location }
        let rendered = NSMutableString(string: source)
        for r in hidden.reversed() { rendered.deleteCharacters(in: r) }
        text = rendered as String
        for h in headings {
            runs.append(Run(marker: h.range(at: 1), full: h.range, visible: visible(h.range), heading: true))
        }
        for b in strong {
            runs.append(
                Run(
                    marker: NSRange(location: b.range.location, length: 2), full: b.range,
                    visible: visible(b.range), heading: false))
        }
    }

    private func toView(_ position: Int) -> Int {
        var offset = position
        for r in hidden {
            if r.location >= position { break }
            offset -= min(position - r.location, r.length)
        }
        return max(0, min(offset, text.utf16.count))
    }
    func visible(_ range: NSRange) -> NSRange {
        let start = toView(range.location)
        return NSRange(location: start, length: max(0, toView(NSMaxRange(range)) - start))
    }
    private func toSource(_ position: Int, trailing: Bool) -> Int {
        var offset = min(position, text.utf16.count)
        for r in hidden {
            if r.location > offset || (r.location == offset && !trailing) { break }
            offset += r.length
        }
        return offset
    }
    func markdown(_ range: NSRange) -> NSRange {
        let start = toSource(range.location, trailing: true)
        let end = toSource(NSMaxRange(range), trailing: false)
        return NSRange(location: start, length: max(0, end - start))
    }
    func replacing(_ range: NSRange, with replacement: String) -> (String, Int) {
        var raw = markdown(range)
        var end = NSMaxRange(raw)
        for run in runs {
            let start = run.visible.location
            let stop = NSMaxRange(run.visible)
            if run.heading {
                if range.location == start && NSMaxRange(range) >= stop && range.length > 0
                    && replacement.isEmpty
                {
                    raw.location = min(raw.location, run.marker.location)
                } else if range.location < start && NSMaxRange(range) >= start {
                    end = max(end, NSMaxRange(run.marker))
                }
                continue
            }
            if range.length == 0 { continue }
            // Include paired markers when the edit crosses or removes their boundaries.
            if range.location <= start && NSMaxRange(range) >= stop {
                if range.location < start || NSMaxRange(range) > stop || replacement.isEmpty {
                    raw.location = min(raw.location, run.full.location)
                    end = max(end, NSMaxRange(run.full))
                }
            } else if range.location < start && NSMaxRange(range) > start {
                return rebuilding(range, with: replacement)
            } else if range.location < stop && NSMaxRange(range) > stop && range.location >= start {
                return rebuilding(range, with: replacement)
            }
        }
        raw.length = end - raw.location
        return (
            (source as NSString).replacingCharacters(in: raw, with: replacement),
            raw.location + replacement.utf16.count
        )
    }

    private func rebuilding(_ range: NSRange, with replacement: String) -> (String, Int) {
        let left = toSource(range.location, trailing: false)
        let right = toSource(NSMaxRange(range), trailing: true)
        let prefix =
            runs.contains {
                !$0.heading && $0.visible.location < range.location && range.location < NSMaxRange($0.visible)
            } ? "**" : ""
        let suffix =
            runs.contains {
                !$0.heading && $0.visible.location < NSMaxRange(range)
                    && NSMaxRange(range) < NSMaxRange($0.visible)
            } ? "**" : ""
        let value = (source as NSString).replacingCharacters(
            in: NSRange(location: left, length: right - left), with: prefix + replacement + suffix)
        return (value, left + prefix.utf16.count + replacement.utf16.count)
    }

    func updated(to new: String, caret: Int) -> (String, Int) {
        let prior = text as NSString
        let next = new as NSString
        var left = 0
        while left < min(prior.length, next.length, caret),
            prior.character(at: left) == next.character(at: left)
        { left += 1 }
        var right = 0
        while right < min(prior.length, next.length) - left,
            prior.character(at: prior.length - right - 1) == next.character(at: next.length - right - 1)
        { right += 1 }
        if left > 0 && left < prior.length && UTF16.isTrailSurrogate(prior.character(at: left)) { left -= 1 }
        if right > 0 && UTF16.isTrailSurrogate(prior.character(at: prior.length - right)) { right -= 1 }
        let added = next.substring(with: NSRange(location: left, length: next.length - left - right))
        return replacing(NSRange(location: left, length: prior.length - left - right), with: added)
    }
}
