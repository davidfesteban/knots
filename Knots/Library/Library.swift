import Combine
import Foundation

@MainActor final class Library: ObservableObject {
    @Published private(set) var pages: [Page] = []
    @Published var selected: String?
    @Published private(set) var shelf: Shelf?
    @Published var problem: String?
    @Published private(set) var dirty = Set<String>()
    @Published private(set) var busy = false
    @Published var filter: Kind?
    @Published var query = ""
    @Published var editorOpen = false
    @Published private(set) var sync = FolderSync()
    @Published private(set) var checking = false
    @Published private(set) var order: DocumentOrder?
    private var pendingFiles = Set<String>()
    private var generation = 0
    let finishEntries = PassthroughSubject<Void, Never>()
    private var clearedRows = [String: Set<UUID>]()

    struct CutDocument {
        let group: UUID
        let id: String
        let title: String
        let revision: String
    }
    @Published private(set) var cutDocument: CutDocument?

    var status: String {
        if !dirty.isEmpty { return writing || !timers.isEmpty ? "Saving…" : "Unsaved edits" }
        return checking ? "Checking folder…" : sync.label
    }

    private var revisions: [String: String] = [:]
    private var saving = Set<String>()
    var writing: Bool { !saving.isEmpty }
    private var timers: [String: Task<Void, Never>] = [:]
    var visible: [Page] {
        pages.filter {
            (revisions[$0.id] != nil || !$0.isEmpty)
                && (filter == nil || $0.kind == filter)
                && (query.isEmpty || $0.label.localizedCaseInsensitiveContains(query)
                    || $0.source.localizedCaseInsensitiveContains(query))
        }
    }
    var current: Page? { pages.first { $0.id == selected } }

    private let store: GroupStore
    @Published private(set) var groups: [NotebookGroup] = []
    @Published private(set) var activeID: UUID?
    @Published private(set) var defaultID: UUID?
    @Published private(set) var removed: Record?
    @Published private(set) var trash: [Record] = []
    var active: NotebookGroup? { groups.first { $0.id == activeID } }
    private(set) var workspace = UUID()
    private var watch: FolderWatch?
    private var pendingRefresh: Task<Void, Never>?
    private var history = EditHistory()

    func canUndo(_ page: Page) -> Bool { history.canUndo(page) }

    func undoEdit(_ id: String) {
        guard !busy, let page = current, page.id == id, let previous = history.undo(page) else { return }
        replace(previous, recording: false)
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
        store = GroupStore(defaults: defaults)
        do {
            groups = try store.load()
            defaultID = store.defaultID(in: groups)
        } catch {
            problem = "Could not read the saved folder list. Your Markdown files are unchanged."
        }
    }

    private func remember() {
        do { try store.save(groups, defaultID: defaultID) } catch { problem = error.localizedDescription }
    }

    var home: NotebookGroup? { groups.first { $0.id == defaultID } }

    // MARK: - Folder selection

    func setDefault(_ id: UUID) {
        guard groups.contains(where: { $0.id == id }) else { return }
        defaultID = id
        remember()
    }

    private func refreshNames() {
        for index in groups.indices {
            if let name = try? groups[index].folder().name, name != groups[index].name {
                groups[index].name = name
            }
        }
    }

    func displayName(_ group: NotebookGroup) -> String {
        let duplicates = groups.filter { $0.name.localizedCaseInsensitiveCompare(group.name) == .orderedSame }
        return duplicates.count > 1 ? group.location : group.name
    }

    func start() async {
        guard shelf == nil, let home else { return }
        await select(home)
    }

    func select(_ group: NotebookGroup) async {
        guard groups.contains(where: { $0.id == group.id }) else { return }
        do {
            try await flushBeforeSwitch()
            let source = try group.folder()
            try await open(source, groupID: group.id)
            if let i = groups.firstIndex(where: { $0.id == group.id }),
                let data = try? source.bookmark()
            {
                groups[i].bookmark = data
                groups[i].name = source.name
            }
            remember()
        } catch { problem = error.localizedDescription }
    }

