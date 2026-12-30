import CryptoKit
import Foundation

protocol Shelf {
    func snapshot() async throws -> FolderSnapshot
    func read() async throws -> [Record]
    func trashContents() async throws -> [Record]
    func setTrash(id: String, previous: String, trash: Bool) async throws -> Record
    func save(id: String, content: String, previous: String?) async throws -> Record
}

let conflict = Issue.message("This document changed elsewhere. Save your draft as a copy, then refresh.")

/// Watch the directory so atomic replacements and new Markdown files are both observed.
final class FolderWatch {
    private let events: DispatchSourceFileSystemObject

    init?(_ url: URL, changed: @escaping @MainActor () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        events = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .rename, .delete], queue: .main)
        events.setCancelHandler { close(descriptor) }
        events.setEventHandler { MainActor.assumeIsolated { changed() } }
        events.activate()
    }

    deinit { events.cancel() }
}

final class Folder: Shelf {
    let url: URL
    let scoped: Bool
    var name: String { url.lastPathComponent }
    init(_ url: URL) {
        self.url = url
        scoped = url.startAccessingSecurityScopedResource()
    }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }

    #if os(macOS)
        static let createOptions: URL.BookmarkCreationOptions = .withSecurityScope
        static let openOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
        static let createOptions: URL.BookmarkCreationOptions = .minimalBookmark
        static let openOptions: URL.BookmarkResolutionOptions = []
    #endif

    func bookmark() throws -> Data {
        try url.bookmarkData(
            options: Self.createOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
    }
    static func restore(_ data: Data) throws -> Folder {
        var stale = false
        let url = try URL(
            resolvingBookmarkData: data, options: openOptions, relativeTo: nil, bookmarkDataIsStale: &stale)
        return Folder(url)
    }

    private func record(_ file: URL) throws -> Record {
        let values = try file.resourceValues(forKeys: [
            .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
            .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey,
        ])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw Issue.message("Only regular Markdown files can be opened.")
        }
        if values.ubiquitousItemHasUnresolvedConflicts == true {
            throw Issue.message(
                "Resolve the iCloud conflict for \(file.lastPathComponent) in Files or Finder before editing."
            )
        }
        if let status = values.ubiquitousItemDownloadingStatus, status != .current {
            try FileManager.default.startDownloadingUbiquitousItem(at: file)
            throw Issue.message("Downloading from iCloud. Refresh in a moment.")
        }
        let bytes = try Data(contentsOf: file)
        guard let content = String(data: bytes, encoding: .utf8) else {
            throw Issue.message("Expected UTF-8 in \(file.lastPathComponent).")
        }
        return Record(
            id: file.lastPathComponent, content: content,
            revision: Data(SHA256.hash(data: bytes)).base64EncodedString(),
            modified: values.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }

    private func trashFolder(create: Bool) throws -> URL? {
        let dir = url.appendingPathComponent("Knots Trash", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            guard create else { return nil }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        }
        let info = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else {
            throw Issue.message("Cannot access the Knots Trash folder safely.")
        }
        return dir
    }

    func trashContents() async throws -> [Record] {
        guard let dir = try trashFolder(create: false) else { return [] }
        return try await Folder(dir).read()
    }

    func setTrash(id: String, previous: String, trash: Bool) async throws -> Record {
        guard id.lowercased().hasSuffix(".md"), !id.contains("/"), !id.hasPrefix("."),
            let dir = try trashFolder(create: trash)
        else { throw Issue.message("Missing document.") }
        let source = (trash ? url : dir).appendingPathComponent(id)
        let destination = (trash ? dir : url).appendingPathComponent(id)
        return try move(source, to: destination, previous: previous)
    }

    func moveDocument(id: String, previous: String, to target: Folder) async throws {
        guard id.lowercased().hasSuffix(".md"), !id.contains("/"), !id.hasPrefix("."), !id.contains("\0")
        else {
            throw Issue.message("Invalid document ID.")
        }
        _ = try move(
            url.appendingPathComponent(id), to: target.url.appendingPathComponent(id), previous: previous)
    }

    private func move(_ source: URL, to destination: URL, previous: String) throws -> Record {
        var problem: NSError?
        var result: Result<Record, Error>?
        NSFileCoordinator().coordinate(
            writingItemAt: source, options: .forMoving, writingItemAt: destination, options: [],
            error: &problem
        ) { from, to in
            result = Result {
                let item = try self.record(from)
                guard item.revision == previous else {
                    throw Issue.message("This document changed. Refresh and try again.")
                }
                guard !FileManager.default.fileExists(atPath: to.path) else {
                    throw Issue.message("A file with this name already exists in the destination.")
                }
                try FileManager.default.moveItem(at: from, to: to)
                return item
            }
        }
        if let problem { throw problem }
        guard let result else { throw Issue.message("Could not move document.") }
        return try result.get()
    }

    func document(_ id: String, inTrash: Bool) throws -> Record {
        guard id.lowercased().hasSuffix(".md"), !id.hasPrefix("."), !id.contains("/"),
            !id.contains("\0"), let directory = inTrash ? try trashFolder(create: false) : url
        else { throw Issue.message("Invalid document ID.") }
        let file = directory.appendingPathComponent(id)
        let flags = try file.resourceValues(forKeys: [.isHiddenKey, .isSymbolicLinkKey, .isRegularFileKey])
        guard flags.isHidden != true, flags.isSymbolicLink != true, flags.isRegularFile == true else {
            throw Issue.message("Only visible Markdown files can be opened.")
        }
        return try coordinatedRead(file)
    }

    private func coordinatedRead(_ file: URL) throws -> Record {
        var problem: NSError?
        var result: Result<Record, Error>?
        let coordinator = NSFileCoordinator()
        let timeout = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8, execute: timeout)
        defer { timeout.cancel() }
        coordinator.coordinate(readingItemAt: file, options: [], error: &problem) { f in
            result = Result { try self.record(f) }
        }
        if let problem { throw problem }
        guard let result else { throw Issue.message("Could not coordinate a read.") }
        return try result.get()
    }

    func read() async throws -> [Record] {
        try await scan(includeOrder: false).completeRecords()
    }

    func snapshot() async throws -> FolderSnapshot {
        try await scan(includeOrder: true)
    }

    private func scan(includeOrder: Bool) async throws -> FolderSnapshot {
        let manager = FileManager.default
        var snapshot = FolderSnapshot()
        snapshot.sync.cloud = manager.isUbiquitousItem(at: url)
        let flags: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isHiddenKey]
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey,
            .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey,
            .ubiquitousItemDownloadingErrorKey,
        ]
        let files = try manager.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(flags))
        var ready: [URL] = []
        // Check metadata before coordinating any reads. A placeholder can block a coordinated read.
        for file in files {
            let name = file.lastPathComponent
            let placeholder = name.hasPrefix(".") && name.hasSuffix(".icloud")
            let id = placeholder ? String(name.dropFirst().dropLast(7)) : name
            guard !id.hasPrefix("."),
                id.lowercased().hasSuffix(".md") || (includeOrder && id == DocumentOrder.filename)
            else { continue }
            do {
                let info = try file.resourceValues(forKeys: flags)
                guard info.isSymbolicLink != true, info.isRegularFile == true else { continue }
                if placeholder {
                    guard snapshot.sync.cloud || manager.isUbiquitousItem(at: file) else { continue }
                    snapshot.pending.insert(id)
                    snapshot.sync.pendingNames.append(id)
                    try manager.startDownloadingUbiquitousItem(at: url.appendingPathComponent(id))
                    continue
                }
                guard info.isHidden != true else { continue }
                let values = try file.resourceValues(forKeys: keys)
                snapshot.sync.inspect(values, name: id)
                if let status = values.ubiquitousItemDownloadingStatus, status != .current {
                    snapshot.pending.insert(id)
                    if values.ubiquitousItemIsDownloading != true {
                        try manager.startDownloadingUbiquitousItem(at: file)
                    }
                } else {
                    ready.append(file)
                }
            } catch {
                snapshot.pending.insert(id)
                snapshot.sync.error = error.localizedDescription
            }
        }
        snapshot.sync.downloading = snapshot.pending.count
        for file in ready {
            do {
                let item = try coordinatedRead(file)
                if item.id == DocumentOrder.filename {
                    snapshot.order = try DocumentOrder.decode(item)
                } else {
                    snapshot.records.append(item)
                }
            } catch {
                snapshot.pending.insert(file.lastPathComponent)
                snapshot.sync.error = error.localizedDescription
            }
        }
        snapshot.records.sort { $0.modified == $1.modified ? $0.id < $1.id : $0.modified > $1.modified }
        if let order = snapshot.order { snapshot.records = order.sorted(snapshot.records) }
        return snapshot
    }

    func saveOrder(_ order: DocumentOrder, replacing previous: DocumentOrder?) async throws {
        var problem: NSError?
        var result: Result<Void, Error>?
        let target = url.appendingPathComponent(DocumentOrder.filename)
        NSFileCoordinator().coordinate(writingItemAt: target, options: [], error: &problem) { file in
            result = Result {
                if let previous {
                    guard try DocumentOrder.decode(self.record(file)) == previous else {
                        throw Issue.message("The order changed elsewhere. Refresh and try again.")
                    }
                }
                try JSONEncoder().encode(order).write(
                    to: file, options: previous == nil ? .withoutOverwriting : .atomic)
            }
        }
        if let problem { throw problem }
        guard let result else { throw Issue.message("Could not save the document order.") }
        try result.get()
    }

    func save(id: String, content: String, previous: String?) async throws -> Record {
        guard id.lowercased().hasSuffix(".md"), !id.contains("/"), !id.hasPrefix(".") else {
            throw Issue.message("Invalid file name.")
        }
        var problem: NSError?
        var result: Result<Record, Error>?
        NSFileCoordinator().coordinate(
            writingItemAt: url.appendingPathComponent(id), options: [], error: &problem
        ) { file in
            result = Result {
                let data = Data(content.utf8)
                if let previous {
                    let current = try self.record(file)
                    if current.content.utf8.elementsEqual(data) { return current }
                    guard current.revision == previous else { throw conflict }
                    try data.write(to: file, options: .atomic)
                } else {
                    try data.write(to: file, options: .withoutOverwriting)
                }
                // The completed write establishes our own revision. Read cloud metadata on
                // the next scan, outside coordination, so slow uploads cannot invalidate a save.
                return Record(
                    id: id, content: content,
                    revision: Data(SHA256.hash(data: data)).base64EncodedString(),
                    modified: Date().timeIntervalSince1970)
            }
        }
        if let problem { throw problem }
        guard let result else { throw Issue.message("Could not coordinate a save.") }
        return try result.get()
    }
}

