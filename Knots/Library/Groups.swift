import SwiftUI
import UniformTypeIdentifiers

private struct DocumentDrag: Codable, Transferable {
    let workspace: UUID
    let id: String
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}

struct MoveMenu: View {
    @EnvironmentObject private var library: Library
    let page: Page
    var prepare: () -> Void = {}

    var body: some View {
        if library.groups.count > 1, let source = library.activeID {
            Menu {
                ForEach(library.groups.filter { $0.id != source }) { target in
                    Button(library.displayName(target)) {
                        prepare()
                        Task {
                            do { try await library.move(page.id, from: source, to: target.id) } catch {
                                library.problem = error.localizedDescription
                            }
                        }
                    }
                }
            } label: {
                Label("Move to Group", systemImage: "folder")
            }
            .disabled(page.isEmpty)
        }
    }
}

struct GroupBar: View {
    @EnvironmentObject var library: Library
    @Binding var showTrash: Bool
    @AppStorage("theme") var theme = Theme.black
    @State private var adding = false
    @State private var dropTarget: UUID?
    @State private var manage: NotebookGroup?
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("GROUPS").font(.caption.weight(.semibold)).tracking(1).foregroundStyle(
                    theme.palette.muted)
                Spacer()
                Button {
                    adding = true
                } label: {
                    Label("Add", systemImage: "plus").font(.subheadline.weight(.medium)).frame(minHeight: 32)
                }
            }
            ScrollViewReader { reader in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 4) {
                        ForEach(library.groups) { group in
                            let current = library.activeID == group.id
                            HStack(spacing: 5) {
                                Button {
                                    if !current { Task { await library.select(group) } }
                                } label: {
                                    HStack {
                                        Image(systemName: theme == .retro ? "folder.fill" : "folder").frame(
                                            width: 20
                                        )
                                        .foregroundStyle(
                                            theme == .retro
                                                ? Color.yellow
                                                : (current ? theme.palette.accent : theme.palette.ink))
                                        Text(library.displayName(group)).truncationMode(.middle).fontWeight(
                                            current ? .semibold : .regular
                                        ).lineLimit(
                                            1)
                                        if group.id == library.defaultID {
                                            Image(systemName: "house.fill").font(.caption2)
                                                .accessibilityLabel("Default local space")
                                        }
                                        Spacer(minLength: 0)
                                        if current { Image(systemName: "checkmark").font(.caption.bold()) }
                                    }.frame(height: 40).contentShape(Rectangle())
                                }
                                Button {
                                    manage = group
                                } label: {
                                    Image(systemName: "ellipsis").frame(width: 34, height: 40).contentShape(
                                        Rectangle())
                                }
                                .accessibilityLabel("Manage " + group.name)
                            }.padding(.horizontal, 9)
                                .foregroundStyle(current ? theme.palette.accent : theme.palette.ink)
                                .panel(
                                    theme.palette,
                                    fill: current ? theme.palette.accent.opacity(0.12) : .clear, radius: 11,
                                    inset: current
                                )
                                .overlay {
                                    if dropTarget == group.id {
                                        RoundedRectangle(cornerRadius: 11).stroke(
                                            theme.palette.accent, lineWidth: 2)
                                    }
                                }
                                .dropDestination(for: DocumentDrag.self) { items, _ in
                                    guard items.count == 1, let item = items.first,
                                        item.workspace == library.workspace,
                                        let source = library.activeID, source != group.id, !library.busy
                                    else { return false }
                                    Task {
                                        do {
                                            try await library.move(item.id, from: source, to: group.id)
                                        } catch { library.problem = error.localizedDescription }
                                    }
                                    return true
                                } isTargeted: { hovering in
                                    if hovering && !current {
                                        dropTarget = group.id
                                    } else if dropTarget == group.id {
                                        dropTarget = nil
                                    }
                                }
                                .id(group.id)
                        }
                    }
                }.frame(height: CGFloat(min(3, library.groups.count) * 44))
                    .onChange(of: library.activeID, initial: true) { _, id in
                        if let id { reader.scrollTo(id) }
                    }
            }
            HStack {
                Text(library.active?.name ?? "").lineLimit(1)
                Text("·  " + String(library.visible.count)).foregroundStyle(theme.palette.muted)
                Spacer()
                Button {
                    showTrash = true
                } label: {
                    Image(systemName: "trash").frame(width: 34, height: 32)
                }.accessibilityLabel("Open Trash")
            }.font(.subheadline.weight(.medium))
        }.sheet(isPresented: $adding) { AddGroup().environmentObject(library) }
            .sheet(item: $manage) { GroupOptions(group: $0).environmentObject(library) }
    }
}

