import SwiftUI
import UniformTypeIdentifiers

struct Mark: View {
    var body: some View {
        Image("Mark").resizable().frame(width: 36, height: 36).clipShape(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
        ).accessibilityHidden(true)
    }
}

#if os(macOS)
    @MainActor final class QuitGuard: NSObject, NSApplicationDelegate {
        weak var library: Library?
        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            guard let library, !library.dirty.isEmpty else { return .terminateNow }
            Task {
                await library.flushAll()
                while library.writing { try? await Task.sleep(for: .milliseconds(100)) }
                sender.reply(toApplicationShouldTerminate: library.dirty.isEmpty)
            }
            return .terminateLater
        }
    }
#endif

@main enum Launcher {
    @MainActor static func main() {
        #if os(macOS)
            #if DEBUG
                // The SDK test re-signs a disposable bundle. A security-scoped bookmark
                // must be issued by the same app that subsequently resolves it.
                if Bundle.main.bundleIdentifier?.hasPrefix("local.knots.test.") == true,
                    CommandLine.arguments.dropFirst().first == "--fixture"
                {
                    do {
                        let linked = try CommandLine.arguments.dropFirst(2).map { path in
                            let folder = Folder(URL(fileURLWithPath: path, isDirectory: true))
                            return NotebookGroup(name: folder.name, bookmark: try folder.bookmark())
                        }
                        UserDefaults.standard.set(try JSONEncoder().encode(linked), forKey: "groups.v1")
                        UserDefaults.standard.synchronize()
                        return
                    } catch { exit(1) }
                }
            #endif
            if CommandLine.arguments.dropFirst().first == "--mcp" {
                Task.detached {
                    await LocalMCP.run()
                    exit(0)
                }
                dispatchMain()
            }
        #endif
        if UserDefaults.standard.string(forKey: "theme") == "Beige" {
            UserDefaults.standard.set(Theme.retro.rawValue, forKey: "theme")
        }
        Knots.main()
    }
}

struct Knots: App {
    #if os(macOS)
        @NSApplicationDelegateAdaptor(QuitGuard.self) var guardDelegate
    #endif
    @StateObject private var library: Library = {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview")
                || ProcessInfo.processInfo.arguments.contains("--onboarding")
            {
                return Library(defaults: UserDefaults(suiteName: "Knots.preview." + UUID().uuidString)!)
            }
        #endif
        return Library()
    }()
    var body: some Scene {
        #if os(macOS)
            Window("Knots", id: "main") {
                Root().environmentObject(library).onAppear { guardDelegate.library = library }.frame(
                    minWidth: 900, minHeight: 560)
            }
            .defaultSize(width: 1170, height: 740)
            .commands {
                CommandGroup(after: .newItem) {
                    Button("Move to Trash") {
                        if let current = library.current { Task { await library.discard(current) } }
                    }.keyboardShortcut(.delete, modifiers: .command).disabled(
                        library.current == nil || library.busy)
                }
                CommandGroup(replacing: .newItem) {
                    ForEach(Kind.allCases, id: \.self) { kind in
                        Button("New \(kind.name)") { library.create(kind) }
                            .keyboardShortcut(kind == .note ? "n" : kind == .list ? "l" : "b")
                            .disabled(library.busy || library.shelf == nil)
                    }
                }
            }
        #else
            WindowGroup { Root().environmentObject(library) }
        #endif
    }
}

