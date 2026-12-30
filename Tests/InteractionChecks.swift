import Foundation

extension Smoke {
    @MainActor static func testInteractions(_ dir: URL) async throws {
        let suite = "knots-move-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = Library(defaults: defaults)
        let a = dir.appending(path: "CutSource")
        let b = dir.appending(path: "PasteDestination")
        for path in [a, b] {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
            try await library.attach(path, makeDefault: false, examples: false)
        }
        let source = library.groups[0]
        let destination = library.groups[1]
        await library.select(source)
        library.create(.list)
        var page = library.current!
        page.title = "Checklist"
        page.rows = [Row(text: "Keep"), Row(text: "Move"), Row(text: "")]
        library.update(page)
        await library.flushAll()
        page.rows[1].text = ""
        library.update(page)
        await library.select(destination)
        let item = try Folder(a).document(page.id, inTrash: false)
        let reopened = Page(file: page.id, content: item.content)
        precondition(reopened.rows.map(\.text) == ["Keep", ""])
        precondition(library.problem == nil && library.dirty.isEmpty)
        for kind in Kind.allCases {
            await library.select(source)
            library.create(kind)
            var moving = library.current!
            moving.title = "Pending " + kind.name
            library.update(moving)
            await library.cut(moving.id)
            precondition(library.cutDocument?.id == moving.id)
            await library.select(destination)
            await library.pasteDocument()
            precondition(library.problem == nil && library.cutDocument == nil)
            precondition(library.current?.source == moving.source)
            precondition(!FileManager.default.fileExists(atPath: a.appending(path: moving.id).path))
            let moved = try Folder(b).document(moving.id, inTrash: false)
            precondition(moved.content == moving.source)
            await library.select(source)
            precondition(!library.pages.contains { $0.id == moving.id } && library.dirty.isEmpty)
        }
        await library.cut(page.id)
        await library.select(destination)
        let original = try Folder(a).document(page.id, inTrash: false)
        let edited = try await Folder(a).save(
            id: page.id, content: "# Other device\n\n- [ ] Keep\n", previous: original.revision)
        await library.pasteDocument()
        let preserved = try Folder(a).document(page.id, inTrash: false)
        precondition(library.problem != nil && preserved.content == edited.content)
        precondition(!FileManager.default.fileExists(atPath: b.appending(path: page.id).path))
        library.cancelCut()
        let retry = try await Folder(a).save(
            id: page.id, content: edited.content, previous: original.revision)
        precondition(retry.revision == edited.revision)
        let prose = Prose("## Heading\nBody")
        let cut = prose.updated(to: "\nBody", caret: 0)
        precondition(cut.0 == "\nBody")
        var sync = FolderSync(cloud: true)
        sync.inspect(
            name: "First", current: true, uploaded: true, sending: false, uploadError: "Stale error",
            downloadError: "Old")
        precondition(sync.label == "Uploaded to iCloud" && sync.detail == nil)
        sync.inspect(
            name: "Second", current: true, uploaded: false, sending: false, uploadError: "Paused",
            downloadError: nil)
        precondition(
            sync.pending && sync.detail?.contains("Second") == true && sync.label != "Uploaded to iCloud")
        print("Cut, paste, switched groups, stale moves, idempotent writes and iCloud state passed")
    }

    static func testSmartTable() {
        var table = Grid(
            titles: ["Cost", "Annual", "Monthly"],
            rows: [["One", "120", "=B1/12"], ["Two", "240", "=B2/12"]])
        table.setSummary(.sum)
        precondition(table.values().last == ["Total", "360", "30"])
        table.addRow()
        precondition(table.rows[2][2] == "=B3/12")
        table.rows[2][1] = "60"
        precondition(table.values().last == ["Total", "420", "35"])
        table.setSummary(.average)
        precondition(table.values().last == ["Average", "140", "11.66666667"])
        table.setSummary(.count)
        table.rows[0][1] = ""
        precondition(table.values().last?[1] == "2")
        table.setSummary(nil)
        precondition(table.rows.count == 3 && table.dataCount == 3)
        table.rows[2][2] = "=SUM(B1:B3)"
        table.addRow()
        precondition(table.rows[3][2].isEmpty)
        table.setSummary(.max)
        let block = NotePart(kind: .table, grid: table)
        let saved = NotePart.parse(block.markdown).first { $0.kind == .table }
        precondition(saved?.grid == table && saved?.grid.summary == .max)
        print("Summary formulas, blank values, fill down, row insertion and table round-trip passed")
    }
}