struct DocumentList: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") var theme = Theme.black
    var palette: Palette { theme.palette }

    @ViewBuilder func row(_ page: Page) -> some View {
        let highlighted = palette.retro && library.selected == page.id
        let color = highlighted ? palette.onAccent : palette.hue(page.kind)
        Button {
            library.selected = page.id
            library.editorOpen = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: page.kind.icon).font(.system(size: 17, weight: .medium))
                    .frame(width: 36, height: 38).foregroundStyle(color)
                    .background(
                        color.opacity(0.11), in: RoundedRectangle(cornerRadius: palette.retro ? 0 : 10))
                VStack(alignment: .leading, spacing: 6) {
                    Text(page.label).font(.body.weight(.semibold)).foregroundStyle(
                        highlighted ? palette.onAccent : palette.ink)
                    Text(page.summary).font(.subheadline).foregroundStyle(
                        highlighted ? palette.onAccent : palette.muted)
                }.lineLimit(1)
                Spacer(minLength: 0)
                if library.dirty.contains(page.id) {
                    Image(systemName: "circle.fill").font(.caption2).foregroundStyle(palette.warm)
                }
            }.padding(12).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .draggable(DocumentDrag(workspace: library.workspace, id: page.id)) {
                Label(page.label, systemImage: page.kind.icon).lineLimit(1).padding(10)
            }
            .contextMenu {
                MoveMenu(page: page)
                trashButton(page)
            }
            .accessibilityAction(named: "Move to Trash") { Task { await library.discard(page) } }
    }
    func trashButton(_ page: Page) -> some View {
        Button(role: .destructive) {
            Task { await library.discard(page) }
        } label: {
            Label("Move to Trash", systemImage: "trash")
        }
    }
    var body: some View {
        Group {
            #if os(iOS)
                List {
                    ForEach(library.visible) { page in
                        row(page)
                            .panel(
                                palette,
                                fill: palette.retro && library.selected == page.id
                                    ? palette.accent : palette.card, radius: 14, inset: true
                            )

                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                            .swipeActions { trashButton(page) }
                    }
                }.listStyle(.plain).scrollContentBackground(.hidden)
                    .refreshable { await library.refresh() }
            #else
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(library.visible) { page in
                            row(page)
                                .panel(
                                    palette,
                                    fill: library.selected == page.id
                                        ? palette.accent.opacity(palette.retro ? 1 : 0.13)
                                        : (palette.retro ? palette.card : .clear), radius: 14, inset: true)

                        }
                    }
                }
            #endif
        }.overlay(alignment: .top) {
            if library.visible.isEmpty {
                Text(library.pages.isEmpty ? "Create your first note, list or board below." : "No matches")
                    .foregroundStyle(palette.muted).padding(.top, 30)
            }
        }
    }
}

struct TrashSheet: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @State private var problem = ""
    @State private var loading = true
    var body: some View {
        VStack {
            HStack {
                Text("Trash").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }
            }.padding()
            if !problem.isEmpty { Text(problem).foregroundStyle(.red).padding() }
            if loading {
                ProgressView()
            } else if library.trash.isEmpty {
                ContentUnavailableView("Trash is empty", systemImage: "trash")
            } else {
                List(library.trash, id: \.id) { item in
                    HStack {
                        Text(Page(file: item.id, content: item.content).label)
                        Spacer()
                        Button("Restore") {
                            Task {
                                do {
                                    try await library.restore(item)
                                    problem = ""
                                } catch { problem = error.localizedDescription }
                            }
                        }.buttonStyle(.bordered)
                    }.padding(.vertical, 4)
                }
            }
        }.disabled(library.busy).interactiveDismissDisabled(library.busy)
            .task {
                do { try await library.loadTrash() } catch { problem = error.localizedDescription }
                loading = false
            }
            #if os(macOS)
                .frame(width: 480, height: 390)
            #endif
    }
}
