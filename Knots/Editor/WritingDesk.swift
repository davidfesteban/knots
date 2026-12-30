import Charts
import SwiftUI

struct WritingDesk: View {
    @Binding var source: String
    let palette: Palette
    let focusBody: Bool
    @State private var parts: [NotePart]
    @StateObject private var cursor = WritingCursor()
    @State private var panel: Panel?
    @State private var removing: NotePart?
    @State private var scrollTo: UUID?
    enum Panel { case size, insert }

    init(source: Binding<String>, palette: Palette, focusBody: Bool) {
        _source = source
        self.palette = palette
        self.focusBody = focusBody
        _parts = State(initialValue: NotePart.parse(source.wrappedValue))
    }
    private var current: Int {
        parts.firstIndex(where: { $0.id == cursor.part && $0.kind == .prose }) ?? parts.count - 1
    }
    private var tables: [NotePart] { parts.filter { $0.kind == .table } }
    private func persist() { source = parts.map(\.markdown).joined() }
    private func binding(_ block: NotePart) -> Binding<NotePart> {
        Binding(
            get: { parts.first(where: { $0.id == block.id }) ?? block },
            set: { value in
                guard let index = parts.firstIndex(where: { $0.id == block.id }) else { return }
                parts[index] = value
                persist()
            })
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            GeometryReader { geo in
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(parts) { block in
                                let value = binding(block)
                                if block.kind == .prose {
                                    MarkdownField(
                                        text: value.text, id: block.id, palette: palette, cursor: cursor
                                    )
                                    .overlay(alignment: .topLeading) {
                                        if parts.count == 1 && block.text.isEmpty {
                                            Text("Start writing…").font(.system(size: 18)).foregroundStyle(
                                                palette.muted
                                            ).padding(.top, 5).allowsHitTesting(false)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    blockView(block, value: value)
                                }
                            }
                            Color.clear.frame(minHeight: 156, maxHeight: .infinity).contentShape(Rectangle())
                                .onTapGesture {
                                    panel = nil
                                    if let last = parts.last {
                                        cursor.focus(
                                            last.id, at: NSRange(location: last.text.utf16.count, length: 0))
                                    }
                                }
                        }.frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                    }.scrollDismissesKeyboard(.interactively)
                        .onChange(of: scrollTo) { _, id in
                            if let id {
                                withAnimation { reader.scrollTo(id, anchor: .top) }
                                scrollTo = nil
                            }
                        }
                }
            }
            tools.padding(.bottom, 2).padding(.trailing, 2)
        }.onChange(of: focusBody) { _, yes in
            if yes, let first = parts.first { cursor.focus(first.id, at: NSRange(location: 0, length: 0)) }
        }.onChange(of: source) { _, new in
            if new != parts.map(\.markdown).joined() {
                parts = NotePart.parse(new)
                cursor.part = nil
            }
        }
        .confirmationDialog(
            "Remove this block?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { block in
            Button("Remove " + block.kind.rawValue, role: .destructive) { remove(block) }
            Button("Cancel", role: .cancel) {}
        } message: { block in
            Text(
                block.kind == .table
                    ? "Linked charts will need a new table." : "This removes the block from your note.")
        }
        #if DEBUG
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--tools") { panel = .insert }
                if args.contains("--keyboard"), let first = parts.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        cursor.focus(first.id, at: NSRange(location: first.text.utf16.count, length: 0))
                    }
                }
            }
        #endif
    }

    @ViewBuilder func blockView(_ block: NotePart, value: Binding<NotePart>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(block.kind.rawValue.capitalized, systemImage: block.kind.icon).font(
                    .subheadline.weight(.semibold))
                Spacer()
                if block.kind == .code {
                    Picker("Language", selection: value.language) {
                        ForEach(NotePart.languages, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().fixedSize()
                }
                Button {
                    removing = block
                } label: {
                    Image(systemName: "trash").frame(width: 30, height: 30)
                }
                .foregroundStyle(palette.muted).accessibilityLabel("Remove " + block.kind.rawValue)
            }
            switch block.kind {
            case .table: GridEditor(grid: value.grid, palette: palette)
            case .chart: LinkedChart(part: value, tables: tables, palette: palette)
            case .code:
                MarkdownField(
                    text: value.text, id: block.id, palette: palette, language: block.language, cursor: cursor
                )
                .frame(minHeight: 60, alignment: .topLeading)
                .overlay(alignment: .topLeading) {
                    if block.text.isEmpty {
                        Text("Paste or write code…").font(.body.monospaced()).foregroundStyle(palette.muted)
                            .padding(.top, 5).allowsHitTesting(false)
                    }
                }
            case .diagram:
                Text(block.steps.joined(separator: " → ")).textSelection(.enabled)
            case .prose: EmptyView()
            }
        }.padding(14).panel(
            palette, fill: palette.retro ? palette.wash : palette.card, radius: 17, stroke: 0.18
        )
        .padding(1)
    }

    private var tools: some View {
        HStack(alignment: panel == .size ? .top : .bottom, spacing: 8) {
            if let panel {
                HStack(spacing: 0) {
                    if panel == .size {
                        ForEach([FormatAction.heading, .subheading, .body], id: \.self) { action in
                            Button(action.rawValue) { format(action) }
                                .font(.caption.weight(.semibold)).padding(.horizontal, 7).frame(height: 44)
                        }
                    } else {
                        ForEach(NotePart.Kind.allCases.filter { $0 != .prose && $0 != .diagram }, id: \.self)
                        { kind in
                            Button {
                                insert(kind)
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: kind.icon).font(.system(size: 17, weight: .medium))
                                    Text(kind.rawValue.capitalized).font(.system(size: 10, weight: .medium))
                                }.frame(width: 54, height: 54).contentShape(Rectangle())
                            }.accessibilityLabel("Add " + kind.rawValue)
                        }
                    }
                }.padding(.horizontal, 5).panel(
                    palette, fill: palette.retro ? palette.wash : palette.card, radius: 17, stroke: 0.24
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            VStack(spacing: 0) {
                Button {
                    panel = panel == .size ? nil : .size
                } label: {
                    Text("Aa").font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44)
                }.accessibilityLabel("Text size")
                Button {
                    format(.bold)
                } label: {
                    Text("B").font(.system(size: 19, weight: .bold)).frame(width: 44, height: 44)
                }.accessibilityLabel("Bold")
                Button {
                    panel = panel == .insert ? nil : .insert
                } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).rotationEffect(
                        .degrees(panel == .insert ? 45 : 0)
                    ).frame(width: 38, height: 38).panel(palette, fill: palette.accent, radius: 20)
                        .foregroundStyle(
                            palette.onAccent
                        )
                        .frame(width: 44, height: 44)
                }.accessibilityLabel(panel == .insert ? "Close insert menu" : "Insert block")
            }.padding(3).panel(
                palette, fill: palette.retro ? palette.wash : palette.card, radius: 50, stroke: 0.24)
        }.foregroundStyle(palette.ink).buttonStyle(.plain).shadow(
            color: .black.opacity(0.13), radius: 7, y: 3
        )
        .animation(.easeOut(duration: 0.16), value: panel)
    }
    private func selection(in part: NotePart) -> NSRange {
        let n = part.text.utf16.count
        return cursor.part == part.id && NSMaxRange(cursor.selection) <= n
            ? cursor.selection : NSRange(location: n, length: 0)
    }
    private func format(_ action: FormatAction) {
        panel = nil
        let i = current
        let (new, range) = action.apply(parts[i].text, selection: selection(in: parts[i]))
        parts[i].text = new
        persist()
        cursor.focus(parts[i].id, at: range)
    }
    private func insert(_ kind: NotePart.Kind) {
        panel = nil
        var item = NotePart(kind: kind)
        let i = current
        let text = parts[i].text as NSString
        let offset = NSMaxRange(selection(in: parts[i]))
        if kind == .chart {
            item.table = parts[...i].last(where: { $0.kind == .table })?.id ?? tables.first?.id
        }
        let tail = NotePart(text: text.substring(from: offset))
        parts[i].text = text.substring(to: offset)
        parts.insert(contentsOf: [item, tail], at: i + 1)
        persist()
        cursor.part = tail.id
        cursor.selection = NSRange(location: 0, length: 0)
        scrollTo = item.id
        #if os(iOS)
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #else
            NSApp.keyWindow?.makeFirstResponder(nil)
        #endif
    }
    private func remove(_ part: NotePart) {
        guard let i = parts.firstIndex(where: { $0.id == part.id }), i > 0, i + 1 < parts.count else {
            return
        }
        let tail = parts[i + 1].text
        parts[i - 1].text += tail
        parts.removeSubrange(i...i + 1)
        if part.kind == .table {
            for j in parts.indices where parts[j].table == part.id {
                parts[j].table = nil
                parts[j].series = 1
            }
        }
        cursor.part = nil
        persist()
    }
}

