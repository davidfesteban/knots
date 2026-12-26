import SwiftUI

#if os(macOS)
    private typealias NativeFont = NSFont
    private typealias NativeColor = NSColor
    private typealias NativeText = NSTextView
#else
    private typealias NativeFont = UIFont
    private typealias NativeColor = UIColor
    private typealias NativeText = UITextView
#endif

@MainActor final class WritingCursor: ObservableObject {
    var part: UUID?
    var selection = NSRange(location: 0, length: 0)
    @Published var request: UUID?
    func focus(_ id: UUID, at range: NSRange) {
        part = id
        selection = range
        request = UUID()
    }
}

private enum Highlight {
    static let heading = try! NSRegularExpression(pattern: "(?m)^(#{1,3}) .*$")
    static let bold = try! NSRegularExpression(pattern: #"\*\*[^*\r\n]+\*\*"#)
    static let tokens = try! NSRegularExpression(
        pattern:
            #"(?im)(//.*$|^\s*#.*$|-- .*$)|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|(\b\d+(?:\.\d+)?\b)|\b(?:func|var|let|const|class|struct|enum|type|protocol|import|from|def|async|await|function|return|print|if|else|when|while|for|in|of|try|except|catch|new|true|false|null|nil|self|public|private|select|where|order|by|group|as|insert|into|and|or|echo|do|done|then|fi)\b"#
    )
    static func base(_ palette: Palette, code: Bool) -> [NSAttributedString.Key: Any] {
        let font =
            code
            ? NativeFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            : NativeFont.systemFont(ofSize: 18)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = code ? 3 : 6
        return [.font: font, .foregroundColor: NativeColor(palette.ink), .paragraphStyle: paragraph]
    }
    static func paint(_ storage: NSTextStorage, _ palette: Palette, language: String?, editing: Bool = false)
    {
        let text = storage.string
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(base(palette, code: language != nil), range: full)
        if let language {
            guard language != "text" else { return }
            for hit in tokens.matches(in: text, range: full) {
                let color: Color =
                    hit.range(at: 1).location != NSNotFound
                    ? palette.muted
                    : hit.range(at: 2).location != NSNotFound
                        ? (palette.dark ? .mint : palette.accent)
                        : hit.range(at: 3).location != NSNotFound ? palette.warm : palette.cool
                storage.addAttribute(.foregroundColor, value: NativeColor(color), range: hit.range)
            }
        } else {
            func delimiter(_ range: NSRange) {
                storage.addAttribute(
                    .foregroundColor, value: editing ? NativeColor(palette.muted) : NativeColor.clear,
                    range: range)
                if !editing {
                    storage.addAttribute(.font, value: NativeFont.systemFont(ofSize: 0.1), range: range)
                }
            }
            for hit in heading.matches(in: text, range: full) {
                let size: CGFloat = hit.range(at: 1).length <= 2 ? 26 : 21
                storage.addAttribute(
                    .font, value: NativeFont.systemFont(ofSize: size, weight: .semibold), range: hit.range)
                delimiter(NSRange(location: hit.range.location, length: hit.range(at: 1).length + 1))
            }
            for hit in bold.matches(in: text, range: full) {
                let size =
                    (storage.attribute(.font, at: hit.range.location, effectiveRange: nil) as? NativeFont)?
                    .pointSize ?? 18
                storage.addAttribute(.font, value: NativeFont.boldSystemFont(ofSize: size), range: hit.range)
                for pos in [hit.range.location, NSMaxRange(hit.range) - 2] {
                    delimiter(NSRange(location: pos, length: 2))
                }
            }
        }
    }
}

struct MarkdownField {
    @Binding var text: String
    var id: UUID
    var palette: Palette
    var language: String? = nil
    @ObservedObject var cursor: WritingCursor
    @MainActor final class Coordinator: NSObject {
        var parent: MarkdownField
        var updating = false
        var focused = false
        func toggle(_ state: Bool, _ storage: NSTextStorage?) {
            focused = state
            guard let storage, !updating, parent.language == nil else { return }
            updating = true
            Highlight.paint(storage, parent.palette, language: nil, editing: state)
            updating = false
        }
        var lastRequest: UUID?
        init(_ field: MarkdownField) { parent = field }
        func remember(_ range: NSRange) {
            guard !updating, parent.language == nil else { return }
            parent.cursor.part = parent.id
            parent.cursor.selection = range
        }
        fileprivate func update(_ field: MarkdownField, _ view: NativeText) {
            let paint = field.palette.paper != parent.palette.paper || field.language != parent.language
            parent = field
            updating = true
            defer { updating = false }
            #if os(macOS)
                guard !view.hasMarkedText(), let storage = view.textStorage else { return }
            #else
                guard view.markedTextRange == nil else { return }
                let storage = view.textStorage
            #endif
            let changed = storage.string != field.text
            if changed {
                storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: field.text)
            }
            if changed || paint {
                Highlight.paint(storage, field.palette, language: field.language, editing: focused)
            }
            if storage.length == 0 {
                view.typingAttributes = Highlight.base(field.palette, code: field.language != nil)
            }
            guard let request = field.cursor.request, lastRequest != request else { return }
            lastRequest = request
            guard field.cursor.part == field.id else { return }
            let target = field.cursor.selection
            DispatchQueue.main.async { [weak view] in
                guard let view, NSMaxRange(target) <= storage.length, field.cursor.request == request else {
                    return
                }
                #if os(macOS)
                    view.window?.makeFirstResponder(view)
                    view.setSelectedRange(target)
                #else
                    view.becomeFirstResponder()
                    view.selectedRange = target
                #endif
            }
        }
        func edit(_ storage: NSTextStorage, range: NSRange, composing: Bool) {
            guard !updating else { return }
            remember(range)
            updating = true
            if !composing {
                Highlight.paint(storage, parent.palette, language: parent.language, editing: focused)
            }
            parent.text = storage.string
            updating = false
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
}

#if os(iOS)
    extension MarkdownField: UIViewRepresentable {
        func makeUIView(context: Context) -> UITextView {
            let v = UITextView()
            v.delegate = context.coordinator
            v.backgroundColor = .clear
            v.isScrollEnabled = false
            v.textContainer.lineFragmentPadding = 0
            v.textContainerInset = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
            v.smartQuotesType = .no
            v.smartDashesType = .no
            if language != nil {
                v.autocapitalizationType = .none
                v.autocorrectionType = .no
            }
            return v
        }
        func updateUIView(_ view: UITextView, context: Context) {
            view.tintColor = UIColor(palette.accent)
            context.coordinator.update(self, view)
        }
        func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
            guard let width = proposal.width, width > 0 else { return nil }
            return CGSize(
                width: width,
                height: max(
                    34,
                    uiView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height)
            )
        }
    }
    extension MarkdownField.Coordinator: UITextViewDelegate {
        func textViewDidChange(_ view: UITextView) {
            edit(view.textStorage, range: view.selectedRange, composing: view.markedTextRange != nil)
            DispatchQueue.main.async { [weak view] in
                guard let view, view.isFirstResponder, let selected = view.selectedTextRange else { return }
                var ancestor = view.superview
                while let parent = ancestor {
                    if let scroll = parent as? UIScrollView, scroll.isScrollEnabled {
                        let caret = view.convert(view.caretRect(for: selected.end), to: scroll)
                        scroll.scrollRectToVisible(caret.insetBy(dx: 0, dy: -12), animated: false)
                        break
                    }
                    ancestor = parent.superview
                }
            }
        }
        func textViewDidBeginEditing(_ view: UITextView) {
            toggle(true, view.textStorage)
            remember(view.selectedRange)
        }
        func textViewDidEndEditing(_ view: UITextView) { toggle(false, view.textStorage) }
        func textViewDidChangeSelection(_ view: UITextView) {
            if view.isFirstResponder { remember(view.selectedRange) }
        }
    }
#else
    extension MarkdownField: NSViewRepresentable {
        func makeNSView(context: Context) -> NSTextView {
            let v = NSTextView(frame: .zero)
            v.isRichText = false
            v.allowsUndo = true
            v.drawsBackground = false
            v.isHorizontallyResizable = false
            v.isVerticallyResizable = true
            v.textContainer?.widthTracksTextView = true
            v.textContainer?.lineFragmentPadding = 0
            v.textContainerInset = NSSize(width: 0, height: 4)
            v.isAutomaticQuoteSubstitutionEnabled = false
            v.isAutomaticDashSubstitutionEnabled = false
            v.delegate = context.coordinator
            return v
        }
        func updateNSView(_ view: NSTextView, context: Context) {
            view.insertionPointColor = NSColor(palette.accent)
            context.coordinator.update(self, view)
        }
        func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
            guard let width = proposal.width, width > 0, let storage = nsView.textStorage else { return nil }
            let size = storage.boundingRect(
                with: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading])
            return CGSize(
                width: width, height: max(34, ceil(size.height) + 12 + (text.hasSuffix("\n") ? 28 : 0)))
        }
    }
    extension MarkdownField.Coordinator: NSTextViewDelegate {
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, let storage = view.textStorage else {
                return
            }
            edit(storage, range: view.selectedRange(), composing: view.hasMarkedText())
            view.invalidateIntrinsicContentSize()
        }
        func textDidBeginEditing(_ notification: Notification) {
            if let view = notification.object as? NSTextView {
                toggle(true, view.textStorage)
                remember(view.selectedRange())
            }
        }
        func textDidEndEditing(_ notification: Notification) {
            toggle(false, (notification.object as? NSTextView)?.textStorage)
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            if let view = notification.object as? NSTextView, view.window?.firstResponder === view {
                remember(view.selectedRange())
            }
        }
    }
#endif
