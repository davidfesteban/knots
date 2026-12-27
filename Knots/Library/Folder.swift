import CryptoKit
import Foundation

protocol Shelf {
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
            .ubiquitousItemDownloadingStatusKey,
        ])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw Issue.message("Only regular Markdown files can be opened.")
        }
        if values.ubiquitousItemDownloadingStatus == .notDownloaded {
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
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &problem) { f in
            result = Result { try self.record(f) }
        }
        if let problem { throw problem }
        guard let result else { throw Issue.message("Could not coordinate a read.") }
        return try result.get()
    }

    func read() async throws -> [Record] {
        let files = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey],
            options: .skipsHiddenFiles)
        return try files.filter { $0.pathExtension.lowercased() == "md" }.compactMap { file in
            let flags = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard flags.isSymbolicLink != true, flags.isRegularFile == true else { return nil }
            return try coordinatedRead(file)
        }.sorted { $0.modified > $1.modified }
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
                if let previous {
                    guard try self.record(file).revision == previous else { throw conflict }
                    try Data(content.utf8).write(to: file, options: .atomic)
                } else {
                    try Data(content.utf8).write(to: file, options: .withoutOverwriting)
                }
                return try self.record(file)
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
