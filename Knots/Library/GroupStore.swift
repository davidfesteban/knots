import Foundation

struct NotebookGroup: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var bookmark: Data

    func folder() throws -> Folder { try Folder.restore(bookmark) }

    var location: String {
        (try? folder().url.path(percentEncoded: false)) ?? "Folder unavailable"
    }
}

/// The app and Mac MCP process resolve the same folder IDs and bookmarks.
struct GroupStore {
    static let groupsKey = "groups.v1"
    private static let defaultKey = "defaultGroup"
    let defaults: UserDefaults

    func load() throws -> [NotebookGroup] {
        if let data = defaults.data(forKey: Self.groupsKey) { return try Self.decode(data) }
        guard let bookmark = defaults.data(forKey: "folder") else { return [] }
        let name = (try? Folder.restore(bookmark).name) ?? "My folder"
        return [NotebookGroup(name: name, bookmark: bookmark)]
    }

    static func decode(_ data: Data) throws -> [NotebookGroup] {
        // Old server groups had no bookmark. Keep that distinction at the migration boundary.
        struct SavedGroup: Decodable {
            let id: UUID
            let name: String
            let bookmark: Data?
        }
        return try JSONDecoder().decode([SavedGroup].self, from: data).compactMap { group in
            guard let bookmark = group.bookmark else { return nil }
            let name = (try? Folder.restore(bookmark).name) ?? group.name
            return NotebookGroup(id: group.id, name: name, bookmark: bookmark)
        }
    }

    func defaultID(in groups: [NotebookGroup]) -> UUID? {
        let saved = defaults.string(forKey: Self.defaultKey)
        return groups.first { $0.id.uuidString == saved }?.id ?? groups.first?.id
    }

    func save(_ groups: [NotebookGroup], defaultID: UUID?) throws {
        defaults.set(try JSONEncoder().encode(groups), forKey: Self.groupsKey)
        defaults.set(defaultID?.uuidString, forKey: Self.defaultKey)
    }
}