    private func flushBeforeSwitch() async throws {
        guard !busy else { throw Issue.message("Another operation is in progress.") }
        await flushAll()
        guard dirty.isEmpty, !writing else {
            throw Issue.message(problem ?? "Finish saving changes before switching groups.")
        }
    }

    func choose(_ url: URL, makeDefault: Bool = false, examples: Bool = false) async {
        do { try await attach(url, makeDefault: makeDefault, examples: examples) } catch {
            problem = error.localizedDescription
        }
    }

    func attach(_ url: URL, makeDefault: Bool, examples: Bool) async throws {
        try await flushBeforeSwitch()
        let folder = Folder(url)
        let data = try folder.bookmark()
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
        for existing in groups {
            guard let saved = try? existing.folder() else {
                continue
            }
            if saved.url.resolvingSymlinksInPath().standardizedFileURL.path == canonical {
                throw Issue.message(
                    "That folder is already linked to “\(existing.name)”. Open it from Groups.")
            }
        }
        let group = NotebookGroup(name: folder.name, bookmark: data)
        try await open(folder, groupID: group.id, examples: examples)
        groups.append(group)
        if makeDefault || home == nil { defaultID = group.id }
        remember()
    }

    func removalPreview(_ group: NotebookGroup) async throws -> GroupContents {
        try await flushBeforeSwitch()
        return try await GroupContents.read(group, from: group.folder())
    }

    func remove(_ group: NotebookGroup, erase contents: GroupContents? = nil) async throws {
        try await flushBeforeSwitch()
        guard groups.contains(group) else { throw Issue.message("This group changed. Try again.") }
        if let contents {
            guard contents.group == group else { throw Issue.message("Check the group before deleting.") }
            busy = true
            defer { busy = false }
            let storage = try group.folder()
            do {
                try await storage.erase(contents)
            } catch {
                if activeID == group.id, let records = try? await storage.read() { apply(records) }
                throw error
            }
        }
        if cutDocument?.group == group.id { cancelCut() }
        groups.removeAll { $0.id == group.id }
        if group.id == defaultID { defaultID = groups.first?.id }
        remember()
        if activeID == group.id || home == nil {
            resetWorkspace()
            if let home { await select(home) }
        }
    }

    func addExamples() async throws {
        guard let folder = shelf else { throw Issue.message("Choose a local group first.") }
        try await flushBeforeSwitch()
        try await open(folder, groupID: activeID, examples: true)
    }

    // MARK: - Moving between groups

    /// Keep a revision, never the document body, in the app-local clipboard.
    func cut(_ id: String) async {
        guard !busy, let source = activeID else { return }
        busy = true
        defer { busy = false }
        await flushAll()
        guard dirty.isEmpty, let item = pages.first(where: { $0.id == id }), !item.isEmpty,
            let revision = revisions[id]
        else { return }
        cutDocument = CutDocument(group: source, id: id, title: item.label, revision: revision)
    }

    func cancelCut() { cutDocument = nil }

    func pasteDocument() async {
        guard !busy, let cut = cutDocument, let target = activeID, target != cut.group,
            let group = groups.first(where: { $0.id == cut.group }), let destination = shelf as? Folder
        else { return }
        busy = true
        defer { busy = false }
        do {
            await flushAll()
            guard dirty.isEmpty else { return }
            guard !pages.contains(where: { $0.id == cut.id }), !pendingFiles.contains(cut.id) else {
                throw Issue.message(
                    "This group already contains a file with that name. The original is unchanged.")
            }
            let source = try group.folder()
            try await source.moveDocument(id: cut.id, previous: cut.revision, to: destination)
            cutDocument = nil
            savedLocally()
            let snapshot = try await destination.snapshot()
            receive(snapshot, force: true)
            if pages.contains(where: { $0.id == cut.id }) {
                query = ""
                filter = nil
                selected = cut.id
            }
        } catch { problem = error.localizedDescription }
    }