struct Root: View {
    @AppStorage("theme") var theme = Theme.black
    var palette: Palette { theme.palette }
    @State private var showTrash = false
    @EnvironmentObject var library: Library
    @Environment(\.scenePhase) var phase
    @State private var settings = false
    @State private var assist = false
    @State private var started = false
    var body: some View {
        Group {
            if library.shelf == nil {
                Onboarding(settings: $settings)
            } else {
                #if os(macOS)
                    HStack(spacing: 0) {
                        sidebar.frame(width: 304).background(palette.wash.opacity(0.55))
                        Divider()
                        editor
                    }
                #else
                    NavigationStack {
                        sidebar.navigationDestination(isPresented: $library.editorOpen) {
                            editor.navigationBarBackButtonHidden().toolbar(.hidden, for: .navigationBar)
                        }
                    }
                #endif
            }
        }
        .background(Backdrop()).foregroundStyle(palette.ink).tint(palette.accent)
        .preferredColorScheme(palette.dark ? .dark : .light)
        .disabled(library.busy)
        .overlay { if library.busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .sheet(isPresented: $settings) { Preferences().environmentObject(library) }
        .sheet(isPresented: $showTrash) { TrashSheet().environmentObject(library) }
        .sheet(isPresented: $assist) {
            if let page = library.current {
                Assistant(page: page, group: library.activeID).environmentObject(library)
            }
        }
        .alert(
            "Knots",
            isPresented: Binding(get: { library.problem != nil }, set: { if !$0 { library.problem = nil } })
        ) {
            if !library.dirty.isEmpty {
                Button("Save draft as a copy") { library.copyDraft() }
                Button("Retry save") { Task { await library.flushAll() } }
            }
            Button("Close", role: .cancel) {}
        } message: {
            Text(library.problem ?? "")
        }
        .task {
            guard !started else { return }
            started = true
            #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--preview") {
                    let path = FileManager.default.temporaryDirectory.appendingPathComponent(
                        UUID().uuidString)
                    await library.createLocalHome(name: "Personal", examples: true, root: path)
                    if args.contains("--groups"), let home = library.home {
                        let other = path.appendingPathComponent("Ideas")
                        try? FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
                        await library.choose(other, name: "Ideas")
                        await library.select(home)
                    }
                    if args.contains("--board") || args.contains("--list") {
                        library.selected =
                            library.pages.first(where: {
                                $0.kind == (args.contains("--board") ? .board : .list)
                            })?.id
                        library.editorOpen = true
                    }
                    if args.contains("--writing") {
                        var table = NotePart(kind: .table)
                        table.grid.rows = [
                            ["January", "120"], ["February", "180"], ["March", "150"],
                            ["Total", "=SUM(B1:B3)"],
                        ]
                        let chart = NotePart(kind: .chart, table: table.id)
                        let code = NotePart(
                            kind: .code,
                            text:
                                "let target = 200\nlet name = \"Workshop\"\n// Check the target\nif target > 0 {\n    print(name)\n}"
                        )
                        library.create(.note)
                        if var page = library.current {
                            page.title = "Studio journal"
                            let intro = "## This quarter\nBookings grew in **February**."
                            if args.contains("--visuals") {
                                page.text = intro + code.markdown
                            } else if args.contains("--plot") {
                                page.text = chart.markdown + table.markdown
                            } else if args.contains("--tools") {
                                page.text = intro + "\n\n### Next steps\nPrepare a spring workshop."
                            } else {
                                page.text = intro + table.markdown + chart.markdown
                            }
                            library.update(page)
                        }
                        if args.contains("--ask") { assist = true }
                    }
                    if args.contains("--settings") { settings = true }
                    #if os(macOS)
                        if args.contains("--capture") { capture() }
                    #endif
                    return
                }
            #endif
            await library.start()
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { break }
                if phase == .active { await library.poll() }
            }
        }
        .onChange(of: phase) { _, state in
            Task {
                if state != .active {
                    await library.flushAll()
                } else {
                    await library.poll()
                }
            }
        }
    }

    #if os(macOS) && DEBUG
        private func capture() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let window = NSApp.windows.first(where: { $0.title == "Knots" })
                guard let view = (window?.attachedSheet ?? window)?.contentView,
                    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { return }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(
                    to: URL(fileURLWithPath: NSTemporaryDirectory() + "knots-preview.png"))
                NSApplication.shared.terminate(nil)
            }
        }
    #endif

    @ViewBuilder var editor: some View {
        if let page = library.current {
            let group = library.activeID
            Editor(
                page: Binding(
                    get: { library.pages.first(where: { $0.id == page.id }) ?? page },
                    set: { if library.activeID == group { library.update($0) } }), assist: $assist
            )
            .id((library.activeID?.uuidString ?? "") + page.id).environmentObject(library)
        } else {
            VStack(spacing: 14) {
                Mark()
                Text("A fresh page").font(.title2.bold())
                Text("Choose Note, List or Board to begin.").foregroundStyle(palette.muted)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Mark()
                Text("Knots").font(
                    palette.retro
                        ? .system(size: 23, weight: .bold, design: .monospaced)
                        : .system(size: 30, weight: .semibold, design: .serif))
                Spacer()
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
                    }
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
    }
}
