import CryptoKit
import Foundation

protocol Shelf {
    var name: String { get }
    func read() async throws -> [Record]
    func trashContents() async throws -> [Record]
    func setTrash(id: String, previous: String, trash: Bool) async throws -> Record
    func save(id: String, content: String, previous: String?) async throws -> Record
}

let conflict = Issue.message("This document changed elsewhere. Save your draft as a copy, then refresh.")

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
        let folder = Folder(url)

        return folder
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
                try FileManager.default.moveItem(at: from, to: to)
                return item
            }
        }
        if let problem { throw problem }
        guard let result else { throw Issue.message("Could not move document.") }
        return try result.get()
    }

    func read() async throws -> [Record] {
        let files = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey],
            options: .skipsHiddenFiles)
        return try files.filter { $0.pathExtension.lowercased() == "md" }.compactMap { file in
            let flags = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard flags.isSymbolicLink != true, flags.isRegularFile == true else { return nil }
            var problem: NSError?
            var result: Result<Record, Error>?
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &problem) { f in
                result = Result { try self.record(f) }
            }
            if let problem { throw problem }
            return try result?.get()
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

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    static let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

func endpoint(_ string: String) throws -> URL {
    guard let url = URL(string: string), let host = url.host, url.user == nil, url.password == nil,
        url.query == nil, url.fragment == nil,
        url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host))
    else {
        throw Issue.message("Use an HTTPS address, or HTTP on localhost.")
    }
    return url
}

struct Online: Shelf {
    let base: URL
    let token: String
    var group = "main"
    var name: String { base.host ?? "Online" }
    func request(_ body: Data? = nil, path: String = "documents", method: String = "PUT") async throws -> Data
    {
        guard !token.isEmpty else { throw Issue.message("Enter the Knots access token.") }
        guard validGroup(group) else { throw Issue.message("Invalid group ID.") }
        let scope = base.appendingPathComponent("groups").appendingPathComponent(group)
        var request = URLRequest(url: scope.appendingPathComponent(path), timeoutInterval: 15)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await NoRedirect.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 409 { throw conflict }
        guard status == 200 else {
            throw Issue.message("Knots server returned \(status ?? 0). Check the server and token.")
        }
        return data
    }
    func trashContents() async throws -> [Record] {
        try JSONDecoder().decode([Record].self, from: await request(path: "trash"))
    }
    func setTrash(id: String, previous: String, trash: Bool) async throws -> Record {
        let body = try JSONSerialization.data(withJSONObject: ["id": id, "previous": previous])
        let data = try await request(body, path: trash ? "trash" : "restore", method: "POST")
        return try JSONDecoder().decode(Record.self, from: data)
    }
    func read() async throws -> [Record] {
        let documents = try JSONDecoder().decode([Record].self, from: await request())
        guard Set(documents.map(\.id)).count == documents.count else {
            throw Issue.message("Duplicate IDs on server.")
        }
        return documents
    }
    func save(id: String, content: String, previous: String?) async throws -> Record {
        let body = try JSONSerialization.data(withJSONObject: [
            "id": id, "content": content, "previous": previous as Any,
        ])
        return try JSONDecoder().decode(Record.self, from: await request(body))
    }
}

func validGroup(_ key: String) -> Bool {
    !key.contains(where: { $0.isNewline })
        && key.range(of: "^[a-z0-9][a-z0-9_-]{0,47}$", options: .regularExpression) != nil
}

struct NotebookGroup: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var bookmark: Data?
    var address: String?
    var key = "main"
    var icon: String { address == nil ? "folder" : "cloud" }
    var detail: String { address.map { $0 + " · " + key } ?? "Folder" }
    func shelf() throws -> Shelf {
        if let bookmark { return try Folder.restore(bookmark) }
        guard let address else { throw Issue.message("Missing group connection.") }
        return Online(base: try endpoint(address), token: try Vault.get("sync:" + address), group: key)
    }
}

struct GroupContents {
    let group: NotebookGroup
    let live: [Record]
    let trash: [Record]

    var count: Int { live.count + trash.count }
    var owned: Bool {
        group.address != nil
            || (live + trash).allSatisfy {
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

extension Online {
    func erase(_ contents: GroupContents) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["revisions": contents.signature])
        _ = try await request(body, path: "documents", method: "DELETE")
    }
}

extension NotebookGroup {
    var location: String {
        if let bookmark {
            return (try? Folder.restore(bookmark).url.path(percentEncoded: false)) ?? "Folder unavailable"
        }
        return detail
    }
}