    func move(_ id: String, from sourceID: UUID, to targetID: UUID) async throws {
        guard !busy, activeID == sourceID, sourceID != targetID,
            let source = shelf as? Folder, let target = groups.first(where: { $0.id == targetID }),
            let page = pages.first(where: { $0.id == id }), !page.isEmpty
        else {
            throw Issue.message("Choose a saved document and a different linked folder.")
        }
        finishEntries.send()
        finishRowEditing(id)
        busy = true
        defer { busy = false }
        while saving.contains(id) { try await Task.sleep(for: .milliseconds(50)) }
        if dirty.contains(id) { await flush(id) }
        guard !dirty.contains(id), let revision = revisions[id] else {
            throw Issue.message("Finish saving this document before moving it.")
        }
        let destination = try target.folder()
        try await source.moveDocument(id: id, previous: revision, to: destination)
        forget(id)
        savedLocally()
    }

    private func forget(_ id: String) {
        if cutDocument?.group == activeID && cutDocument?.id == id { cancelCut() }
        clearedRows.removeValue(forKey: id)
        history.discard(id)
        timers.removeValue(forKey: id)?.cancel()
        revisions.removeValue(forKey: id)
        pages.removeAll { $0.id == id }
        if selected == id {
            selected = pages.first?.id
            editorOpen = false
        }
    }

    // MARK: - Ordering within one group

    func reorder(_ id: String, onto target: String, in ticket: UUID) async {
        let ids = visible.map(\.id)
        guard id != target, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else {
            return
        }
        var sorted = ids
        sorted.insert(sorted.remove(at: from), at: to)
        // Keep filtered-out documents in their original slots.
        let visibleIDs = Set(ids)
        var iterator = sorted.makeIterator()
        let result = pages.compactMap { page in
            visibleIDs.contains(page.id) ? iterator.next() : (revisions[page.id] == nil ? nil : page.id)
        }
        await persistOrder(result, in: ticket)
    }

    func recentFirst(in ticket: UUID) async {
        await persistOrder([], in: ticket)
        guard ticket == workspace else { return }
        await refresh()
    }

    private func persistOrder(_ ids: [String], in ticket: UUID) async {
        guard ticket == workspace, let folder = shelf as? Folder, !busy else { return }
        guard pendingFiles.isEmpty else {
            problem = sync.error ?? "Wait for iCloud to finish downloading before sorting."
            return
        }
        busy = true
        defer { busy = false }
        await flushAll()
        guard dirty.isEmpty, ticket == workspace, ids.isEmpty || Set(ids) == Set(revisions.keys) else {
            return
        }
        let next = DocumentOrder(ids)
        do {
            try await folder.saveOrder(next, replacing: order)
            order = next
            if !ids.isEmpty {
                let map = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
                pages = pages.filter { revisions[$0.id] == nil } + ids.compactMap { map[$0] }
            }
            savedLocally()
        } catch {
            problem = error.localizedDescription
            scheduleRefresh()
        }
    }

    // MARK: - Trash

