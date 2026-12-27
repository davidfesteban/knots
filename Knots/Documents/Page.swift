import Foundation

enum Kind: String, CaseIterable {
    case note, list, board
    var icon: String {
        switch self {
        case .note: "doc.text"
        case .list: "checklist"
        case .board: "rectangle.split.3x1"
        }
    }
    var suffix: String { self == .note ? ".md" : ".\(rawValue).md" }
    var name: String { rawValue.capitalized }
}

struct Row: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var checked = false
}

struct Lane: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var cards: [Row] = []
    var isDone: Bool { title.singleLine.caseInsensitiveCompare("Done") == .orderedSame }
}

struct Page: Identifiable, Equatable {
    var id: String
    var kind: Kind
    var title = ""
    var text = ""
    var rows: [Row] = []
    var lanes: [Lane] = []
    var label: String { title.isEmpty ? "Untitled \(kind.rawValue)" : title }
    var count: Int { lanes.reduce(0) { $0 + $1.cards.count } }
    var isEmpty: Bool {
        guard title.singleLine.isEmpty else { return false }
        switch kind {
        case .note: return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .list: return rows.allSatisfy { $0.text.singleLine.isEmpty }
        case .board:
            return lanes.map(\.title) == Self.defaultColumns
                && lanes.allSatisfy { $0.cards.allSatisfy { $0.text.singleLine.isEmpty } }
        }
    }
    private static let defaultColumns = ["To do", "Doing", "Done"]
    var done: Int { rows.filter(\.checked).count }
    var summary: String {
        switch kind {
        case .note:
            guard let first = text.split(separator: "\n").first else { return "Empty note" }
            if first.hasPrefix("<!-- knots:"), let kind = first.dropFirst(11).split(separator: " ").first,
                let block = NotePart.Kind(rawValue: String(kind))
            {
                return block.rawValue.capitalized
            }
            return String(first).replacingOccurrences(of: "^#{1,6} ", with: "", options: .regularExpression)
                .replacingOccurrences(of: "**", with: "")
        case .list: return "\(done) of \(rows.count) complete"
        case .board: return "\(count) cards · \(lanes.count) columns"
        }
    }

    init(_ kind: Kind, title: String = "") {
        let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        id = kind.name + " " + stamp + " " + UUID().uuidString.prefix(8).lowercased() + kind.suffix
        self.kind = kind
        self.title = title
        if kind == .board { lanes = Self.defaultColumns.map { Lane(title: $0) } }
    }

    var markdown: String {
        let header = "# " + title + "\n\n"
        switch kind {
        case .note: return header + text
        case .list: return header + rows.map { "- [\($0.checked ? "x" : " ")] \($0.text)\n" }.joined()
        case .board:
            return header
                + lanes.map { lane in
                    "## " + lane.title + "\n" + lane.cards.map { "- " + $0.text + "\n" }.joined()
                }.joined(separator: "\n")
        }
    }

    // Treat other Markdown dialects as literal source, never discard unrecognized content.
    var raw = false
    var source: String { raw ? text : markdown }
    init(file: String, content: String) {
        self.init(.note)
        id = file
        if content.hasPrefix("# "), let end = content.range(of: "\n\n"),
            !content[..<end.lowerBound].contains("\n"),
            end.lowerBound >= content.index(content.startIndex, offsetBy: 2)
        {
            title = String(content[..<end.lowerBound].dropFirst(2))
            text = String(content[end.upperBound...])
            let lines = text.split(separator: "\n")
            if file.hasSuffix(Kind.list.suffix) {
                kind = .list
                rows = lines.map { Row(text: String($0.dropFirst(6)), checked: $0.hasPrefix("- [x] ")) }
            } else if file.hasSuffix(Kind.board.suffix) {
                kind = .board
                for line in lines {
                    if line.hasPrefix("## ") {
                        lanes.append(Lane(title: String(line.dropFirst(3))))
                    } else if line.hasPrefix("- "), !lanes.isEmpty {
                        lanes[lanes.count - 1].cards.append(Row(text: String(line.dropFirst(2))))
                    }
                }
            }
            if !lanes.isEmpty || kind != .board, markdown.utf8.elementsEqual(content.utf8) { return }
        }
        self.init(.note, title: String(file.dropLast(3)))
        id = file
        text = content
        raw = true
    }

    func asBoard() -> Page {
        var board = Page(.board, title: label)
        for row in rows {
            board.lanes[row.checked ? 2 : 0].cards.append(Row(text: row.text))
        }
        return board
    }

    mutating func move(_ card: UUID, to target: UUID) {
        guard let from = lanes.firstIndex(where: { $0.cards.contains(where: { $0.id == card }) }),
            let to = lanes.firstIndex(where: { $0.id == target }), from != to,
            let index = lanes[from].cards.firstIndex(where: { $0.id == card })
        else { return }
        let item = lanes[from].cards.remove(at: index)
        lanes[to].cards.append(item)
    }
}

struct Record: Codable, Equatable {
    var id: String
    var content: String
    var revision: String
    var modified: Double
}

enum Issue: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

extension String {
    var singleLine: String {
        split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(
            in: .whitespacesAndNewlines)
    }
}
