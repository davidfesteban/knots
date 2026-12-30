import Foundation

struct Grid: Equatable {
    var titles = ["Item", "Amount"]
    var rows = Array(repeating: ["", ""], count: 3)
    static func letter(_ index: Int) -> String { String(UnicodeScalar(65 + index)!) }
    enum Summary: String, CaseIterable {
        case sum = "Total"
        case average = "Average"
        case min = "Minimum"
        case max = "Maximum"
        case count = "Count"
        func formula(column: Int, through end: Int) -> String {
            let letter = Grid.letter(column)
            let function = self == .sum ? "SUM" : String(describing: self).uppercased()
            return "=\(function)(\(letter)1:\(letter)\(end))"
        }
    }

    /// Keep summary rows portable. Only extend a footer whose cells still match the generated formulas.
    var summary: Summary? {
        guard rows.count > 1, let last = rows.last, let label = last.first,
            let kind = Summary(rawValue: label)
        else { return nil }
        var found = false
        for column in last.indices.dropFirst() where !last[column].isEmpty {
            guard last[column] == kind.formula(column: column, through: rows.count - 1) else { return nil }
            found = true
        }
        return found ? kind : nil
    }

    var dataCount: Int { rows.count - (summary == nil ? 0 : 1) }

    mutating func setSummary(_ kind: Summary?) {
        guard summary != nil || rows.count < 200 else { return }
        let count = dataCount
        guard count > 0 else { return }
        guard let kind else {
            if summary != nil { rows.removeLast() }
            return
        }
        let values = self.values()
        var footer = [kind.rawValue]
        for c in titles.indices.dropFirst() {
            let numbers = values.prefix(count).allSatisfy { row in
                let value = row[c].trimmingCharacters(in: .whitespaces)
                return value.isEmpty || Double(value)?.isFinite == true
            }
            footer.append(numbers ? kind.formula(column: c, through: count) : "")
        }
        guard footer.dropFirst().contains(where: { !$0.isEmpty }) else { return }
        if summary != nil { rows.removeLast() }
        rows.append(footer)
    }

    mutating func addRow() {
        guard rows.count < 200 else { return }
        let end = dataCount
        let footer = summary
        guard end > 0 else {
            rows.append(Array(repeating: "", count: titles.count))
            return
        }
        let prior = rows[end - 1]
        var next = Array(repeating: "", count: titles.count)
        // Carry simple row calculations forward, leaving ranges and unrelated references alone.
        for c in prior.indices where prior[c].hasPrefix("=") && !prior[c].contains(":") {
            let value = prior[c].replacingOccurrences(
                of: "(?i)(?<![a-z])([a-z])\(end)(?![0-9])",
                with: "$1\(end+1)", options: .regularExpression)
            if value != prior[c] { next[c] = value }
        }
        rows.insert(next, at: end)
        if let footer {
            for c in titles.indices.dropFirst() where !rows[end + 1][c].isEmpty {
                rows[end + 1][c] = footer.formula(column: c, through: end + 1)
            }
        }
    }

    func values() -> [[String]] {
        let engine = Evaluator(rows)
        return rows.enumerated().map { r, row in
            row.enumerated().map { c, text in
                guard text.hasPrefix("=") else { return text }
                do {
                    let number = try engine.cell(r, c)
                    return number.formatted(
                        .number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(
                            .fractionLength(0...8)))
                } catch { return "#ERR" }
            }
        }
    }

    private final class Evaluator {
        let rows: [[String]]
        var cache = [Int: Double]()
        var failed = Set<Int>()
        var stack = Set<Int>()
        enum Problem: Error { case invalid }
        init(_ rows: [[String]]) { self.rows = rows }
        func cell(_ r: Int, _ c: Int) throws -> Double {
            guard rows.indices.contains(r), rows[r].indices.contains(c) else { throw Problem.invalid }
            let key = r * 26 + c
            if let value = cache[key] { return value }
            guard !failed.contains(key), stack.count < 24, stack.insert(key).inserted else {
                throw Problem.invalid
            }
            defer { stack.remove(key) }
            do {
                let text = rows[r][c].trimmingCharacters(in: .whitespaces)
                let value: Double
                if text.hasPrefix("=") {
                    var parser = try Expression(String(text.dropFirst()), grid: self)
                    value = try parser.sum()
                    guard parser.peek == nil else { throw Problem.invalid }
                } else if let numeric = Double(text.isEmpty ? "0" : text) {
                    value = numeric
                } else {
                    throw Problem.invalid
                }
                guard value.isFinite else { throw Problem.invalid }
                cache[key] = value
                return value
            } catch {
                failed.insert(key)
                throw error
            }
        }