    func discard(_ page: Page) async {
        guard !busy, pages.contains(where: { $0.id == page.id }) else { return }
        if revisions[page.id] == nil, page.isEmpty {
            closeDraft(page.id)
            return
        }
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
            trash.insert(item, at: 0)
            removed = item
            undoTimer?.cancel()
            undoTimer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                self?.removed = nil
            }
            forget(id)
            savedLocally()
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
        savedLocally()
    }

    // MARK: - Loading and external changes

    private func resetWorkspace() {
        watch = nil
        pendingRefresh?.cancel()
        pendingRefresh = nil
        workspace = UUID()
        reading = nil
        pendingFiles = []
        clearedRows.removeAll()
        order = nil
        sync = FolderSync()
        checking = false
        history = EditHistory()
        undoTimer?.cancel()
        for timer in timers.values { timer.cancel() }
        timers.removeAll()
        activeID = nil
        shelf = nil
        selected = nil
        editorOpen = false
        removed = nil
        trash = []
        pages = []
        revisions = [:]
        filter = nil
        query = ""
    }

    func open(_ source: Shelf, groupID: UUID? = nil, examples: Bool = false) async throws {
        guard !busy, dirty.isEmpty else {
            throw Issue.message("Finish saving changes before switching workspaces.")
        }
        busy = true
        defer { busy = false }
        var snapshot = try await source.snapshot()
        if examples {
            _ = try snapshot.completeRecords()
            let trash = try await source.trashContents()
            for (index, page) in Page.examples().enumerated() {
                let id = "Knots Example " + String(index + 1) + page.kind.suffix
                if !(snapshot.records + trash).contains(where: { $0.id == id }) {
                    snapshot.records.append(
                        try await source.save(id: id, content: page.source, previous: nil))
                }
            }
        }
        // A failed read must leave the current folder and selection intact.
        resetWorkspace()
        shelf = source
        activeID = groupID
        receive(snapshot, force: true)
        if let folder = source as? Folder {
            watch = FolderWatch(folder.url) { [weak self] in self?.scheduleRefresh() }
            if examples { savedLocally() }
        }
    }

    // Batch a burst of writes from an import and retry if a save overlaps the read.
    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard let self else { return }
            self.pendingRefresh = nil
            await self.poll()
        }
    }

    private func savedLocally() {
        generation += 1
        checking = true
        scheduleRefresh()
    }

    private func receive(_ snapshot: FolderSnapshot, force: Bool = false) {
        sync = snapshot.sync
        checking = false
        pendingFiles = snapshot.pending
        let changedOrder = !pendingFiles.contains(DocumentOrder.filename) && order != snapshot.order
        if changedOrder { order = snapshot.order }
        let docs = snapshot.records
        if force || changedOrder || docs.count != revisions.count
            || docs.contains(where: { revisions[$0.id] != $0.revision })
        {
            apply(docs)
        }
    }

    private func apply(_ records: [Record]) {
        let old = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        // A draft keeps its original revision so a concurrent external edit still conflicts on save.
        let protected = dirty.union(saving).union(pendingFiles)
        var incoming = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.revision) })
        let local = pages.filter {
            incoming[$0.id] == nil && (protected.contains($0.id) || revisions[$0.id] == nil)
        }
        for id in protected { incoming[id] = revisions[id] }
        history.discardChanged(from: revisions, to: incoming)
        pages =
            local
            + records.map { item in
                if let prior = old[item.id],
                    protected.contains(item.id) || revisions[item.id] == item.revision
                {
                    return prior
                }
                return Page(file: item.id, content: item.content)
            }
        revisions = incoming
        if current == nil {
            selected = pages.first?.id
            editorOpen = false
        }
    }

    private var reading: UUID?
    func poll(manual: Bool = false) async {
        guard let source = shelf else { return }
        guard !busy, reading == nil, !writing else {
            scheduleRefresh()
            return
        }
        if manual { refreshNames() }
        let ticket = workspace
        let before = revisions
        let version = generation
        reading = ticket
        defer { if reading == ticket { reading = nil } }
        do {
            let snapshot = try await source.snapshot()
            guard ticket == workspace else { return }
            guard !busy, !writing, before == revisions, version == generation else {
                scheduleRefresh()
                return
            }
            receive(snapshot, force: manual)
            if manual, let error = sync.error { problem = error }
        } catch {
            guard ticket == workspace else { return }
            checking = false
            sync.error = error.localizedDescription
            if manual { problem = error.localizedDescription }
        }
    }

    func refresh() async {
        let ticket = workspace
        await flushAll()
        // A second pull-to-refresh never waits indefinitely for a provider read.
        if reading != nil {
            scheduleRefresh()
            return
        }
        guard ticket == workspace else { return }
        await poll(manual: true)
    }

    // MARK: - Editing and autosave

    func closeDraft(_ id: String) {
        guard revisions[id] == nil, !saving.contains(id), !dirty.contains(id),
            pages.first(where: { $0.id == id })?.isEmpty == true
        else { return }
        forget(id)
    }

    func create(_ kind: Kind) {
        guard !busy else { return }
        if let selected { closeDraft(selected) }
        insert(Page(kind))
    }

    func saveTranscript(_ text: String, title: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !body.isEmpty else { return }
        if let selected { closeDraft(selected) }
        var page = Page(
            .note, title: title.singleLine.isEmpty ? String(body.singleLine.prefix(52)) : title.singleLine)
        page.text = body
        insert(page)
        scheduleSave(page.id)
    }

    func copyAsBoard() {
        guard !busy, let list = current, list.kind == .list, !list.isEmpty else { return }
        let board = list.asBoard()
        insert(board)
        scheduleSave(board.id)
    }

    private func insert(_ page: Page) {
        pages.insert(page, at: 0)
        query = ""
        filter = nil
        selected = page.id
        editorOpen = true
    }

    func update(_ page: Page, isolated: Bool = false) {
        replace(page, recording: true, isolated: isolated)
    }

    private func replace(_ page: Page, recording: Bool, isolated: Bool = false) {
        guard let i = pages.firstIndex(where: { $0.id == page.id }), pages[i] != page else { return }
        if recording {
            history.record(
                from: pages[i], to: page, isolated: isolated, at: ProcessInfo.processInfo.systemUptime)
        }
        if cutDocument?.group == activeID && cutDocument?.id == page.id { cancelCut() }
        if page.kind == .list {
            let previous = Set(pages[i].rows.filter { !$0.text.singleLine.isEmpty }.map(\.id))
            let blank = Set(page.rows.filter { $0.text.singleLine.isEmpty }.map(\.id))
            let cleared = (clearedRows[page.id] ?? []).union(previous).intersection(blank)
            clearedRows[page.id] = cleared.isEmpty ? nil : cleared
        }
        pages[i] = page
        if page.isEmpty, revisions[page.id] == nil, !saving.contains(page.id) {
            timers.removeValue(forKey: page.id)?.cancel()
            dirty.remove(page.id)
            return
        }
        scheduleSave(page.id)
    }

    private func scheduleSave(_ id: String) {
        guard shelf != nil else { return }
        dirty.insert(id)
        timers[id]?.cancel()
        timers[id] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self else { return }
            self.timers[id] = nil
            await self.flush(id)
        }
    }

    /// Only remove entries emptied during this edit. Imported blank rows are preserved.
    func finishRowEditing(_ id: String, row: UUID? = nil) {
        guard let cleared = clearedRows[id], var page = pages.first(where: { $0.id == id }) else { return }
        page.rows.removeAll {
            cleared.contains($0.id) && (row == nil || $0.id == row) && $0.text.singleLine.isEmpty
        }
        update(page)
    }

    func flushAll() async {
        finishEntries.send()
        for id in Array(clearedRows.keys) { finishRowEditing(id) }
        for id in Array(dirty) { await flush(id) }
        while writing {
            do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
        }
    }

    func flush(_ id: String) async {
        guard let shelf, dirty.contains(id), !saving.contains(id) else { return }
        timers.removeValue(forKey: id)?.cancel()
        saving.insert(id)
        defer { saving.remove(id) }
        do {
            while let page = pages.first(where: { $0.id == id }) {
                let snapshot = page.source
                let saved = try await shelf.save(id: id, content: snapshot, previous: revisions[id])
                revisions[id] = saved.revision
                savedLocally()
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
        history.discard(original)
        timers.removeValue(forKey: original)?.cancel()
        pages.removeAll { $0.id == original }
        page.id = Page(page.kind).id
        if !page.raw { page.title += " (copy)" }
        insert(page)
        scheduleSave(page.id)
    }
}
