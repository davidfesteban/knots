import SwiftUI

/// Exercise the real Mac editor offscreen, including SwiftUI's proposed width and scroll viewport.
@main enum EditorLayout {
    @MainActor static func main() {
        _ = NSApplication.shared
        let text = (0..<1626).map { row in
            row % 150 == 0
                ? "## Section"
                : (row % 3 == 2 ? "" : "Line \(row) with enough words to wrap on a narrow screen.")
        }.joined(separator: "\n")
        let host = NSHostingView(
            rootView: WritingDesk(
                source: .constant(text), palette: Theme.black.palette, focusBody: false))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 600),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -3000, y: 0))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        func editor(_ view: NSView) -> NSTextView? {
            if let text = view as? NSTextView { return text }
            for child in view.subviews {
                if let text = editor(child) { return text }
            }
            return nil
        }
        for width in [740, 330, 800] {
            window.setContentSize(NSSize(width: width, height: 600))
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            host.layoutSubtreeIfNeeded()
            guard let view = editor(host), let layout = view.layoutManager, let container = view.textContainer
            else { fatalError("Missing Mac note editor") }
            layout.ensureLayout(for: container)
            let first = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
            precondition(view.visibleRect.intersects(first), "First line is outside the viewport")
            precondition(view.bounds.height >= layout.usedRect(for: container).maxY, "Last line is clipped")
        }
        print("Long note layout and window resizing passed")
    }
}
