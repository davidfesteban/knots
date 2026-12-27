import SwiftUI

struct Root: View {
    let writing: WritingService
    @AppStorage("theme") var theme = Theme.black
    var palette: Palette { theme.palette }
    @AppStorage("aiProvider") private var provider = WritingService.Provider.fallback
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
                        Sidebar(settings: $settings, showTrash: $showTrash, palette: palette).frame(
                            width: 304
                        ).background(palette.wash.opacity(0.55))
                        Divider()
                        editor
                    }
                #else
                    NavigationStack {
                        Sidebar(settings: $settings, showTrash: $showTrash, palette: palette)
                            .navigationDestination(isPresented: $library.editorOpen) {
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
                Assistant(page: page, group: library.activeID, writing: writing, provider: provider)
                    .environmentObject(library)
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
                if PreviewData.enabled {
                    await PreviewData.populate(library)
                    settings = PreviewData.args.contains("--settings")
                    assist = PreviewData.args.contains("--ask")
                    return
                }
            #endif
            await library.start()
        }
        .task(id: phase) {
            guard phase == .active else { return }
            // Some file providers deliver no directory events for in-place edits.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { break }
                await library.poll()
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

    @ViewBuilder var editor: some View {
        if let page = library.current {
            let group = library.activeID
            Editor(
                page: Binding(
                    get: { library.pages.first(where: { $0.id == page.id }) ?? page },
                    set: { if library.activeID == group { library.update($0) } }), assist: $assist,
                group: group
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
}
