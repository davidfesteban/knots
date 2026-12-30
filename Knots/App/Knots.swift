import AppIntents
import SwiftUI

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
                if CommandLine.arguments.dropFirst().first == "--test-model",
                    Bundle.main.bundleIdentifier?.hasPrefix("local.knots.test.") == true
                {
                    Task { await PreviewData.testModel() }
                    dispatchMain()
                }
                if PreviewData.prepareFixture() { return }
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
    private let writing = WritingService()
    @StateObject private var library: Library

    init() {
        var defaults = UserDefaults.standard
        #if DEBUG
            if PreviewData.enabled || PreviewData.args.contains("--onboarding") {
                defaults = UserDefaults(suiteName: "Knots.preview." + UUID().uuidString)!
            }
        #endif
        let library = Library(defaults: defaults)
        _library = StateObject(wrappedValue: library)
        let shortcuts = ShortcutLibrary(store: GroupStore(defaults: defaults), library: library)
        AppDependencyManager.shared.add(dependency: shortcuts)
    }

    var body: some Scene {
        #if os(macOS)
            Window("Knots", id: "main") {
                Root(writing: writing).environmentObject(library).onAppear { guardDelegate.library = library }
                    .frame(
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
            WindowGroup { Root(writing: writing).environmentObject(library) }
        #endif
    }
}
