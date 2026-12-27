import Foundation

/// A reference to a file in a linked group. Never hand a file path or a bookmark to Shortcuts.
struct ShortcutDocument: Identifiable, Hashable, Sendable {
    let groupID: UUID
    let filename: String
    let groupName: String
    let title: String
    let kind: Kind
    let revision: String
    var id: String { groupID.uuidString + "/" + filename }

    init(_ record: Record, in group: NotebookGroup) {
        let page = Page(file: record.id, content: record.content)
        groupID = group.id
        filename = record.id
        groupName = group.name
        title = page.label
        kind = page.kind
        revision = record.revision
    }
}

/// Each operation rechecks the group and current revision, including after a confirmation prompt.
@MainActor final class ShortcutLibrary {
    private let store: GroupStore
    private let library: Library

    init(store: GroupStore, library: Library) {
        self.store = store
        self.library = library
    }

    func groups() throws -> [NotebookGroup] {
        let groups = try store.load()
        guard !groups.isEmpty else { throw Issue.message("Open Knots and choose a folder first.") }
        return groups
    }

    private func group(_ id: UUID) throws -> NotebookGroup {
        guard let group = try groups().first(where: { $0.id == id }) else {
            throw Issue.message("This group is no longer linked. Choose another document.")
        }
        return group
    }

    func search(_ query: String, kind: Kind? = nil) async throws -> [ShortcutDocument] {
        let text = query.singleLine
        var results: [ShortcutDocument] = []
        var unavailable: [String] = []
        for group in try groups() {
            do {
                for record in try await group.folder().read() {
                    let item = ShortcutDocument(record, in: group)
                    guard kind == nil || kind == item.kind else { continue }
                    if text.isEmpty || item.title.localizedCaseInsensitiveContains(text)
                        || record.content.localizedCaseInsensitiveContains(text)
                        || group.name.localizedCaseInsensitiveContains(text)
                    {
                        results.append(item)
                    }
                }
            } catch { unavailable.append(group.name) }
        }
        if results.isEmpty, !unavailable.isEmpty {
            throw Issue.message("Open Knots to check these folders: " + unavailable.joined(separator: ", "))
        }
        return results
    }

    func resolve(_ ids: [String]) throws -> [ShortcutDocument] {
        let linked = try groups()
        return try ids.compactMap { id in
            let parts = id.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let key = UUID(uuidString: String(parts[0])),
                let group = linked.first(where: { $0.id == key })
            else { return nil }
            let record = try group.folder().document(String(parts[1]), inTrash: false)
            return ShortcutDocument(record, in: group)
        }
    }

    private func ready(_ group: NotebookGroup, filename: String? = nil) throws {
        if library.busy
            || (library.activeID == group.id
                && (library.writing || filename.map { library.dirty.contains($0) } == true))
        {
            throw Issue.message("Finish saving in Knots, then try again.")
        }
    }

    func read(_ item: ShortcutDocument) throws -> Record {
        let group = try group(item.groupID)
        try ready(group, filename: item.filename)
        let record = try group.folder().document(item.filename, inTrash: false)
        guard record.revision == item.revision else { throw Self.changed }
        return record
    }

    private static let changed = Issue.message("This document changed. Read it again before continuing.")

    func create(title: String, body: String, groupName: String?) async throws -> ShortcutDocument {
        let linked = try groups()
        let name = groupName?.singleLine ?? ""
        let matches = linked.filter { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        guard name.isEmpty || matches.count <= 1 else {
            throw Issue.message(
                "Multiple folders have this name. Choose a unique folder name or use the default group.")
        }
        let chosen =
            name.isEmpty
            ? linked.first { $0.id == store.defaultID(in: linked) }
            : matches.first
        guard let chosen else { throw Issue.message("Choose a linked Knots group.") }
        try ready(chosen)
        var page = Page(.note, title: title.singleLine)
        guard !page.title.isEmpty else { throw Issue.message("Enter a note title.") }
        page.text = body
        guard page.source.utf16.count <= 512000 else { throw Issue.message("This note is too long.") }
        let record = try await chosen.folder().save(id: page.id, content: page.source, previous: nil)
        await library.poll()
        return ShortcutDocument(record, in: chosen)
    }

    private func edit(_ item: ShortcutDocument, change: (inout Page) throws -> Void) async throws {
        let original = try read(item)
        var page = Page(file: original.id, content: original.content)
        try change(&page)
        guard !page.source.utf8.elementsEqual(original.content.utf8) else { return }
        guard page.source.utf16.count <= 512000 else { throw Issue.message("This document is too long.") }
        let folder = try group(item.groupID).folder()
        _ = try await folder.save(id: original.id, content: page.source, previous: original.revision)
        await library.poll()
    }

    func update(_ item: ShortcutDocument, text: String, original: String?) async throws {
        try await edit(item) { page in
            if let original, !page.source.utf8.elementsEqual(original.utf8) { throw Self.changed }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Issue.message("The replacement cannot be empty.")
            }
            let replacement = Page(file: page.id, content: text)
            if !page.raw, page.kind == .note, replacement.raw, !text.hasPrefix("# ") {
                page.text = text
            } else {
                guard replacement.kind == page.kind, replacement.raw == page.raw else {
                    throw Issue.message("Keep the original document’s Markdown format.")
                }
                page = replacement
            }
        }
    }

    func append(_ item: ShortcutDocument, task: String) async throws {
        try await edit(item) { page in
            guard page.kind == .list, !task.singleLine.isEmpty else {
                throw Issue.message("Choose a checklist and enter an item.")
            }
            page.rows.append(Row(text: task.singleLine))
        }
    }

    func move(_ item: ShortcutDocument, card: String, to column: String) async throws {
        try await edit(item) { page in
            let cards = page.lanes.flatMap(\.cards).filter {
                $0.text.localizedCaseInsensitiveCompare(card.singleLine) == .orderedSame
            }
            let columns = page.lanes.filter {
                $0.title.localizedCaseInsensitiveCompare(column.singleLine) == .orderedSame
            }
            guard page.kind == .board, cards.count == 1, columns.count == 1 else {
                throw Issue.message(
                    "Choose a board with one matching card and one matching destination column.")
            }
            page.move(cards[0].id, to: columns[0].id)
        }
    }

    func trash(_ item: ShortcutDocument) async throws {
        let record = try read(item)
        let folder = try group(item.groupID).folder()
        _ = try await folder.setTrash(id: record.id, previous: record.revision, trash: true)
        await library.poll()
    }
}
