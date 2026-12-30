import SwiftUI

struct Editor: View {
    @AppStorage("theme") var theme = Theme.black
    var palette: Palette { theme.palette }
    @Binding var page: Page
    @Binding var assist: Bool
    @AppStorage private var hideDone: Bool

    init(page: Binding<Page>, assist: Binding<Bool>, group: UUID?) {
        _page = page
        _assist = assist
        let key = "hideDone." + (group?.uuidString ?? "local") + "." + page.wrappedValue.id
        _hideDone = AppStorage(wrappedValue: false, key)
    }

    @EnvironmentObject var library: Library
    @Environment(\.scenePhase) private var phase
    @FocusState private var focus: Field?
    @State private var draft = ""
    @State private var editing: Row?
    @State private var name = ""
    @State private var column: UUID?
    @State private var naming = false
    @State private var entryLane: UUID?
    @State private var newCard = ""
    @State private var visibleLane: UUID?
    enum Field: Hashable {
        case title, body, item
        case card(UUID)
        case row(UUID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                #if os(iOS)
                    Button {
                        commitEntry()
                        library.editorOpen = false
                    } label: {
                        Image(systemName: "chevron.left").font(.headline).frame(width: 28, height: 42)
                    }.accessibilityLabel("Back")
                #endif
                Label(page.kind.name, systemImage: page.kind.icon).font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.retro ? palette.onAccent : palette.hue(page.kind))
                Spacer()
                Circle().fill(palette.muted).frame(width: 6, height: 6)
                    .opacity(library.dirty.contains(page.id) ? 1 : 0)
                    .accessibilityLabel("Saving").accessibilityHidden(!library.dirty.contains(page.id))
                Button {
                    library.undoEdit(page.id)
                } label: {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 18, weight: .medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.disabled(!library.canUndo(page)).opacity(library.canUndo(page) ? 1 : 0.36)
                    .accessibilityLabel("Undo last edit").help("Undo last edit")
                #if os(macOS)
                    Button {
                        commitEntry()
                        let target = page
                        Task { await library.discard(target) }
                    } label: {
                        Image(systemName: "trash").frame(width: 30, height: 36)
                    }
                    .accessibilityLabel("Move to Trash").help("Move to Trash (⌘⌫)")
                #endif
                Menu {
                    Button {
                        assist = true
                    } label: {
                        Label("Edit with AI", systemImage: "sparkles")
                    }
                    CutDocumentButton(page: page)
                    MoveMenu(page: page, prepare: commitEntry)
                    ShareLink(item: page.source) {
                        Label("Share Markdown", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        commitEntry()
                        let target = page
                        Task { await library.discard(target) }
                    } label: {
                        Label("Move to Trash", systemImage: "trash")
                    }
                    if page.kind == .board { Button("Add column") { rename(nil) } }
                    Button("Save now") {
                        commitEntry()
                        Task { await library.refresh() }
                    }
                    Text(library.status)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 28, height: 36)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
                    "More options")
            }.titleStrip(palette).padding(.bottom, 19)
            if page.raw {
                Text(page.title).font(.title2.bold())
            } else {
                TextField("Untitled " + page.kind.rawValue, text: $page.title)
                    .font(
                        palette.retro
                            ? .system(size: 27, weight: .bold, design: .monospaced)
                            : .system(size: 33, weight: .semibold, design: .serif)
                    ).focused(
                        $focus, equals: .title
                    ).textFieldStyle(.plain)
                    .onSubmit {
                        switch page.kind {
                        case .list: focus = .item
                        case .note: focus = .body
                        case .board: if let first = page.lanes.first { add(first) }
                        }
                    }
            }
            switch page.kind {
            case .board:
                actionRow.padding(.bottom, 8)
                GeometryReader { geo in
                    VStack(alignment: .leading, spacing: 12) {
                        if geo.size.width < 550 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack {
                                    ForEach(page.lanes) { lane in
                                        let active = (visibleLane ?? page.lanes.first?.id) == lane.id
                                        Button {
                                            withAnimation { visibleLane = lane.id }
                                        } label: {
                                            Text(lane.title).font(.subheadline.weight(.medium)).padding(
                                                .horizontal, 14
                                            ).padding(.vertical, 10)
                                                .foregroundStyle(active ? palette.onAccent : palette.muted)
                                                .panel(
                                                    palette, fill: active ? palette.accent : palette.wash,
                                                    radius: 50, inset: active)
                                        }
                                    }
                                }
                            }.fixedSize(horizontal: false, vertical: true)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(Array(page.lanes.enumerated()), id: \.element.id) { index, lane in
                                    ScrollView(.vertical, showsIndicators: false) {
                                        laneView(lane, index: index).frame(
                                            maxWidth: .infinity, alignment: .topLeading)
                                    }
                                    .frame(
                                        width: geo.size.width < 550
                                            ? geo.size.width - 28 : max(218, (geo.size.width - 28) / 3)
                                    )
                                    .id(lane.id)
                                }
                            }.scrollTargetLayout()
                                .padding(.trailing, geo.size.width < 550 ? 28 : 0)
                        }.scrollTargetBehavior(.viewAligned).scrollPosition(
                            id: $visibleLane, anchor: .leading)
                    }
                }
            case .list: checklist
            case .note:
                Divider().padding(.vertical, 12)
                WritingDesk(source: $page.text, palette: palette, focusBody: focus == .body).padding(
                    palette.retro ? 9 : 0
                ).panel(palette, fill: palette.retro ? palette.card : .clear, radius: 0, inset: true)
            }
        }
        .buttonStyle(.plain).padding(.horizontal, palette.retro ? 12 : margin).padding(
            .vertical, palette.retro ? 10 : 18
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .desktopWindow(palette)
        .alert(column == nil ? "New column" : "Rename column", isPresented: $naming) {
            TextField("Column name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let column, let i = page.lanes.firstIndex(where: { $0.id == column }) {
                    page.lanes[i].title = name.singleLine
                } else {
                    page.lanes.append(Lane(title: name.singleLine))
                }
            }.disabled(name.singleLine.isEmpty)
        }
        .sheet(item: $editing) { row in
            CardEdit(row: row, page: $page)
        }
        .onReceive(library.finishEntries) { commitEntry() }
        .onChange(of: phase) { _, state in
            if state != .active { commitEntry() }
        }
        .onChange(of: focus) { old, next in
            if case .row(let id) = old { library.finishRowEditing(page.id, row: id) }
            if old == .item && !draft.singleLine.isEmpty {
                appendItem()
                focus = next
            }
            if case .card(let id) = old, !newCard.singleLine.isEmpty {
                appendCard(id)
                focus = next
            }
        }
        .onAppear { if page.title.isEmpty && !page.raw { focus = .title } }
        .onDisappear {
            commitEntry()
            let id = page.id
            let ticket = library.workspace
            library.finishRowEditing(id)
            Task {
                guard ticket == library.workspace else { return }
                await library.flush(id)
                library.closeDraft(id)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    var margin: CGFloat {
        #if os(macOS)
            30
        #else
            20
        #endif
    }

    private var actionRow: some View {
        let compactCount = page.kind == .list ? "\(page.done)/\(page.rows.count)" : "\(page.count) cards"
        return ViewThatFits(in: .horizontal) {
            actions(summary: page.summary)
            actions(summary: compactCount)
            actions(summary: compactCount).labelStyle(.iconOnly)
        }
        .font(.subheadline)
        .foregroundStyle(palette.accent)
        .lineLimit(1)
    }

    private func actions(summary: String) -> some View {
        HStack(spacing: 12) {
            Text(summary).foregroundStyle(palette.muted).accessibilityLabel(page.summary)
            Spacer(minLength: 0)
            if page.kind == .list || page.lanes.contains(where: \.isDone) {
                Button {
                    commitEntry()
                    hideDone.toggle()
                } label: {
                    Label(hideDone ? "Show done" : "Hide done", systemImage: hideDone ? "eye" : "eye.slash")
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .help(hideDone ? "Show done" : "Hide done")
            }
            if page.kind == .list {
                Button {
                    commitEntry()
                    library.copyAsBoard()
                } label: {
                    Label("Copy as board", systemImage: Kind.board.icon)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.disabled(page.isEmpty).help("Copy as board")
            } else {
                Button {
                    rename(nil)
                } label: {
                    Label("Column", systemImage: "plus")
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel("Add column").help("Add column")
            }
        }
    }

    var checklist: some View {
        VStack(alignment: .leading, spacing: 0) {
            actionRow
            ProgressView(value: Double(page.done), total: Double(max(1, page.rows.count))).tint(
                palette.accent
            ).padding(.bottom, 18)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(page.rows) { row in
                        if !hideDone || !row.checked {
                            HStack(spacing: 14) {
                                Button {
                                    if let index = page.rows.firstIndex(where: { $0.id == row.id }) {
                                        page.rows[index].checked.toggle()
                                    }
                                } label: {
                                    Image(
                                        systemName: palette.retro
                                            ? (row.checked ? "checkmark.square.fill" : "square")
                                            : (row.checked ? "checkmark.circle.fill" : "circle")
                                    ).font(
                                        .system(size: 23)
                                    )
                                    .foregroundStyle(row.checked ? palette.accent : palette.muted)
                                }.accessibilityLabel(row.checked ? "Reopen" : "Complete")
                                TextField(
                                    "Item",
                                    text: Binding(
                                        get: { page.rows.first { $0.id == row.id }?.text ?? row.text },
                                        set: { value in
                                            guard let index = page.rows.firstIndex(where: { $0.id == row.id })
                                            else { return }
                                            page.rows[index].text = value
                                        })
                                )
                                .focused($focus, equals: .row(row.id))
                                .onSubmit { focus = nil }
                                .strikethrough(row.checked)
                                .foregroundStyle(row.checked ? palette.muted : palette.ink)
                                Button {
                                    let id = row.id
                                    page.rows.removeAll { $0.id == id }
                                } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(palette.muted).padding(
                                        5)
                                }.accessibilityLabel("Remove item")
                            }.padding(.vertical, 12)
                            Divider()
                        }
                    }
                    HStack(spacing: 14) {
                        Button {
                            appendItem()
                            focus = .item
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.system(size: 23)).foregroundStyle(
                                palette.accent)
                        }.accessibilityLabel("Add item")
                        TextField("Add an item", text: $draft).onSubmit(appendItem).focused(
                            $focus, equals: .item
                        ).submitLabel(.next)
                    }.padding(.vertical, 14)
                }.font(.system(size: 17)).textFieldStyle(.plain)
            }.defaultScrollAnchor(.top)
        }.padding(.top, 12)
    }

    func commitEntry() {
        if let lane = entryLane { appendCard(lane) }
        if !draft.singleLine.isEmpty { appendItem() }
    }
    func appendItem() {
        let items = draft.split(whereSeparator: \.isNewline).map { String($0).singleLine }.filter {
            !$0.isEmpty
        }
        page.rows += items.map { Row(text: $0) }
        draft = ""
        focus = .item
    }

    func laneView(_ lane: Lane, index: Int) -> some View {
        let color: Color = [palette.warm, palette.cool, palette.accent][index % 3]
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if !palette.retro { Circle().fill(color).frame(width: 9, height: 9) }
                Text(lane.title).font(.headline).lineLimit(1)
                Text("\(lane.cards.count)").font(.caption.weight(.medium)).foregroundStyle(
                    palette.retro ? palette.onAccent : color
                ).padding(
                    .horizontal, 7
                ).padding(.vertical, 3).background(color.opacity(0.1), in: Capsule())
                Spacer()
                Menu {
                    Button("Rename column") { rename(lane) }
                    Button("Remove empty column", role: .destructive) {
                        page.lanes.removeAll { $0.id == lane.id }
                    }.disabled(!lane.cards.isEmpty || page.lanes.count == 1)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 25, height: 30)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
                    "Edit column")
            }.padding(.horizontal, 4).titleStrip(palette)
            if hideDone && lane.isDone {
                Text("\(lane.cards.count) hidden").font(.caption).foregroundStyle(palette.muted)
            }
            ForEach(hideDone && lane.isDone ? [] : lane.cards) { card in
                HStack(spacing: 5) {
                    Button {
                        editing = card
                    } label: {
                        Text(card.text).font(.system(size: 16, weight: .medium)).multilineTextAlignment(
                            .leading
                        ).lineSpacing(3)
                            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).contentShape(
                                Rectangle())
                    }
                    Menu {
                        Button("Edit card") { editing = card }
                        Section("Move to") {
                            ForEach(page.lanes) { target in
                                if target.id != lane.id {
                                    Button(target.title) { page.move(card.id, to: target.id) }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right").foregroundStyle(palette.muted).frame(
                            width: 25, height: 36)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
                        "Move card")
                }
                .padding(13).panel(palette, fill: palette.card, radius: 13, inset: true)
                .shadow(color: .black.opacity(0.055), radius: 3, y: 2).draggable(
                    card.id.uuidString)
            }
            if entryLane == lane.id {
                HStack {
                    TextField("Card title", text: $newCard).textFieldStyle(.plain).focused(
                        $focus, equals: .card(lane.id)
                    ).onSubmit { appendCard(lane.id) }
                    Button {
                        appendCard(lane.id)
                    } label: {
                        Image(systemName: "plus.circle.fill").foregroundStyle(palette.accent).font(.title2)
                    }
                }.padding(12).panel(palette, fill: palette.card, radius: 12, inset: true)
            } else {
                Button {
                    add(lane)
                } label: {
                    Label("Add card", systemImage: "plus").font(.body.weight(.medium)).foregroundStyle(
                        palette.muted
                    ).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).padding(.leading, 7)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(palette.retro ? 6 : 12).panel(
            palette, fill: palette.retro ? palette.wash : color.opacity(0.065), radius: 19
        )
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init(uuidString:)) else { return false }
            page.move(id, to: lane.id)
            return true
        }
    }

    func rename(_ lane: Lane?) {
        column = lane?.id
        name = lane?.title ?? ""
        naming = true
    }
    func add(_ lane: Lane) {
        if lane.isDone { hideDone = false }
        if let old = entryLane { appendCard(old) }
        entryLane = lane.id
        DispatchQueue.main.async { focus = .card(lane.id) }
    }
    func appendCard(_ id: UUID) {
        guard let i = page.lanes.firstIndex(where: { $0.id == id }), !newCard.singleLine.isEmpty else {
            return
        }
        page.lanes[i].cards.append(Row(text: newCard.singleLine))
        newCard = ""
        focus = .card(id)
    }
}

struct CardEdit: View {
    @State var row: Row
    @Binding var page: Page
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Edit card").font(.title2.bold())
            TextField("Title", text: $row.text, axis: .vertical).textFieldStyle(.roundedBorder)
            HStack {
                Button("Delete", role: .destructive) { commit(remove: true) }
                Spacer()
                Button("Cancel") { dismiss() }
                Button(row.text.singleLine.isEmpty ? "Remove empty card" : "Save") {
                    commit(remove: row.text.singleLine.isEmpty)
                }.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(minWidth: 300).presentationDetents([.medium])
    }
    func commit(remove: Bool) {
        for index in page.lanes.indices {
            if let i = page.lanes[index].cards.firstIndex(where: { $0.id == row.id }) {
                if remove {
                    page.lanes[index].cards.remove(at: i)
                } else {
                    page.lanes[index].cards[i].text = row.text.singleLine
                }
                break
            }
        }
        dismiss()
    }
}
