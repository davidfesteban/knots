import SwiftUI

@MainActor final class Library: ObservableObject {
    @Published var pages: [Page] = []
    @Published var selected: String?
    @Published var shelf: Shelf?
    @Published var problem: String?
    @Published var dirty = Set<String>()
    @Published var busy = false
    @Published var filter: Kind?
    @Published var query = ""
    @Published var editorOpen = false
    private var revisions: [String: String] = [:]
    private var saving = Set<String>()
    var writing: Bool { !saving.isEmpty }
    private var timers: [String: Task<Void, Never>] = [:]
    var visible: [Page] {
        pages.filter {
            (filter == nil || $0.kind == filter)
                && (query.isEmpty || $0.label.localizedCaseInsensitiveContains(query)
                    || $0.source.localizedCaseInsensitiveContains(query))
        }
    }
    var current: Page? { pages.first { $0.id == selected } }

    private let defaults: UserDefaults
    @Published private(set) var groups: [NotebookGroup] = []
    @Published private(set) var activeID: UUID?
    @Published private(set) var defaultID: UUID?
    @Published var removed: Record?
    @Published var trash: [Record] = []
    var active: NotebookGroup? { groups.first { $0.id == activeID } }
    private var workspace = UUID() { didSet { edits.removeAll() } }
    private struct Edit {
        let before: Page
        var after: String
        var time: TimeInterval
        let typing: Bool
    }
    private var edits: [Edit] = []
    func canUndo(_ page: Page) -> Bool {
        edits.last(where: { $0.before.id == page.id })?.after == page.source
    }
    func undoEdit(_ id: String) {
        guard !busy, let page = current, page.id == id, canUndo(page),
            let i = edits.lastIndex(where: { $0.before.id == id })
        else { return }
        let old = edits.remove(at: i).before
        update(old, record: false)
    }
    func applyEdit(_ source: String, original: Page, group: UUID?) throws {
        guard !busy, group == activeID, let page = current, page.id == original.id,
            page.source.utf8.elementsEqual(original.source.utf8)
        else {
            throw Issue.message("The document changed. Request a new edit.")
        }
        let edited = Page(file: page.id, content: source)
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            source.utf16.count <= 512000, edited.kind == page.kind, edited.raw == page.raw
        else {
            throw Issue.message(
                "The proposed Markdown would change the document format or exceed the size limit.")
        }
        update(edited, isolated: true)
    }
    private var undoTimer: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: "groups.v1") {
            groups = (try? JSONDecoder().decode([NotebookGroup].self, from: data)) ?? []
        } else {
            if let address = defaults.string(forKey: "server") {
                groups.append(NotebookGroup(name: "Cloud", address: address))
            }
            if let data = defaults.data(forKey: "folder") {
                groups.append(
                    NotebookGroup(name: (try? Folder.restore(data).name) ?? "My folder", bookmark: data))
            }
        }
        defaultID =
            groups.first(where: {
                $0.bookmark != nil && $0.id.uuidString == defaults.string(forKey: "defaultGroup")
            })?.id
            ?? groups.first(where: { $0.bookmark != nil })?.id
    }

    private func remember() {
        defaults.set(try? JSONEncoder().encode(groups), forKey: "groups.v1")
        defaults.set(defaultID?.uuidString, forKey: "defaultGroup")
    }
    var home: NotebookGroup? {
        groups.first { $0.id == defaultID && $0.bookmark != nil }
    }

    func setDefault(_ id: UUID) {
        guard groups.contains(where: { $0.id == id && $0.bookmark != nil }) else { return }
        defaultID = id
        remember()
    }

    func rename(_ id: UUID, to title: String) {
        guard let index = groups.firstIndex(where: { $0.id == id }),
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !groups.contains(where: {
                $0.id != id && $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame
            })
        else { return }
        groups[index].name = title
        remember()
    }

    func start() async {
        guard shelf == nil, let home else { return }
        await select(home)
    }

    func select(_ group: NotebookGroup) async {
        guard groups.contains(group) else { return }
        guard home != nil || group.bookmark != nil else {
            problem = "Choose a default local space first."
            return
        }
        do {
            try await flushBeforeSwitch()
            let source = try group.shelf()
            try await open(source)
            activeID = group.id
            if let local = source as? Folder, let i = groups.firstIndex(where: { $0.id == group.id }),
                let data = try? local.bookmark()
            {
                groups[i].bookmark = data
            }
            remember()
        } catch { problem = error.localizedDescription }
    }

    private func flushBeforeSwitch() async throws {
        guard !busy else { throw Issue.message("Another operation is in progress.") }
        while writing { try await Task.sleep(for: .milliseconds(50)) }
        await flushAll()
        guard dirty.isEmpty, !writing else {
            throw Issue.message("Finish saving changes before switching groups.")
        }
    }

    func createLocalHome(name: String, examples: Bool, root: URL? = nil) async {
        do {
            let docs =
                try root
                ?? FileManager.default.url(
                    for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let folder = docs.appendingPathComponent("Knots", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await attach(folder, name: name, makeDefault: true, examples: examples)
        } catch { problem = error.localizedDescription }
    }

    func choose(_ url: URL, name: String = "", makeDefault: Bool = false, examples: Bool = false) async {
        do { try await attach(url, name: name, makeDefault: makeDefault, examples: examples) } catch {
            problem = error.localizedDescription
        }
    }

    private func checkName(_ name: String) throws {
        guard !name.isEmpty,
            !groups.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
        else { throw Issue.message("Give this group a unique name.") }
    }

    func attach(_ url: URL, name: String, makeDefault: Bool, examples: Bool) async throws {
        try await flushBeforeSwitch()
        let folder = Folder(url)
        let data = try folder.bookmark()
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
        for existing in groups {
            guard let bookmark = existing.bookmark, let saved = try? Folder.restore(bookmark) else {
                continue
            }
            if saved.url.resolvingSymlinksInPath().standardizedFileURL.path == canonical {
                throw Issue.message(
                    "That folder is already linked to “\(existing.name)”. Open it from Groups.")
            }
        }
        let label = name.isEmpty ? folder.name : name
        try checkName(label)
        let group = NotebookGroup(name: label, bookmark: data)
        try await open(folder, examples: examples)
        register(group, defaulting: makeDefault)
    }

    func connect(address: String, key: String, token: String, name: String, upload: Bool = false) async throws
    {
        guard home != nil else { throw Issue.message("Set up your local space first.") }
        try await flushBeforeSwitch()
        guard validGroup(key) else { throw Issue.message("Invalid cloud group ID.") }
        let base = try endpoint(address)
        let secret = token.isEmpty ? try Vault.get("sync:" + address) : token
        let online = Online(base: base, token: secret, group: key)
        guard
            !groups.contains(where: {
                $0.address.flatMap { URL(string: $0) }?.absoluteString.trimmingCharacters(
                    in: CharacterSet(charactersIn: "/"))
                    == base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    && $0.key == key
            })
        else {
            throw Issue.message("This cloud group is already attached.")
        }
        try checkName(name)
        let group = NotebookGroup(name: name, address: address, key: key)
        try await open(
            online, copyFolder: upload,
            beforeSwitch: {
                if !token.isEmpty { try Vault.set("sync:" + address, secret) }
            })
        register(group, defaulting: false)
    }

    private func register(_ group: NotebookGroup, defaulting: Bool) {
        groups.append(group)
        activeID = group.id
        if group.bookmark != nil && (defaulting || home == nil) { defaultID = group.id }
        remember()
    }

    func removalPreview(_ group: NotebookGroup) async throws -> GroupContents {
        try await flushBeforeSwitch()
        return try await GroupContents.read(group, from: group.shelf())
    }

    func remove(_ group: NotebookGroup, erase contents: GroupContents? = nil) async throws {
        try await flushBeforeSwitch()
        guard groups.contains(group) else { throw Issue.message("This group changed. Try again.") }
        if let contents {
            guard contents.group == group else { throw Issue.message("Check the group before deleting.") }
            busy = true
            defer { busy = false }
            let storage = try group.shelf()
            do {
                if let folder = storage as? Folder {
                    try await folder.erase(contents)
                } else if let server = storage as? Online {
                    try await server.erase(contents)
                } else {
                    throw Issue.message("Unknown storage.")
                }
            } catch {
                if activeID == group.id, let records = try? await storage.read() { apply(records) }
                throw error
            }
        }
        groups.removeAll { $0.id == group.id }
        if group.id == defaultID { defaultID = groups.first(where: { $0.bookmark != nil })?.id }
        remember()
        if activeID == group.id || home == nil {
            workspace = UUID()
            activeID = nil
            selected = nil
            shelf = nil
            pages = []
            trash = []
            removed = nil
            revisions = [:]
            editorOpen = false
            disconnected = false
            if let home { await select(home) }
        }
    }

    func addExamples() async throws {
        guard let folder = shelf as? Folder else { throw Issue.message("Choose a local group first.") }
        try await flushBeforeSwitch()
        try await open(folder, examples: true)
    }

    func discard(_ page: Page) async {
        guard !busy, pages.contains(where: { $0.id == page.id }) else { return }
        busy = true
        defer { busy = false }
        let id = page.id
        while saving.contains(id) { do { try await Task.sleep(for: .milliseconds(50)) } catch { return } }
        if dirty.contains(id) { await flush(id) }
        guard !dirty.contains(id), let latest = pages.first(where: { $0.id == id }) else { return }
        do {
            let item: Record
            if let shelf, let revision = revisions[id] {
                item = try await shelf.setTrash(id: id, previous: revision, trash: true)
            } else {
                item = Record(
                    id: id, content: latest.source, revision: "", modified: Date().timeIntervalSince1970)
            }
            edits.removeAll { $0.before.id == id }
            trash.insert(item, at: 0)
            removed = item
            undoTimer?.cancel()
            undoTimer = Task {
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                removed = nil
            }
            timers.removeValue(forKey: id)?.cancel()
            revisions.removeValue(forKey: id)
            pages.removeAll { $0.id == id }
            if selected == id {
                selected = pages.first?.id
                editorOpen = false
            }
        } catch { problem = error.localizedDescription }
    }

    func loadTrash() async throws {
        let ticket = workspace
        if let shelf {
            let entries = try await shelf.trashContents()
            if ticket == workspace { trash = entries }
        }
    }

    func restore(_ item: Record) async throws {
        guard !busy, !pages.contains(where: { $0.id == item.id }) else {
            throw Issue.message("A document with this name is already open.")
        }
        busy = true
        defer { busy = false }
        guard trash.contains(item) else { throw Issue.message("Refresh Trash and try again.") }
        var saved = item
        if let shelf {
            saved =
                item.revision.isEmpty
                ? try await shelf.save(id: item.id, content: item.content, previous: nil)
                : try await shelf.setTrash(id: item.id, previous: item.revision, trash: false)
            revisions[item.id] = saved.revision
        }
        trash.removeAll { $0.id == item.id }
        if removed?.id == item.id { removed = nil }
        pages.insert(Page(file: saved.id, content: saved.content), at: 0)
        query = ""
        filter = nil
        selected = saved.id
    }

    func open(
        _ source: Shelf, copyFolder: Bool = false, examples: Bool = false,
        beforeSwitch: () throws -> Void = {}
    ) async throws {
        guard !busy, dirty.isEmpty else {
            throw Issue.message("Finish saving changes before switching workspaces.")
        }
        busy = true
        defer { busy = false }
        var records = try await source.read()
        if examples, source is Folder {
            let trash = try await source.trashContents()
            for (index, page) in Self.examples().enumerated() {
                let id = "Knots Example " + String(index + 1) + page.kind.suffix
                if !(records + trash).contains(where: { $0.id == id }) {
                    records.append(try await source.save(id: id, content: page.source, previous: nil))
                }
            }
        }
        if copyFolder, source is Online, let folder = shelf as? Folder {
            let originals = try await folder.read()
            let remote = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.content) })
            for item in originals {
                guard
                    item.id.range(of: "^[a-zA-Z0-9][a-zA-Z0-9 _.-]{0,184}\\.md$", options: .regularExpression)
                        != nil,
                    item.content.utf16.count <= 512000
                else {
                    throw Issue.message("Unsupported online file size or name: " + item.id)
                }
                if let existing = remote[item.id], !existing.utf8.elementsEqual(item.content.utf8) {
                    throw conflict
                }
            }
            for item in originals where remote[item.id] == nil {
                _ = try await source.save(id: item.id, content: item.content, previous: nil)
            }
            records = try await source.read()
        }
        try beforeSwitch()
        workspace = UUID()
        timers.values.forEach { $0.cancel() }
        timers = [:]
        selected = nil
        editorOpen = false
        removed = nil
        trash = []
        apply(records)
        disconnected = false
        shelf = source
        filter = nil
        query = ""
    }

    private func apply(_ records: [Record]) {
        let old = pages
        let incoming = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.revision) })
        edits.removeAll { revisions[$0.before.id] != incoming[$0.before.id] }
        pages = records.map { item in
            if let prior = old.first(where: { $0.id == item.id }),
                prior.source.utf8.elementsEqual(item.content.utf8)
            {
                return prior
            }
            return Page(file: item.id, content: item.content)
        }
        revisions = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.revision) })
        if current == nil {
            selected = pages.first?.id
            editorOpen = false
        }
    }

    @Published var disconnected = false
    private var reading = false
    func poll() async {
        guard !busy, !reading, dirty.isEmpty, let source = shelf as? Online,
            pages.allSatisfy({ revisions[$0.id] != nil })
        else { return }
        let ticket = workspace
        let before = revisions
        reading = true
        defer { reading = false }
        let snapshot = try? await source.read()
        guard ticket == workspace, let now = shelf as? Online,
            now.base == source.base && now.token == source.token
        else { return }
        disconnected = snapshot == nil
        guard let docs = snapshot,
            !busy, dirty.isEmpty, before == revisions, source.base == now.base, source.token == now.token,
            pages.allSatisfy({ revisions[$0.id] != nil }),
            docs.contains(where: { revisions[$0.id] != $0.revision }) || docs.count != revisions.count
        else { return }
        apply(docs)
    }

    func refresh() async {
        guard let shelf, !busy, dirty.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let records = try await shelf.read()
            if dirty.isEmpty {
                apply(records)
                disconnected = false
            }
        } catch { problem = error.localizedDescription }
    }

    func create(_ kind: Kind) {
        let page = Page(kind)
        pages.removeAll {
            revisions[$0.id] == nil && !dirty.contains($0.id) && $0.title.isEmpty
                && $0.source == Page($0.kind).source
        }
        pages.insert(page, at: 0)
        query = ""
        filter = nil
        selected = page.id
        editorOpen = true
    }

    func update(_ page: Page, record: Bool = true, isolated: Bool = false) {
        guard let i = pages.firstIndex(where: { $0.id == page.id }) else { return }
        let previous = pages[i]
        if record, previous.source != page.source {
            let now = ProcessInfo.processInfo.systemUptime
            let change = abs(previous.source.utf16.count - page.source.utf16.count)
            let typing = !isolated && page.kind == .note && change == 1
            if typing, let last = edits.last, last.typing, last.before.id == page.id,
                last.after == previous.source,
                now - last.time < 0.7, (previous.title == page.title) == (last.before.title == previous.title)
            {
                edits[edits.count - 1].after = page.source
                edits[edits.count - 1].time = now
            } else {
                edits.append(Edit(before: previous, after: page.source, time: now, typing: typing))
                if edits.count > 40 { edits.removeFirst() }
            }
        }
        pages[i] = page
        guard shelf != nil else { return }
        dirty.insert(page.id)
        timers[page.id]?.cancel()
        timers[page.id] = Task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            timers[page.id] = nil
            await flush(page.id)
        }
    }

    func flushAll() async {
        for id in Array(dirty) { await flush(id) }
    }

    func flush(_ id: String) async {
        guard let shelf, dirty.contains(id), !saving.contains(id) else { return }
        saving.insert(id)
        defer { saving.remove(id) }
        do {
            while let page = pages.first(where: { $0.id == id }) {
                let snapshot = page.source
                let saved = try await shelf.save(id: id, content: snapshot, previous: revisions[id])
                revisions[id] = saved.revision
                if let latest = pages.first(where: { $0.id == id }),
                    latest.source.utf8.elementsEqual(snapshot.utf8)
                {
                    dirty.remove(id)
                    break
                }
            }
        } catch { problem = error.localizedDescription }
    }

    func copyDraft() {
        guard var page = pages.first(where: { dirty.contains($0.id) && !saving.contains($0.id) }) else {
            return
        }
        let original = page.id
        dirty.remove(original)
        pages.removeAll { $0.id == original }
        page.id = Page(page.kind).id
        if !page.raw { page.title += " (copy)" }
        pages.insert(page, at: 0)
        selected = page.id
        update(page)
    }

    static func examples() -> [Page] {
        var trip = Page(.board, title: "A week in Lisbon")
        trip.lanes = [
            Lane(
                title: "To do",
                cards: ["Book the night train", "Find a tile workshop", "Reserve a table at Prado"].map {
                    Row(text: $0)
                }),
            Lane(
                title: "Doing",
                cards: ["Map the Alfama walk", "Pick a beach for Friday"].map { Row(text: $0) }),
            Lane(title: "Done", cards: ["Confirm the apartment", "Save offline maps"].map { Row(text: $0) }),
        ]
        var list = Page(.list, title: "Saturday market")
        list.rows = ["Sourdough", "Lemons", "Fresh basil", "Olive oil", "Blood oranges", "Sea salt"]
            .enumerated().map { Row(text: $0.element, checked: $0.offset < 2) }
        var note = Page(.note, title: "The quiet hour")
        note.text =
            "A little space before the day begins.\n\nCoffee on the balcony, a page in the sketchbook, and no notifications before nine."
        var bikes = Page(.note, title: "Bike routes")
        bikes.text = "Along the river to the old mill.\n\nTake the ferry back before sunset."
        return [trip, list, note, bikes]
    }
}
