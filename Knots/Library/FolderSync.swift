import Foundation

/// A pending download is not a deletion. Keep the last readable version until it arrives.
struct FolderSnapshot {
    var records: [Record] = []
    var pending = Set<String>()
    var order: DocumentOrder?
    var sync = FolderSync()

    func completeRecords() throws -> [Record] {
        guard pending.isEmpty else {
            throw Issue.message(sync.error ?? "Waiting for iCloud to download the group. Try again shortly.")
        }
        return records
    }
}

struct FolderSync: Equatable {
    var cloud = false
    var downloading = 0
    var uploading = 0
    var verified = 0
    var unconfirmed = false
    var error: String?
    var transferError: String?
    var pendingNames: [String] = []

    var pending: Bool { downloading > 0 || uploading > 0 || unconfirmed || transferError != nil }
    var detail: String? {
        if let error { return error }
        guard pending else { return nil }
        var lines = [String]()
        if let transferError { lines.append(transferError) }
        if downloading > 0 { lines.append("Downloading \(downloading) from iCloud.") }
        if uploading > 0 { lines.append("\(uploading) saved locally, waiting for upload.") }
        if unconfirmed && uploading == 0 { lines.append("iCloud hasn’t confirmed all uploads yet.") }
        if !pendingNames.isEmpty { lines.append(pendingNames.prefix(4).joined(separator: "\n")) }
        lines.append("Check iCloud Drive in Files or Finder if the issue persists. Knots will keep checking.")
        return lines.joined(separator: "\n\n")
    }
    var label: String {
        if error != nil { return "Check folder" }
        if downloading > 0 { return "Downloading \(downloading)" }
        if uploading > 0 { return "Saved locally · \(uploading) uploading" }
        if pending { return "Saved locally · Check iCloud" }
        if cloud && verified > 0 { return "Uploaded to iCloud" }
        return cloud ? "iCloud Drive" : "Saved locally"
    }

    mutating func inspect(_ values: URLResourceValues, name: String) {
        let status = values.ubiquitousItemDownloadingStatus
        guard values.isUbiquitousItem == true || status != nil else {
            if cloud {
                unconfirmed = true
                pendingNames.append(name)
            }
            return
        }
        cloud = true
        inspect(
            name: name, current: status == .current, uploaded: values.ubiquitousItemIsUploaded,
            sending: values.ubiquitousItemIsUploading == true,
            uploadError: values.ubiquitousItemUploadingError?.localizedDescription,
            downloadError: values.ubiquitousItemDownloadingError?.localizedDescription)
    }

    mutating func inspect(
        name: String, current: Bool, uploaded: Bool?, sending: Bool,
        uploadError: String?, downloadError: String?
    ) {
        // File providers can leave the last error on an already-transferred file.
        if current && uploaded == true && !sending {
            verified += 1
            return
        }
        pendingNames.append(name)
        if sending || uploaded == false { uploading += 1 } else { unconfirmed = true }
        if !current, let downloadError {
            transferError = downloadError
        } else if uploaded != true, let uploadError {
            transferError = uploadError
        }
    }
}

/// A visible sidecar travels with the folder in iCloud Drive. Never rename or rewrite Markdown to sort it.
struct DocumentOrder: Codable, Equatable {
    static let filename = "Knots Order.json"
    private let format: String
    let ids: [String]

    init(_ ids: [String]) {
        self.format = "knots.document-order.v1"
        self.ids = ids
    }

    static func decode(_ record: Record) throws -> Self {
        guard let value = try? JSONDecoder().decode(Self.self, from: Data(record.content.utf8)),
            value.format == "knots.document-order.v1", Set(value.ids).count == value.ids.count,
            value.ids.allSatisfy({
                $0.lowercased().hasSuffix(".md") && !$0.hasPrefix(".") && !$0.contains("/")
            })
        else {
            throw Issue.message(
                "Knots Order.json is not a Knots order file. Check it in the folder before sorting.")
        }
        return value
    }

    func sorted(_ records: [Record]) -> [Record] {
        let map = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let known = Set(ids)
        return records.filter { !known.contains($0.id) } + ids.compactMap { map[$0] }
    }
}
