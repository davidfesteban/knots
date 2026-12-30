#if DEBUG
    import SwiftUI

    @MainActor enum PreviewData {
        static let args = CommandLine.arguments
        static var enabled: Bool { args.contains("--preview") }

        #if os(macOS)
            static func testModel() async -> Never {
                let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
                let files = ModelFiles(root: root)
                var status: Int32 = 1
                do {
                    let model = LocalModel(files: files)
                    model.install()
                    var points = Set<Int>()
                    while let progress = model.progress {
                        points.insert(Int(progress * 100))
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    guard model.installed else { throw Issue.message(model.error ?? "Download failed") }
                    print("Sampled download percentages", points.sorted())
                    let result = try await model.edit(
                        "Replace Monday with Friday. Return the revised Markdown only. Keep the title.",
                        document: "# Trip\n\nLeave Monday.")
                    guard result.contains("Friday"), result.contains("# Trip"), !result.contains("Monday")
                    else {
                        throw Issue.message("Unexpected output for the demo note: " + result)
                    }
                    model.remove()
                    guard !files.installed else { throw Issue.message("Model removal failed.") }
                    print("Verified download, on-device Qwen edit and removal passed")
                    status = 0
                } catch { print(error.localizedDescription) }
                try? FileManager.default.removeItem(at: root)
                exit(status)
            }

            static func prepareFixture() -> Bool {
                // The SDK test re-signs a disposable bundle. A security-scoped bookmark
                // must be issued by the same app that subsequently resolves it.
                if Bundle.main.bundleIdentifier?.hasPrefix("local.knots.test.") == true,
                    args.dropFirst().first == "--fixture"
                {
                    do {
                        let linked = try args.dropFirst(2).map { path in
                            let folder = Folder(URL(fileURLWithPath: path, isDirectory: true))
                            return NotebookGroup(name: folder.name, bookmark: try folder.bookmark())
                        }
                        UserDefaults.standard.set(
                            try JSONEncoder().encode(linked), forKey: GroupStore.groupsKey)
                        UserDefaults.standard.synchronize()
                        return true
                    } catch { exit(1) }
                }
                return false
            }
        #endif

        static func populate(_ library: Library) async {
            let path = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString)
            let personal = path.appendingPathComponent("Knots", isDirectory: true)
            try? FileManager.default.createDirectory(at: personal, withIntermediateDirectories: true)
            await library.choose(personal, makeDefault: true, examples: true)
            if args.contains("--groups"), let home = library.home {
                let other = path.appendingPathComponent("Ideas")
                try? FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
                await library.choose(other)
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
            }

            #if os(macOS)
                if args.contains("--capture") { capture() }
            #endif
        }

        #if os(macOS)
            private static func capture() {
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
    }
#endif
