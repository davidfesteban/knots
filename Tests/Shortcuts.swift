import AppIntents
import Foundation

extension Smoke {
    @MainActor static func testShortcuts(_ root: URL) async throws {
        let suite = "knots-shortcuts-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = Library(defaults: defaults)
        let service = ShortcutLibrary(store: GroupStore(defaults: defaults), library: library)

        for name in ["Home", "Away"] {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try "# Journal\n\n\(name)".write(
                to: folder.appendingPathComponent("same.md"), atomically: true, encoding: .utf8)
            await library.choose(folder, name: name, makeDefault: name == "Home", examples: name == "Away")
        }

        let journals = try await service.search("journal")
        precondition(journals.count == 2 && journals[0].id != journals[1].id)
        let resolved = try service.resolve([journals[1].id])
        precondition(resolved.first?.groupName == "Away")

        let create = CreateKnotsNote()
        create.library = service
        create.name = "Packing"
        create.body = "Bring a charger"
        let newNote = try await create.perform().value!
        precondition(newNote.groupName == "Home")
        let search = SearchKnots()
        search.library = service
        search.query = "charger"
        let hits = try await search.perform().value!
        precondition(hits.map(\.id) == [newNote.id])
        let read = ReadKnotsDocument()
        read.library = service
        read.document = newNote
        let original = try await read.perform().value!
        precondition(original == "# Packing\n\nBring a charger")
        try await service.update(newNote, text: "Pack two chargers", original: original)
        let revised = try service.resolve([newNote.id])[0]
        let result = try service.read(revised)
        precondition(result.content == "# Packing\n\nPack two chargers")
        do {
            try await service.update(revised, text: "Lost update", original: original)
            fatalError("Replaced a document after it changed")
        } catch Issue.message {}
        do {
            try await service.trash(newNote)
            fatalError("Stale trash accepted")
        } catch Issue.message {}

        let add = AddKnotsItem()
        add.library = service
        add.list = try await service.search("", kind: .list)[0]
        add.task = "Beans"
        _ = try await add.perform()
        let list = try service.resolve([add.list.id])[0]
        let saved = try service.read(list)
        precondition(saved.content.hasSuffix("- [ ] Beans\n"))
        precondition(library.pages.first { $0.id == list.filename }?.rows.last?.text == "Beans")
        do {
            try await service.update(list, text: "No list format", original: nil)
            fatalError("Changed the document type")
        } catch Issue.message {}

        let move = MoveKnotsCard()
        move.library = service
        move.board = try await service.search("", kind: .board)[0]
        move.card = "Book the night train"
        move.column = "Done"
        _ = try await move.perform()
        let board = try service.resolve([move.board.id])[0]
        let moved = try service.read(board)
        precondition(
            Page(file: board.filename, content: moved.content).lanes.last?.cards.last?.text == move.card)
        let duplicate = moved.content + "- Book the night train\n"
        try await service.update(board, text: duplicate, original: moved.content)
        do {
            try await service.move(try service.resolve([board.id])[0], card: move.card, to: "Doing")
            fatalError("Moved an ambiguous card")
        } catch Issue.message {}

        var pending = library.pages.first { $0.id == list.filename }!
        pending.title = "Local draft"
        library.update(pending)
        do {
            try await service.append(list, task: "Overwrite draft")
            fatalError("Ignored an unsaved draft")
        } catch Issue.message {}
        await library.flushAll()

        try await service.trash(revised)
        let home = try library.home!.folder()
        let trash = try await home.trashContents()
        precondition(trash.first?.content == result.content)
        let away = library.active!
        try await library.remove(away)
        let missing = try service.resolve([board.id])
        precondition(missing.isEmpty)
        do {
            _ = try service.read(board)
            fatalError("Disconnected bookmark still usable")
        } catch Issue.message {}
        print(
            "Shortcut actions, duplicate filenames, original text, drafts, conflicts, Trash and disconnect passed"
        )
    }
}
