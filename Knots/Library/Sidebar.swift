import SwiftUI

struct Sidebar: View {
    @EnvironmentObject var library: Library
    @Binding var settings: Bool
    @Binding var showTrash: Bool
    let palette: Palette
    @State private var dictate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Mark()
                Text("Knots").font(
                    palette.retro
                        ? .system(size: 23, weight: .bold, design: .monospaced)
                        : .system(size: 30, weight: .semibold, design: .serif)
                )
                .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button {
                    dictate = true
                } label: {
                    Image(systemName: "mic").frame(width: 32, height: 38)
                }.accessibilityLabel("New voice note").help("New voice note")
                Button {
                    Task { await library.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 32, height: 38)
                }
                .accessibilityLabel("Refresh").disabled(library.shelf == nil)
                Button {
                    settings = true
                } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 32, height: 38)
                }.accessibilityLabel("Settings")
            }.titleStrip(palette)
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search this group", text: $library.query).textFieldStyle(.plain)
                if !library.query.isEmpty {
                    Button {
                        library.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.accessibilityLabel("Clear search")
                }
            }.padding(11).panel(palette, fill: palette.card, radius: 12, inset: true).foregroundStyle(
                palette.muted)
            HStack(spacing: 3) {
                ForEach([Kind?.none, .note, .list, .board], id: \.self) { k in
                    Button {
                        library.filter = k
                    } label: {
                        Text(k.map { $0.name + "s" } ?? "All").font(.subheadline.weight(.medium))
                            .padding(.vertical, 8).frame(maxWidth: .infinity)
                            .foregroundStyle(library.filter == k ? palette.onAccent : palette.muted)
                            .panel(
                                palette, fill: library.filter == k ? palette.accent : Color.clear, radius: 50,
                                inset: library.filter == k)
                    }
                }
            }
            GroupBar(showTrash: $showTrash)
            if library.sync.cloud || library.sync.error != nil {
                Button {
                    if let error = library.sync.detail {
                        library.problem = error
                    } else {
                        Task { await library.refresh() }
                    }
                } label: {
                    Label(
                        library.status,
                        systemImage: library.sync.error == nil ? "icloud" : "exclamationmark.triangle"
                    )
                    .font(.caption).foregroundStyle(library.sync.error == nil ? palette.muted : palette.warm)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let cut = library.cutDocument {
                let ready = cut.group != library.activeID
                HStack(spacing: 8) {
                    Image(systemName: "scissors")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cut.title).fontWeight(.medium).lineLimit(1)
                        if !ready { Text("Choose another group").font(.caption) }
                    }
                    Spacer(minLength: 0)
                    if ready {
                        Button("Paste here") { Task { await library.pasteDocument() } }
                            .fontWeight(.semibold).foregroundStyle(palette.accent)
                    }
                    Button {
                        library.cancelCut()
                    } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 30, height: 36)
                    }.accessibilityLabel("Cancel move")
                }.font(.subheadline).padding(8).panel(palette, fill: palette.card, radius: 12)
            }
            DocumentList()
            if let item = library.removed {
                HStack {
                    Label("Moved to Trash", systemImage: "trash")
                    Spacer()
                    Button("Undo") {
                        Task {
                            do { try await library.restore(item) } catch {
                                library.problem = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(.plain).fontWeight(.bold)
                }.foregroundStyle(palette.onAccent).padding(11).frame(maxWidth: 390)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 15))
            }
            HStack(spacing: 3) {
                ForEach(Kind.allCases, id: \.self) { kind in
                    Button {
                        library.create(kind)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: kind.icon).font(.system(size: 19))
                            Text(kind.name).font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 11).contentShape(Rectangle())
                        .panel(palette, fill: .clear, radius: 0)
                    }.accessibilityLabel("New " + kind.name)
                    if kind != .board { Divider().frame(height: 30).background(.white.opacity(0.28)) }
                }
            }.foregroundStyle(palette.retro ? palette.ink : palette.onAccent).background(
                palette.retro ? palette.wash : palette.accent,
                in: RoundedRectangle(cornerRadius: palette.retro ? 0 : 17))
        }
        .buttonStyle(.plain).padding(.horizontal, palette.retro ? 7 : 18).padding(
            .top, palette.retro ? 6 : 18
        ).padding(.bottom, palette.retro ? 7 : 14)
        .desktopWindow(palette)
        .sheet(isPresented: $dictate) { VoiceNote().environmentObject(library) }
    }
}