struct GroupContents {
    let group: NotebookGroup
    let live: [Record]
    let trash: [Record]

    var count: Int { live.count + trash.count }
    var owned: Bool {
        (live + trash).allSatisfy {
            $0.id.range(
                of:
                    #"^(?:(?:Note|List|Board) \d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}Z [a-f0-9]{8}|Knots Example [1-4])(?:\.list|\.board)?\.md$"#,
                options: .regularExpression) != nil
        }
    }
    var signature: [String: String] {
        var result: [String: String] = [:]
        for item in live { result["live/" + item.id] = item.revision }
        for item in trash { result["trash/" + item.id] = item.revision }
        return result
    }

    static func read(_ group: NotebookGroup, from source: Shelf) async throws -> Self {
        let docs = try await source.read()
        let deleted = try await source.trashContents()
        return Self(group: group, live: docs, trash: deleted)
    }
}

extension Folder {
    func erase(_ contents: GroupContents) async throws {
        let fresh = try await GroupContents.read(contents.group, from: self)
        guard contents.owned, fresh.signature == contents.signature else {
            throw Issue.message(
                "The folder changed or contains other Markdown files. Review it before deleting.")
        }
        // Never recursively delete a folder the user selected. A failed operation
        // leaves this group registered so surviving files remain accessible.
        for (inTrash, files) in [(false, contents.live), (true, contents.trash)] {
            for item in files {
                guard let parent = inTrash ? try trashFolder(create: false) : url else { throw conflict }
                let file = parent.appendingPathComponent(item.id)
                var problem: NSError?
                var result: Result<Void, Error>?
                NSFileCoordinator().coordinate(writingItemAt: file, options: .forDeleting, error: &problem) {
                    target in
                    result = Result {
                        guard try self.record(target).revision == item.revision else { throw conflict }
                        try FileManager.default.removeItem(at: target)
                    }
                }
                if let problem { throw problem }
                guard let result else { throw Issue.message("Unable to coordinate deletion.") }
                try result.get()
            }
        }
    }
}