        // A bounded arithmetic grammar. Never execute expressions as scripts.
        struct Expression {
            var input: ArraySlice<Character>
            let grid: Evaluator
            var depth = 0
            init(_ text: String, grid: Evaluator) throws {
                guard text.utf8.count <= 256 else { throw Problem.invalid }
                self.grid = grid
                input = ArraySlice(text.uppercased().filter { !$0.isWhitespace })
            }
            var peek: Character? { input.first }
            mutating func take(_ char: Character) -> Bool {
                if peek == char {
                    input.removeFirst()
                    return true
                }
                return false
            }
            mutating func sum() throws -> Double {
                var value = try product()
                while true {
                    if take("+") {
                        value += try product()
                    } else if take("-") {
                        value -= try product()
                    } else {
                        return value
                    }
                }
            }
            mutating func product() throws -> Double {
                var value = try atom()
                while true {
                    if take("*") {
                        value *= try atom()
                    } else if take("/") {
                        let d = try atom()
                        guard d != 0 else { throw Problem.invalid }
                        value /= d
                    } else {
                        return value
                    }
                }
            }
            mutating func reference() throws -> (Int, Int) {
                guard let ch = input.popFirst()?.asciiValue, (65...90).contains(ch) else {
                    throw Problem.invalid
                }
                let digits = input.prefix(while: { $0.isNumber })
                guard let row = Int(String(digits)), (1...grid.rows.count).contains(row) else {
                    throw Problem.invalid
                }
                input.removeFirst(digits.count)
                return (row - 1, Int(ch) - 65)
            }
            mutating func atom() throws -> Double {
                guard depth < 16 else { throw Problem.invalid }
                depth += 1
                defer { depth -= 1 }
                if take("-") { return try -atom() }
                if take("(") {
                    let value = try sum()
                    guard take(")") else { throw Problem.invalid }
                    return value
                }
                if peek?.isLetter == true {
                    let word = String(input.prefix(while: { $0.isLetter }))
                    if word.count == 1 {
                        let (r, c) = try reference()
                        return try grid.cell(r, c)
                    }
                    guard ["SUM", "AVG", "AVERAGE", "MIN", "MAX", "COUNT"].contains(word) else {
                        throw Problem.invalid
                    }
                    input.removeFirst(word.count)
                    guard take("(") else { throw Problem.invalid }
                    let (r, c) = try reference()
                    guard take(":") else { throw Problem.invalid }
                    let (end, last) = try reference()
                    guard take(")"), r <= end, c <= last else { throw Problem.invalid }
                    var numbers = [Double]()
                    for i in r...end {
                        for j in c...last {
                            guard grid.rows[i].indices.contains(j) else { throw Problem.invalid }
                            if grid.rows[i][j].trimmingCharacters(in: .whitespaces).isEmpty { continue }
                            numbers.append(try grid.cell(i, j))
                        }
                    }
                    guard !numbers.isEmpty || word == "SUM" || word == "COUNT" else { throw Problem.invalid }
                    switch word {
                    case "COUNT": return Double(numbers.count)
                    case "MIN": return numbers.min()!
                    case "MAX": return numbers.max()!
                    case "SUM": return numbers.reduce(0, +)
                    default: return numbers.reduce(0, +) / Double(numbers.count)
                    }
                }
                let digits = input.prefix(while: { $0.isNumber || $0 == "." })
                guard let n = Double(String(digits)) else { throw Problem.invalid }
                input.removeFirst(digits.count)
                return n
            }
        }
    }
}