private struct GridEditor: View {
    @Binding var grid: Grid
    let palette: Palette
    @FocusState private var editing: Int?
    @State private var noNumbers = false
    @State private var width: CGFloat = 290
    var cellWidth: CGFloat { max(108, (width - 26) / CGFloat(grid.titles.count) - 2) }
    var body: some View {
        let values = grid.values()
        ScrollView(.horizontal) {
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    Text("").frame(width: 24)
                    ForEach(grid.titles.indices, id: \.self) { c in
                        VStack(spacing: 4) {
                            Text(Grid.letter(c)).font(.caption2).foregroundStyle(palette.muted)
                            TextField("Header", text: $grid.titles[c]).font(.subheadline.bold())
                                .textFieldStyle(.plain)
                        }.padding(7).frame(width: cellWidth).background(palette.wash)
                    }
                }
                ForEach(grid.rows.indices, id: \.self) { r in
                    HStack(spacing: 2) {
                        Text(String(r + 1)).font(.caption).foregroundStyle(palette.muted).frame(width: 24)
                        ForEach(grid.titles.indices, id: \.self) { c in
                            let index = r * 26 + c
                            let formula = grid.rows[r][c].hasPrefix("=")
                            TextField(" ", text: $grid.rows[r][c]).textFieldStyle(.plain)
                                .focused($editing, equals: index)
                                .onSubmit { editing = nil }
                                .foregroundStyle(formula && editing != index ? Color.clear : palette.ink)
                                .overlay(alignment: .leading) {
                                    if formula && editing != index {
                                        Text(values[r][c]).lineLimit(1).foregroundStyle(
                                            values[r][c] == "#ERR" ? .red : palette.cool
                                        ).allowsHitTesting(false)
                                    }
                                }.padding(7).frame(width: cellWidth, height: 40).background(
                                    palette.paper.opacity(0.75))
                        }
                    }
                }
            }.font(.subheadline.monospacedDigit()).autocorrectionDisabled()
        }.background(
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size.width, initial: true) { _, w in width = w }
            })
        HStack(spacing: 12) {
            Button("Row", systemImage: "plus") {
                editing = nil
                grid.addRow()
            }.disabled(grid.rows.count >= 200)
            Button("Column", systemImage: "plus") {
                var updated = grid
                updated.titles.append("Value")
                for i in updated.rows.indices { updated.rows[i].append("") }
                grid = updated
            }.disabled(grid.titles.count >= 26)
            Menu {
                ForEach(Grid.Summary.allCases, id: \.self) { summary in
                    Button(summary.rawValue) {
                        editing = nil
                        grid.setSummary(summary)
                        noNumbers = grid.summary != summary
                    }
                }
                if grid.summary != nil {
                    Button("Remove summary", role: .destructive) {
                        editing = nil
                        grid.setSummary(nil)
                    }
                }
            } label: {
                Label("Formula", systemImage: "sum")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .disabled(grid.rows.count >= 200 && grid.summary == nil)
        }.font(.subheadline.weight(.medium))
        Text(
            noNumbers
                ? "Keep labels in column A and enter numbers in another column."
                : "Use Formula to summarize columns. A calculation like =B1/12 fills down as you add rows."
        )
        .onChange(of: grid) { _, _ in noNumbers = false }
        .font(.caption).foregroundStyle(palette.muted)
    }
}

