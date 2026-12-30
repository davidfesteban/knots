import Foundation

@main enum Smoke {
    @MainActor static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await testOnboarding(dir)
        try await testShortcuts(dir)
        try await testExistingLibrary(dir)
        testUndoBoundaries()
        try await testWriting(dir)
        try await testProseAndUndo(dir)
        try await testGroups(dir)
        try await testExternalImport(dir)
        try await testOrderAndSync(dir)
        try await testInteractions(dir)
        testSmartTable()
        try await testMoveAndDrafts(dir)
        let folder = Folder(dir)
        let restored = try Folder.restore(folder.bookmark())
        precondition(restored.name == folder.name)
        try await exercise(restored)
        if let model = ProcessInfo.processInfo.environment["KNOTS_TEST_MODEL"] {
            let client = SushiClient(port: UInt16(model)!)
            let models = try await client.models()
            precondition(models == ["test", "cold"])
            let service = WritingService(sushi: client)
            let answer = try await service.generate(
                "Shorten", document: "Test document", provider: .sushi, model: "test")
            precondition(answer == "Short version")
            do {
                _ = try await client.ask(prompt: "Shorten", source: "Test document", model: "redirect")
                fatalError("Followed a redirect")
            } catch Issue.message(let message) { precondition(message.contains("307")) }
            print("Local model discovery, editing and redirect refusal passed")
        }
        let external = "# My note\n\n## Section\n  - **Rich**\n"
        let special = Page(file: "different.board.md", content: external)
        precondition(special.raw && special.source == external)
        let raw = Page(file: "file.md", content: "Raw text\r\n")
        precondition(raw.raw && raw.source == "Raw text\r\n")
        let symlink = dir.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(
            at: symlink, withDestinationURL: dir.appendingPathComponent("travel.list.md"))
        let docs = try await folder.read()
        precondition(docs.count == 3)
        print("Local Markdown, board moves, conflict handling and external files passed")
    }

    @MainActor static func testOnboarding(_ root: URL) async throws {
        let suite = "knots-onboarding-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let lib = Library(defaults: prefs)
        let personal = root.appendingPathComponent("Knots", isDirectory: true)
        try FileManager.default.createDirectory(at: personal, withIntermediateDirectories: true)
        await lib.choose(personal, makeDefault: true, examples: true)
        precondition(lib.problem == nil && lib.pages.count == 4)
        let home = lib.groups[0]
        var note = lib.current!
        note.title = "My edited example"
        lib.update(note)
        let extra = root.appendingPathComponent("Second")
        try FileManager.default.createDirectory(at: extra, withIntermediateDirectories: false)
        try await lib.attach(extra, makeDefault: false, examples: false)
        precondition(lib.groups.count == 2 && lib.pages.isEmpty)
        let travel = lib.groups[1]
        precondition(home.name == "Knots" && travel.name == "Second")
        do {
            try await lib.attach(extra, makeDefault: false, examples: false)
            fatalError("Duplicate group")
        } catch {}
        await lib.select(home)
        try await lib.addExamples()
        precondition(lib.activeID == home.id)
        precondition(lib.pages.count == 4 && lib.pages.contains(where: { $0.title == note.title }))
        let restarted = Library(defaults: prefs)
        await restarted.start()
        precondition(restarted.activeID == home.id && restarted.pages.count == 4)
        precondition(restarted.groups[1].name == "Second")
        await restarted.select(travel)
        restarted.create(.note)
        var new = restarted.current!
        new.title = "Trash"
        restarted.update(new)
        await restarted.discard(new)
        let preview = try await restarted.removalPreview(travel)
        precondition(preview.count == 1 && preview.owned)
        try await restarted.remove(travel, erase: preview)
        precondition(restarted.activeID == home.id && restarted.groups.count == 1)
        let empty = try await Folder(extra).trashContents()
        precondition(empty.isEmpty)
        let snapshot = try await restarted.removalPreview(home)
        try "Private".write(
            to: root.appendingPathComponent("Knots/unrelated.md"), atomically: true, encoding: .utf8)
        do {
            try await restarted.remove(home, erase: snapshot)
            fatalError("Changed group deleted")
        } catch {}
        try await restarted.remove(home)
        precondition(restarted.home == nil && restarted.shelf == nil)
        let intact = try await Folder(root.appendingPathComponent("Knots")).read()
        precondition(intact.count == 5)
        print("Onboarding, example edits, group removal, detach and preservation passed")
    }

    @MainActor static func testExistingLibrary(_ root: URL) async throws {
        let suite = "knots-migration-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let url = root.appendingPathComponent("Existing", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let bookmark = try Folder(url).bookmark()
        prefs.set(bookmark, forKey: "folder")
        let legacy = Library(defaults: prefs)
        await legacy.start()
        precondition(legacy.active?.name == "Existing")
        let id = UUID()
        let retired = UUID()
        let data = try JSONSerialization.data(withJSONObject: [
            ["id": retired.uuidString, "name": "Former server"],
            ["id": id.uuidString, "name": "Local", "bookmark": bookmark.base64EncodedString()],
        ])
        prefs.set(data, forKey: "groups.v1")
        prefs.set(retired.uuidString, forKey: "defaultGroup")
        let library = Library(defaults: prefs)
        await library.start()
        precondition(library.groups.count == 1 && library.activeID == id && library.defaultID == id)
        precondition(library.active?.name == url.lastPathComponent)
        library.create(.list)
        var list = library.current!
        list.title = "Trip"
        list.rows = [Row(text: "Train", checked: true), Row(text: "Hotel")]
        library.update(list)
        library.copyAsBoard()
        let board = library.current!
        precondition(board.kind == .board && board.lanes[2].cards.first?.text == "Train")
        list.rows[1].text = "Changed after copying"
        library.update(list)
        await library.flushAll()
        let reopened = Library(defaults: prefs)
        await reopened.start()
        precondition(reopened.pages.count == 2 && reopened.activeID == id)
        precondition(reopened.pages.first { $0.id == board.id }?.lanes.first?.cards.first?.text == "Hotel")
        precondition(reopened.pages.first { $0.id == list.id }?.source == list.source)
        print("Older bookmarks, folder selection and independent board copies passed")
    }

    static func testUndoBoundaries() {
        var history = EditHistory()
        var page = Page(.note, title: "Test")
        for index in 0..<42 {
            let previous = page
            page.text.append("x")
            history.record(from: previous, to: page, isolated: false, at: Double(index))
        }
        let other = Page(.note, title: "Second")
        var changed = other
        changed.text = "Edited"
        history.record(from: other, to: changed, isolated: true, at: 43)
        for _ in 0..<39 { page = history.undo(page)! }
        precondition(page.text == "xxx" && !history.canUndo(page))
        precondition(history.undo(changed)?.source == other.source)
        print("Undo limit, typing intervals and independent documents passed")
    }

    @MainActor static func testMoveAndDrafts(_ root: URL) async throws {
        let suite = "knots-move-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let lib = Library(defaults: prefs)
        let input = root.appendingPathComponent("From")
        let output = root.appendingPathComponent("To")
        for url in [output, input] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            try await lib.attach(url, makeDefault: false, examples: false)
        }
        let to = lib.groups[0].id
        let from = lib.groups[1].id
        let source = Folder(input)
        let target = Folder(output)
        for kind in Kind.allCases {
            lib.create(kind)
            var draft = lib.current!
            draft.title = "Transient"
            lib.update(draft)
            draft.title = "  "
            lib.update(draft)
            precondition(lib.visible.isEmpty && lib.dirty.isEmpty)
            await lib.flushAll()
            lib.closeDraft(draft.id)
            let files = try await source.read()
            precondition(lib.pages.isEmpty && files.isEmpty)
        }

        for kind in Kind.allCases {
            lib.create(kind)
            var page = lib.current!
            switch kind {
            case .note: page.text = "A title is optional"
            case .list: page.rows = [Row(text: "To do"), Row(text: "Finished", checked: true)]
            case .board:
                page.lanes[2].cards = [Row(text: "Finished")]
                precondition(page.lanes.filter(\.isDone).count == 1)
            }
            lib.update(page)
            try await lib.move(page.id, from: from, to: to)
            let moved = try target.document(page.id, inTrash: false)
            let remaining = try await source.read()
            precondition(remaining.isEmpty && moved.content == page.source && lib.pages.isEmpty)
        }

        let original = try await source.save(id: "Same.md", content: "# Source\n\nBody", previous: nil)
        let twin = try await target.save(id: "Same.md", content: "# Other\n\nDifferent", previous: nil)
        await lib.refresh()
        do {
            try await lib.move(original.id, from: from, to: to)
            fatalError("Overwrote a file in the other group")
        } catch {}
        let kept = try target.document(twin.id, inTrash: false)
        precondition(kept.content == twin.content && lib.current?.title == "Source")
        _ = try await target.setTrash(id: twin.id, previous: twin.revision, trash: true)
        let newer = try await source.save(
            id: original.id, content: "# New\n\nEdited", previous: original.revision)
        do {
            try await lib.move(original.id, from: from, to: to)
            fatalError("Moved an externally changed file")
        } catch {}
        let current = try source.document(newer.id, inTrash: false)
        precondition(current.content == newer.content)
        await lib.refresh()
        try await lib.move(newer.id, from: from, to: to)
        await lib.select(lib.groups[0])
        precondition(lib.pages.count == 4 && lib.active?.name == "To")
        do {
            try await lib.move(newer.id, from: from, to: to)
            fatalError("Accepted a drag from an inactive group")
        } catch {}
        print("Blank drafts, three document moves, pending saves, collisions and stale drags passed")
    }

    @MainActor static func testExternalImport(_ root: URL) async throws {
        let url = root.appendingPathComponent("import")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let lib = Library()
        try await lib.open(Folder(url))
        lib.create(.note)
        let draft = lib.current!
        let external = Folder(url)
        for i in 1...12 {
            _ = try await external.save(
                id: "Batch \(i).list.md", content: "# List \(i)\n\n- [ ] Item\n", previous: nil)
        }
        // No manual refresh. The active untitled draft must remain selected.
        for _ in 0..<60 where lib.pages.count != 13 {
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(lib.pages.count == 13 && lib.selected == draft.id)
        precondition(lib.pages.filter { $0.kind == .list }.count == 12)
        await lib.refresh()
        precondition(lib.current?.id == draft.id)
        var edited = draft
        edited.text = "Local edit"
        lib.update(edited)
        let note = try await external.save(id: "New.md", content: "# Outside\n\nNew", previous: nil)
        await lib.poll()
        precondition(lib.pages.count == 14 && lib.current?.text == edited.text)
        await lib.flushAll()
        precondition(lib.dirty.isEmpty)
        lib.selected = note.id
        _ = try await external.save(id: note.id, content: "# Outside\n\nUpdated", previous: note.revision)
        for _ in 0..<60 where lib.current?.text != "Updated" {
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(lib.current?.text == "Updated")
        print("Live batch import, selected draft and external document edit passed")
    }

    @MainActor static func testGroups(_ dir: URL) async throws {
        let suite = "knots-smoke-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let folders = [dir.appendingPathComponent("alpha"), dir.appendingPathComponent("beta")]
        for url in folders {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            try ("# " + url.lastPathComponent + "\n\nTest").write(
                to: url.appendingPathComponent("same.md"), atomically: true, encoding: .utf8)
        }
        let lib = Library(defaults: prefs)
        await lib.choose(folders[0])
        await lib.choose(folders[1], makeDefault: true)
        precondition(lib.problem == nil && lib.groups.count == 2 && lib.current?.title == "beta")
        await lib.select(lib.groups[0])
        precondition(lib.current?.title == "alpha")
        await lib.discard(lib.current!)
        precondition(lib.pages.isEmpty && lib.removed != nil)
        let reopened = Library(defaults: prefs)
        await reopened.start()
        precondition(reopened.current?.title == "beta")
        try await reopened.loadTrash()
        precondition(reopened.trash.isEmpty)
        await reopened.select(reopened.groups[0])
        try await reopened.loadTrash()
        precondition(reopened.trash.count == 1 && reopened.pages.isEmpty)
        let original = folders[0].appendingPathComponent("same.md")
        try "Later".write(to: original, atomically: true, encoding: .utf8)
        do {
            try await reopened.restore(reopened.trash[0])
            fatalError("Restore overwrote a file")
        } catch {}
        try FileManager.default.removeItem(at: original)
        try await reopened.restore(reopened.trash[0])
        precondition(reopened.current?.title == "alpha")
        try "Concurrent change".write(to: original, atomically: true, encoding: .utf8)
        await reopened.discard(reopened.current!)
        precondition(reopened.problem != nil && reopened.pages.count == 1)
        let text = try String(contentsOf: original, encoding: .utf8)
        precondition(text == "Concurrent change")
        await reopened.poll()
        precondition(reopened.current?.source == text)
        var draft = reopened.current!
        draft.text = "Local unsaved draft"
        reopened.update(draft)
        try "Updated by an agent".write(to: original, atomically: true, encoding: .utf8)
        await reopened.poll()
        precondition(reopened.current?.source == draft.source)
        await reopened.flushAll()
        precondition(reopened.dirty.contains(draft.id))
        let remote = try String(contentsOf: original, encoding: .utf8)
        precondition(remote == "Updated by an agent")
        print("Group default, duplicate names, trash after relaunch and conflicting edits passed")
    }

    static func exercise(_ shelf: Shelf) async throws {
        var list = Page(.list, title: "旅行 🗺")
        list.id = "travel.list.md"
        list.rows = [Row(text: "train", checked: true), Row(text: "hotel")]
        let converted = list.asBoard()
        precondition(
            converted.lanes[2].cards.first?.text == "train" && converted.lanes[0].cards.first?.text == "hotel"
        )
        var note = Page(.note, title: "Weekend")
        note.text = "A paragraph\n\n- more text\n"
        var board = Page(.board, title: "Road trip")
        let card = Row(text: "Lagos")
        board.lanes[0].cards.append(card)
        board.move(card.id, to: board.lanes[1].id)
        for page in [board, note, list] {
            let saved = try await shelf.save(id: page.id, content: page.source, previous: nil)
            let data = try await shelf.read()
            let record = data.first { $0.id == page.id }!
            let decoded = Page(file: record.id, content: record.content)
            precondition(!decoded.raw && decoded.kind == page.kind && decoded.source == page.source)
            if page.kind == .board { precondition(decoded.lanes[1].cards.first?.text == "Lagos") }
            if page.kind == .list { precondition(decoded.done == 1) }
            let changed = page.source.replacingOccurrences(of: "# " + page.title, with: "# Changed")
            _ = try await shelf.save(id: page.id, content: changed, previous: saved.revision)
            do {
                _ = try await shelf.save(id: page.id, content: "wrong", previous: saved.revision)
                fatalError("Stale revision accepted")
            } catch Issue.message(let message) { precondition(message == conflict.localizedDescription) }
        }
    }
}

extension Smoke {
    @MainActor static func testWriting(_ root: URL) async throws {
        let start = "🧵 Spool\nSecond line"
        let words = (start as NSString).range(of: "Spool")
        let bold = FormatAction.bold.apply(start, selection: words)
        precondition(bold.0 == "🧵 **Spool**\nSecond line")
        precondition(FormatAction.bold.apply(bold.0, selection: bold.1).0 == start)
        let h = FormatAction.heading.apply(start, selection: words)
        precondition(h.0 == "## 🧵 Spool\nSecond line")
        let sub = FormatAction.subheading.apply(h.0, selection: h.1)
        precondition(sub.0 == "### 🧵 Spool\nSecond line")
        precondition(FormatAction.body.apply(sub.0, selection: sub.1).0 == start)
        var table = NotePart(kind: .table)
        table.grid.rows = [
            ["A | B", "5"], ["🪢", "=B1*2"], ["All", "=SUM(B1:B2)"], ["Half", "=(B3-1)/2"],
            ["Mean", "=AVG(B1:B2)"],
        ]
        precondition(table.grid.values().map { $0[1] } == ["5", "10", "15", "7", "7.5"])
        table.grid.rows[0][1] = "7"
        precondition(table.grid.values()[2][1] == "21")
        var invalid = Grid()
        invalid.rows = [["=B1", "=A1"], ["=B2/0", "=1/0"], ["=D3", "=SUM(A1:B999999999999999999999)"]]
        precondition(invalid.values().flatMap { $0 }.allSatisfy { $0 == "#ERR" })
        let chart = NotePart(kind: .chart, table: table.id, style: "line")
        let diagram = NotePart(kind: .diagram, steps: ["A & B", "He said \"OK\"", "x | y"])
        let code = NotePart(kind: .code, text: "let value = \"abc\"\n// nested ```\n")
        let blocks = [table, chart, diagram, code]
        let source = start + blocks.map(\.markdown).joined() + "\n\nend"
        let parsed = NotePart.parse(source)
        precondition(parsed.filter { $0.kind != .prose } == blocks)
        precondition(parsed.map(\.markdown).joined() == source)
        let edited = source.replacingOccurrences(of: "---", with: ":--")
        precondition(NotePart.parse(edited).map(\.markdown).joined() == edited)
        let folder = root.appendingPathComponent("writing")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let lib = Library()
        try await lib.open(Folder(folder))
        lib.create(.note)
        var note = lib.current!
        note.title = "Test"
        note.text = source
        lib.update(note)
        try await Task.sleep(for: .milliseconds(700))
        precondition(lib.dirty.isEmpty)
        let reopened = Library()
        try await reopened.open(Folder(folder))
        precondition(reopened.current?.text == source)
        precondition(NotePart.parse(reopened.current!.text).filter { $0.kind != .prose } == blocks)
        print("Formatting, formulas, linked charts, code, diagrams and autosave passed")
    }
}

extension Smoke {
    @MainActor static func testProseAndUndo(_ root: URL) async throws {
        let first = "## Heading\n### Subheading\nI like **🧵 Knots**."
        let prose = Prose(first)
        precondition(prose.text == "Heading\nSubheading\nI like 🧵 Knots.")
        let visible = (prose.text as NSString).range(of: "🧵 Knots")
        precondition((first as NSString).substring(with: prose.markdown(visible)) == "🧵 Knots")
        precondition(prose.visible(prose.markdown(visible)) == visible)
        let changed = prose.replacing(visible, with: "writing")
        precondition(changed.0.hasSuffix("I like **writing**."))
        let changedAgain = Prose(changed.0).updated(
            to: "Heading\nSubheading\nI like writing more.", caret: 38)
        precondition(Prose(changedAgain.0).text == "Heading\nSubheading\nI like writing more.")
        let last = prose.replacing(visible, with: "")
        precondition(last.0.hasSuffix("I like ."))
        precondition(Prose("## ").updated(to: "A", caret: 1).0 == "## A")
        precondition(Prose("**X**\nA").updated(to: "X\nB", caret: 3).0 == "**X**\nB")
        precondition(Prose("**abc**!").updated(to: "aBc!", caret: 2).0 == "**aBc**!")
        let folder = root.appendingPathComponent("undo")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let lib = Library()
        try await lib.open(Folder(folder))
        lib.create(.note)
        var page = lib.current!
        page.text = first
        page.title = "Test"
        lib.update(page)
        await lib.flushAll()
        let ai = "# Test\n\nRewritten"
        try lib.applyEdit(ai, original: page, group: lib.activeID)
        await lib.flushAll()
        precondition(lib.current?.text == "Rewritten" && lib.canUndo(lib.current!))
        do {
            try lib.applyEdit("# Test\n\nOld", original: page, group: lib.activeID)
            fatalError("Stale edit accepted")
        } catch {}
        lib.undoEdit(page.id)
        await lib.flushAll()
        let saved = try await Folder(folder).read()
        precondition(saved.first?.content == page.source && lib.dirty.isEmpty)
        for char in "Fox" {
            page.text.append(char)
            lib.update(page)
        }
        lib.undoEdit(page.id)
        precondition(lib.current?.text == first)
        await lib.flushAll()
        try await lib.open(Folder(folder))
        precondition(!lib.canUndo(lib.current!))
        print("Rendered prose, selection mapping, grouped undo, reviewed AI edits and stale rejection passed")
    }
}
