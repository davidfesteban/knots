import Foundation

struct NotePart: Identifiable, Equatable {
    enum Kind: String, CaseIterable {
        case prose, table, chart, code, diagram
        var icon: String {
            switch self {
            case .prose: "textformat"
            case .table: "tablecells"
            case .chart: "chart.bar.fill"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .diagram: "point.3.connected.trianglepath.dotted"
            }
        }
    }
    var id = UUID()
    var kind: Kind = .prose
    var text = ""
    var grid = Grid()
    var language = "swift"
    var table: UUID?
    var series = 1
    var style = "bar"
    var steps = ["Start", "Review", "Finish"]
    static let languages = ["swift", "python", "javascript", "json", "sql", "bash", "text"]
    static let styles = ["bar", "line"]

    private static func encode(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "|", with: "&#124;")
            .replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\r", with: "&#13;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
    private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&#124;", with: "|").replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#13;", with: "\r").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    var markdown: String {
        let body: String
        switch kind {
        case .prose: return text
        case .table:
            let separator = Array(repeating: "---", count: grid.titles.count)
            body = ([grid.titles, separator] + grid.rows).map {
                "| " + $0.map(Self.encode).joined(separator: " | ") + " |"
            }.joined(separator: "\n")
        case .code:
            let fence = String(
                repeating: "\u{60}",
                count: max(3, 1 + (text.split(whereSeparator: { $0 != "\u{60}" }).map(\.count).max() ?? 0)))
            body = fence + language + "\n" + text + "\n" + fence
        case .chart:
            body = "~~~knots-chart\n\(style) \(table?.uuidString ?? "-") \(series)\n~~~"
        case .diagram:
            let nodes = steps.enumerated().map { "  N\($0.offset)[\"\(Self.encode($0.element))\"]" }
            let links = steps.indices.dropFirst().map { "  N\($0-1) --> N\($0)" }
            body = "~~~mermaid\nflowchart TD\n" + (nodes + links).joined(separator: "\n") + "\n~~~"
        }
        let key = id.uuidString
        return "\n\n<!-- knots:\(kind.rawValue) \(key) -->\n" + body + "\n<!-- /knots:\(key) -->\n\n"
    }

    // Only claim blocks that can be read and written byte-for-byte. Leave unfamiliar Markdown editable.
    static func parse(_ source: String) -> [Self] {
        let input = source as NSString
        let regex = try! NSRegularExpression(
            pattern: #"\n\n<!-- knots:(table|chart|code|diagram) ([0-9A-F-]{36}) -->\n"#)
        var parts = [Self]()
        var cursor = 0
        var ids = Set<UUID>()
        for match in regex.matches(in: source, range: NSRange(location: 0, length: input.length)) {
            let start = match.range.location
            let key = input.substring(with: match.range(at: 2))
            guard start >= cursor, let id = UUID(uuidString: key), !ids.contains(id),
                let kind = Kind(rawValue: input.substring(with: match.range(at: 1)))
            else { continue }
            let inner = NSMaxRange(match.range)
            let end = input.range(
                of: "\n<!-- /knots:\(key) -->\n\n", options: [],
                range: NSRange(location: inner, length: input.length - inner))
            guard end.location != NSNotFound else { continue }
            var block = Self(id: id, kind: kind)
            let body = input.substring(with: NSRange(location: inner, length: end.location - inner))
            guard block.load(body),
                block.markdown.utf8.elementsEqual(
                    input.substring(with: NSRange(location: start, length: NSMaxRange(end) - start)).utf8)
            else { continue }
            ids.insert(id)
            parts.append(Self(text: input.substring(with: NSRange(location: cursor, length: start - cursor))))
            parts.append(block)
            cursor = NSMaxRange(end)
        }
        parts.append(Self(text: input.substring(from: cursor)))
        return parts
    }

    private mutating func load(_ body: String) -> Bool {
        let lines = body.components(separatedBy: "\n")
        guard lines.count >= 3 else { return false }
        switch kind {
        case .prose: return false
        case .code:
            let fence = lines.last!
            guard fence.count >= 3, lines[0].hasPrefix(fence) else { return false }
            language = String(lines[0].dropFirst(fence.count))
            guard Self.languages.contains(language) else { return false }
            text = lines.dropFirst().dropLast().joined(separator: "\n")
        case .table:
            guard lines.count <= 202 else { return false }
            let cells = lines.map { line in
                line.components(separatedBy: "|").dropFirst().dropLast().map {
                    Self.decode(String($0.dropFirst().dropLast()))
                }
            }
            guard (2...26).contains(cells[0].count), cells.allSatisfy({ $0.count == cells[0].count }) else {
                return false
            }
            grid = Grid(titles: cells[0], rows: Array(cells.dropFirst(2)))
        case .chart:
            let args = lines[1].split(separator: " ").map(String.init)
            guard args.count == 3, Self.styles.contains(args[0]), let n = Int(args[2]), (1...25).contains(n)
            else { return false }
            style = args[0]
            table = UUID(uuidString: args[1])
            series = n
        case .diagram:
            steps = lines.dropFirst(2).prefix(while: { $0.contains("[\"") }).compactMap { line in
                guard let r = line.range(of: "[\"") else { return nil }
                return Self.decode(String(line[r.upperBound...].dropLast(2)))
            }
            guard (1...100).contains(steps.count) else { return false }
        }
        return true
    }
}

enum FormatAction: String, CaseIterable {
    case heading = "Heading"
    case subheading = "Subheading"
    case body = "Body"
    case bold = "Bold"
    func apply(_ value: String, selection: NSRange) -> (String, NSRange) {
        let source = value as NSString
        guard selection.location <= source.length, selection.length <= source.length - selection.location
        else { return (value, selection) }
        if self == .bold {
            let selected = source.substring(with: selection)
            if selection.location >= 2, NSMaxRange(selection) + 2 <= source.length,
                source.substring(with: NSRange(location: selection.location - 2, length: 2)) == "**",
                source.substring(with: NSRange(location: NSMaxRange(selection), length: 2)) == "**"
            {
                let r = NSRange(location: selection.location - 2, length: selection.length + 4)
                return (
                    source.replacingCharacters(in: r, with: selected),
                    NSRange(location: r.location, length: selection.length)
                )
            }
            if selection.length >= 4, selected.hasPrefix("**"), selected.hasSuffix("**") {
                return (
                    source.replacingCharacters(
                        in: selection, with: String(selected.dropFirst(2).dropLast(2))),
                    NSRange(location: selection.location, length: selection.length - 4)
                )
            }
            let content = selected.isEmpty ? "Bold text" : selected
            return (
                source.replacingCharacters(in: selection, with: "**" + content + "**"),
                NSRange(location: selection.location + 2, length: content.utf16.count)
            )
        }
        let range = source.lineRange(for: selection)
        let lines = source.substring(with: range).components(separatedBy: "\n")
        let marker = self == .heading ? "## " : self == .subheading ? "### " : ""
        var result = lines.enumerated().map { i, line in
            if line.isEmpty && i == lines.count - 1 && i > 0 { return "" }
            return marker + line.replacingOccurrences(of: "^#{1,6} ", with: "", options: .regularExpression)
        }.joined(separator: "\n")
        if lines.count == 1 && lines[0].isEmpty { result = marker }
        let delta = result.utf16.count - range.length
        let pos = min(
            source.length + delta, max(range.location + marker.utf16.count, selection.location + delta))
        return (source.replacingCharacters(in: range, with: result), NSRange(location: pos, length: 0))
    }
}
