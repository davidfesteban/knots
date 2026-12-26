import Foundation

/// A short, per-workspace history. Only consecutive typing in the same field coalesces.
struct EditHistory {
    private struct Edit {
        let before: Page
        var after: String
        var time: TimeInterval
        let typing: Bool
    }

    private var edits: [Edit] = []
    private let limit = 40
    private let typingInterval: TimeInterval = 0.7

    mutating func record(from before: Page, to page: Page, isolated: Bool, at time: TimeInterval) {
        let old = before.source
        let new = page.source
        guard old != new else { return }
        let typing = !isolated && page.kind == .note && abs(old.utf16.count - new.utf16.count) == 1
        if typing, let last = edits.last, last.typing, last.before.id == page.id,
            last.after == old, time - last.time < typingInterval,
            (before.title == page.title) == (last.before.title == before.title)
        {
            edits[edits.count - 1].after = new
            edits[edits.count - 1].time = time
        } else {
            edits.append(Edit(before: before, after: new, time: time, typing: typing))
            if edits.count > limit { edits.removeFirst() }
        }
    }

    private func index(for page: Page) -> Int? {
        guard let index = edits.lastIndex(where: { $0.before.id == page.id }),
            edits[index].after == page.source
        else { return nil }
        return index
    }

    func canUndo(_ page: Page) -> Bool { index(for: page) != nil }

    mutating func undo(_ page: Page) -> Page? {
        guard let index = index(for: page) else { return nil }
        return edits.remove(at: index).before
    }

    mutating func discard(_ id: String) {
        edits.removeAll { $0.before.id == id }
    }

    mutating func discardChanged(from old: [String: String], to new: [String: String]) {
        edits.removeAll { old[$0.before.id] != new[$0.before.id] }
    }
}
