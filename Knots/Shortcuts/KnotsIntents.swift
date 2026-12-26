import AppIntents
import Foundation

extension AppIntent {
    fileprivate func confirmChange(_ dialog: IntentDialog) async throws {
        if #available(macOS 15, iOS 18, *) {
            try await requestConfirmation(dialog: dialog)
        } else {
            try await requestConfirmation()
        }
    }
}

extension ShortcutDocument: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Knots Document"
    static var defaultQuery = DocumentQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)", subtitle: "\(groupName) · \(kind.name)",
            image: .init(systemName: kind.icon))
    }
}

struct DocumentQuery: EntityStringQuery {
    @Dependency var library: ShortcutLibrary

    func entities(for identifiers: [String]) async throws -> [ShortcutDocument] {
        try await library.resolve(identifiers)
    }

    func entities(matching string: String) async throws -> [ShortcutDocument] {
        try await library.search(string)
    }

    func suggestedEntities() async throws -> [ShortcutDocument] {
        try await library.search("")
    }
}

struct GroupNames: DynamicOptionsProvider {
    @Dependency var library: ShortcutLibrary
    func results() async throws -> [String] { try await library.groups().map(\.name) }
}

struct ChecklistOptions: DynamicOptionsProvider {
    @Dependency var library: ShortcutLibrary
    func results() async throws -> [ShortcutDocument] { try await library.search("", kind: .list) }
}

struct BoardOptions: DynamicOptionsProvider {
    @Dependency var library: ShortcutLibrary
    func results() async throws -> [ShortcutDocument] { try await library.search("", kind: .board) }
}

struct SearchKnots: AppIntent {
    static var title: LocalizedStringResource = "Search Knots"
    static var description = IntentDescription(
        "Find documents by group, title or text in your linked folders.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Search", requestValueDialog: "What do you want to find?") var query: String

    static var parameterSummary: some ParameterSummary { Summary("Search Knots for \(\.$query)") }

    func perform() async throws -> some IntentResult & ReturnsValue<[ShortcutDocument]> & ProvidesDialog {
        let documents = try await library.search(query)
        let names = documents.prefix(4).map { $0.title }.joined(separator: ", ")
        let summary = documents.isEmpty ? "No documents found." : "Found \(documents.count). \(names)"
        return .result(value: documents, dialog: "\(summary)")
    }
}

struct ReadKnotsDocument: AppIntent {
    static var title: LocalizedStringResource = "Read Knots Document"
    static var description = IntentDescription(
        "Return the full Markdown, including the title, to the next action.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Document") var document: ShortcutDocument

    static var parameterSummary: some ParameterSummary { Summary("Read \(\.$document)") }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let markdown = try await library.read(document).content
        return .result(value: markdown, dialog: "\(markdown)")
    }
}

struct CreateKnotsNote: AppIntent {
    static var title: LocalizedStringResource = "Create Knots Note"
    static var description = IntentDescription(
        "Create a Markdown note. Leave Group empty to use your default folder.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Title", requestValueDialog: "What should the note say?") var name: String
    @Parameter(title: "Body") var body: String?
    @Parameter(title: "Group", optionsProvider: GroupNames()) var group: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Create a note named \(\.$name)") {
            \.$body
            \.$group
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<ShortcutDocument> & ProvidesDialog {
        let item = try await library.create(title: name, body: body ?? "", groupName: group)
        return .result(value: item, dialog: "Created \(item.title) in \(item.groupName).")
    }
}

struct UpdateKnotsDocument: AppIntent {
    static var title: LocalizedStringResource = "Update Knots Document"
    static var description = IntentDescription(
        "Replace Markdown after confirmation. Connect the original Read result to Original Markdown to reject stale edits. Plain note text keeps the title."
    )
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Document") var document: ShortcutDocument
    @Parameter(title: "New Markdown") var text: String
    @Parameter(title: "Original Markdown") var original: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Replace \(\.$document) with \(\.$text)") { \.$original }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try await library.read(document)
        try await confirmChange(
            "Replace \(document.title) in \(document.groupName)? New text starts with “\(String(text.prefix(180)))”"
        )
        try await library.update(document, text: text, original: original)
        return .result(dialog: "Updated \(document.title).")
    }
}

struct AddKnotsItem: AppIntent {
    static var title: LocalizedStringResource = "Add Knots Checklist Item"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Item", requestValueDialog: "What should I add?") var task: String
    @Parameter(title: "Checklist", optionsProvider: ChecklistOptions()) var list: ShortcutDocument

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$task) to \(\.$list)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await library.append(list, task: task)
        return .result(dialog: "Added to \(list.title).")
    }
}

struct MoveKnotsCard: AppIntent {
    static var title: LocalizedStringResource = "Move Knots Card"
    static var description = IntentDescription(
        "Enter the card text and destination column exactly as they appear on the board.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Board", optionsProvider: BoardOptions()) var board: ShortcutDocument
    @Parameter(title: "Card") var card: String
    @Parameter(title: "Destination Column") var column: String

    static var parameterSummary: some ParameterSummary {
        Summary("Move \(\.$card) to \(\.$column) on \(\.$board)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await library.move(board, card: card, to: column)
        return .result(dialog: "Moved \(card) to \(column).")
    }
}

struct TrashKnotsDocument: AppIntent {
    static var title: LocalizedStringResource = "Move Knots Document to Trash"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Dependency var library: ShortcutLibrary
    @Parameter(title: "Document") var document: ShortcutDocument

    static var parameterSummary: some ParameterSummary { Summary("Move \(\.$document) to Knots Trash") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try await library.read(document)
        try await confirmChange("Move \(document.title) in \(document.groupName) to Knots Trash?")
        try await library.trash(document)
        return .result(dialog: "Moved to Trash. Restore it from Knots if needed.")
    }
}

struct KnotsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CreateKnotsNote(), phrases: ["Create a note in \(.applicationName)"],
            shortTitle: "Create Note", systemImageName: "square.and.pencil")
        AppShortcut(
            intent: AddKnotsItem(), phrases: ["Add a checklist item in \(.applicationName)"],
            shortTitle: "Add Checklist Item", systemImageName: "checklist")
        AppShortcut(
            intent: SearchKnots(), phrases: ["Search \(.applicationName)"],
            shortTitle: "Search Documents", systemImageName: "magnifyingglass")
        AppShortcut(
            intent: ReadKnotsDocument(), phrases: ["Read a document in \(.applicationName)"],
            shortTitle: "Read Document", systemImageName: "doc.text")
        AppShortcut(
            intent: MoveKnotsCard(), phrases: ["Move a card in \(.applicationName)"],
            shortTitle: "Move Card", systemImageName: "rectangle.split.3x1")
        AppShortcut(
            intent: UpdateKnotsDocument(), phrases: ["Update a document in \(.applicationName)"],
            shortTitle: "Update Document", systemImageName: "pencil")
        AppShortcut(
            intent: TrashKnotsDocument(), phrases: ["Trash a document in \(.applicationName)"],
            shortTitle: "Move to Trash", systemImageName: "trash")
    }
}
