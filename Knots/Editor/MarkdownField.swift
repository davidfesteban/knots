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
    static let words = [
        "swift":
            "actor associatedtype async await break case catch class continue default defer do else enum extension false fileprivate for func guard if import in init inout internal is let nil open override private protocol public return self static struct switch throw throws true try typealias var where while",
        "python":
            "and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None not or pass raise return True try while with yield",
        "javascript":
            "async await break case catch class const continue default delete do else export extends false finally for function if import in let new null of return static switch this throw true try typeof undefined var while yield",
        "json": "true false null",
        "sql":
            "select distinct as from left right inner outer join on where and or between having group order by asc desc limit insert into update set values create table drop delete not null count sum avg case when then end",
        "bash":
            "if fi then do else elif done for in echo exit export function while case esac return local set read true false",
    ]
    static let patterns: [String: NSRegularExpression] = words.mapValues { list in
        let sql = list.hasPrefix("select")
        let comment =
            sql
            ? "--[^\\n]*"
            : (list.hasPrefix("and ") || list.hasPrefix("if fi"))
                ? "#[^\\n]*" : list == "true false null" ? "(?!)" : #"//[^\n]*|/\*[\s\S]*?\*/"#
        let quoted = #""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`[^`]*`"#
        let keyword = list.split(separator: " ").joined(separator: "|")
        return try! NSRegularExpression(
            pattern: "(" + comment + ")|(" + quoted + ")|" + #"(\b\d+(?:\.\d+)?\b)|\b(?:"# + keyword
                + #")\b|\b[A-Za-z_]\w*(?=\s*\()"#, options: sql ? [.caseInsensitive] : [])
    }
    static func base(_ palette: Palette, code: Bool) -> [NSAttributedString.Key: Any] {
        let font =
            code
            ? NativeFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            : NativeFont.systemFont(ofSize: 18)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = code ? 3 : 6
        return [.font: font, .foregroundColor: NativeColor(palette.ink), .paragraphStyle: paragraph]
    }
    static func paint(_ storage: NSTextStorage, _ palette: Palette, language: String?, prose: Prose) {
        let text = storage.string
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(base(palette, code: language != nil), range: full)
        if let language {
            guard let tokens = patterns[language] else { return }
            for hit in tokens.matches(in: text, range: full) {
                let color: Color =
                    hit.range(at: 1).location != NSNotFound
                    ? palette.muted
                    : hit.range(at: 2).location != NSNotFound
                        ? (palette.dark ? .mint : .green)
                        : hit.range(at: 3).location != NSNotFound
                            ? palette.warm : (palette.dark ? .cyan : palette.cool)
                storage.addAttribute(.foregroundColor, value: NativeColor(color), range: hit.range)
            }
        } else {
            for run in prose.runs where run.visible.length > 0 {
                if run.heading {
                    let size: CGFloat = run.marker.length <= 3 ? 26 : 21
                    storage.addAttribute(
                        .font, value: NativeFont.systemFont(ofSize: size, weight: .semibold),
                        range: run.visible)
                } else {
                    let size =
                        (storage.attribute(.font, at: run.visible.location, effectiveRange: nil)
                        as? NativeFont)?.pointSize ?? 18
                    storage.addAttribute(
                        .font, value: NativeFont.boldSystemFont(ofSize: size), range: run.visible)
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
        var presentation = Prose("")
        var lastRequest: UUID?
        init(_ field: MarkdownField) { parent = field }
        func remember(_ range: NSRange) {
            guard !updating, parent.language == nil else { return }
            parent.cursor.part = parent.id
            parent.cursor.selection = presentation.markdown(range)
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
            let changed = presentation.source != field.text || field.language != nil && paint
            if changed { presentation = Prose(field.text, literal: field.language != nil) }
            if storage.string != presentation.text {
                storage.replaceCharacters(
                    in: NSRange(location: 0, length: storage.length), with: presentation.text)
            }
            if changed || paint {
                Highlight.paint(storage, field.palette, language: field.language, prose: presentation)
            }
            if storage.length == 0 {
                view.typingAttributes = Highlight.base(field.palette, code: field.language != nil)
            }
            guard let request = field.cursor.request, lastRequest != request else { return }
            lastRequest = request
            guard field.cursor.part == field.id else { return }
            let target = presentation.visible(field.cursor.selection)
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
        fileprivate func edit(_ view: NativeText, _ storage: NSTextStorage, range: NSRange, composing: Bool) {
            guard !updating, !composing else { return }
            updating = true
            defer { updating = false }
            let raw: String
            var caret = range.location
            if parent.language != nil {
                raw = storage.string
            } else {
                (raw, caret) = presentation.updated(to: storage.string, caret: range.location)
            }
            presentation = Prose(raw, literal: parent.language != nil)
            if storage.string != presentation.text {
                storage.replaceCharacters(
                    in: NSRange(location: 0, length: storage.length), with: presentation.text)
                let selected = presentation.visible(NSRange(location: caret, length: 0))
                #if os(macOS)
                    view.setSelectedRange(selected)
                #else
                    view.selectedRange = selected
                #endif
            }
            Highlight.paint(storage, parent.palette, language: parent.language, prose: presentation)
            if parent.language == nil {
                parent.cursor.part = parent.id
                parent.cursor.selection = NSRange(location: caret, length: 0)
            }
            parent.text = raw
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
            edit(view, view.textStorage, range: view.selectedRange, composing: view.markedTextRange != nil)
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
            remember(view.selectedRange)
        }
        func textViewDidChangeSelection(_ view: UITextView) {
            if view.isFirstResponder { remember(view.selectedRange) }
        }
    }
#else
    extension MarkdownField: NSViewRepresentable {
        func makeNSView(context: Context) -> NSTextView {
            let v = NSTextView(frame: .zero)
            v.isRichText = true
            v.importsGraphics = false
            v.isAutomaticTextReplacementEnabled = false
            v.allowsUndo = true
            v.drawsBackground = false
            v.isHorizontallyResizable = false
            v.isVerticallyResizable = false
            // SwiftUI supplies the width during measurement. AppKit resizing it again can scroll the first line away.
            v.textContainer?.widthTracksTextView = false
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
            guard let width = proposal.width, width.isFinite, width > 0,
                let layout = nsView.layoutManager, let container = nsView.textContainer
            else { return nil }
            // Measure the actual line fragments, including wrapped lines and the final blank line.
            container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
            layout.ensureLayout(for: container)
            let bottom = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
            return CGSize(width: width, height: max(34, ceil(bottom) + 2 * nsView.textContainerInset.height))
        }
    }
    extension MarkdownField.Coordinator: NSTextViewDelegate {
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, let storage = view.textStorage else {
                return
            }
            edit(view, storage, range: view.selectedRange(), composing: view.hasMarkedText())
            view.invalidateIntrinsicContentSize()
        }
        func textDidBeginEditing(_ notification: Notification) {
            if let view = notification.object as? NSTextView {
                remember(view.selectedRange())
            }
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            if let view = notification.object as? NSTextView, view.window?.firstResponder === view {
                remember(view.selectedRange())
            }
        }
    }
#endif
