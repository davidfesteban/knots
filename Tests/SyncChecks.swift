import Foundation

extension Smoke {
    @MainActor static func testOrderAndSync(_ root: URL) async throws {
        let dir = root.appending(path: "Sync", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        let suite = "knots-sync-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Library(defaults: defaults)
        let second = Library(defaults: defaults)
        let folder = Folder(dir)
        try await first.open(folder)
        first.saveTranscript(" \n ", title: "")
        precondition(first.pages.isEmpty)
        first.saveTranscript("A voice note", title: "Test")
        for kind in Kind.allCases {
            first.create(kind)
            var page = first.current!
            page.title = "My " + kind.name
            first.update(page)
        }
        await first.flushAll()
        precondition(first.dirty.isEmpty)
        let original = try await folder.read()
        precondition(original.count == 4 && original.contains { $0.content == "# Test\n\nA voice note" })
        let initial = first.pages.map(\.id)
        let orderFile = dir.appending(path: DocumentOrder.filename)
        precondition(!FileManager.default.fileExists(atPath: orderFile.path))
        await first.reorder(initial[0], onto: initial[3], in: first.workspace)
        let sorted = Array(initial.dropFirst()) + [initial[0]]
        precondition(first.pages.map(\.id) == sorted)
        try await second.open(Folder(dir))
        precondition(second.pages.map(\.id) == sorted)
        let unchanged = try await folder.read()
        precondition(original == unchanged)
        let oldOrder = second.order
        first.filter = .note
        let notes = first.visible.map(\.id)
        await first.reorder(notes[1], onto: notes[0], in: first.workspace)
        await second.refresh()
        precondition(second.visible.map(\.id) == first.pages.map(\.id))
        precondition(first.visible.map(\.id) == Array(notes.reversed()))
        precondition(first.pages.first?.id == sorted.first && first.pages.last?.id == sorted.last)
        do {
            try await folder.saveOrder(DocumentOrder([]), replacing: oldOrder)
            fatalError("Overwrote a newer order")
        } catch {}
        let ticket = second.workspace
        try await second.open(folder)
        let stable = second.pages.map(\.id)
        await second.reorder(stable[0], onto: stable[2], in: ticket)
        precondition(second.pages.map(\.id) == stable)

        // One unreadable file must not hide an unrelated in-place edit or remove the open page.
        let id = notes[0]
        second.selected = id
        let before = second.current
        let file = dir.appending(path: id)
        try Data([0xff, 0xfe, 0xff]).write(to: file, options: .atomic)
        let other = notes[1]
        try Data("# Outside\n\nChanged".utf8).write(to: dir.appending(path: other), options: .atomic)
        await second.refresh()
        precondition(second.sync.error != nil && second.current == before)
        precondition(second.pages.first(where: { $0.id == other })?.text == "Changed")
        do {
            _ = try await folder.read()
            fatalError("Incomplete snapshot passed a strict read")
        } catch {}
        try Data("# New title\n\nBack online".utf8).write(to: file, options: .atomic)
        await second.refresh()
        precondition(second.sync.error == nil && second.current?.text == "Back online")
        precondition(second.pages.map(\.id) == stable)
        await second.recentFirst(in: second.workspace)
        precondition(second.order?.ids.isEmpty == true)
        let reserved = Data("foreign data".utf8)
        try reserved.write(to: orderFile, options: .atomic)
        await second.refresh()
        await second.reorder(stable[0], onto: stable[1], in: second.workspace)
        let bytes = try Data(contentsOf: orderFile)
        precondition(bytes == reserved && second.pages.count == 4)
        do {
            try ModelFiles.verify(orderFile, digest: ModelFiles.assets[0].digest)
            fatalError("Accepted invalid model data")
        } catch {}
        print(
            "Manual order, cross-window refresh, filtered moves, voice drafts, partial reads, conflicts and model verification passed"
        )
    }
}