private struct LinkedChart: View {
    @Binding var part: NotePart
    let tables: [NotePart]
    let palette: Palette
    struct Point: Identifiable {
        var id: Int
        var value: Double
    }
    var body: some View {
        if tables.isEmpty {
            Text("Add a table to this note, then select it here.").foregroundStyle(palette.muted)
        } else {
            Picker(
                "Table",
                selection: Binding(
                    get: {
                        tables.contains(where: { $0.id == part.table }) ? part.table : nil
                    },
                    set: { id in
                        var changed = part
                        changed.table = id
                        changed.series = 1
                        part = changed
                    })
            ) {
                Text("Choose a table").tag(UUID?.none)
                ForEach(Array(tables.enumerated()), id: \.element.id) { i, item in
                    Text("\(i+1) · " + item.grid.titles.joined(separator: " / ")).tag(Optional(item.id))
                }
            }
            if let grid = tables.first(where: { $0.id == part.table })?.grid {
                HStack {
                    Picker("Values", selection: $part.series) {
                        ForEach(grid.titles.indices.dropFirst(), id: \.self) { i in
                            Text(grid.titles[i]).tag(i)
                        }
                    }.fixedSize()
                    Picker("Chart", selection: $part.style) {
                        Text("Bars").tag("bar")
                        Text("Line").tag("line")
                    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 145)
                }
                let points = grid.values().prefix(grid.dataCount).enumerated().compactMap {
                    i, row -> Point? in
                    guard row.indices.contains(part.series), let number = Double(row[part.series]),
                        number.isFinite
                    else { return nil }
                    return Point(id: i, value: number)
                }
                if points.isEmpty {
                    Text("Enter numbers in the selected column.").foregroundStyle(palette.muted)
                } else {
                    Chart(points) { point in
                        if part.style == "bar" {
                            BarMark(x: .value("Row", String(point.id)), y: .value("Value", point.value))
                                .cornerRadius(5).foregroundStyle(palette.cool)
                        } else {
                            LineMark(x: .value("Row", String(point.id)), y: .value("Value", point.value))
                                .foregroundStyle(palette.cool)
                            PointMark(x: .value("Row", String(point.id)), y: .value("Value", point.value))
                                .foregroundStyle(palette.cool)
                        }
                    }.chartXAxis {
                        AxisMarks(values: points.map { String($0.id) }) { v in
                            AxisValueLabel {
                                if let key = v.as(String.self), let i = Int(key),
                                    grid.rows.indices.contains(i)
                                {
                                    Text(grid.rows[i][0]).lineLimit(1)
                                }
                            }
                        }
                    }.frame(height: 170)
                }
            }
        }
    }
}
