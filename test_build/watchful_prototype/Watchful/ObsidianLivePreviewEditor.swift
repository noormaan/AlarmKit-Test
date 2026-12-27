import SwiftUI
import UIKit

// MARK: - Live Preview Editor Controller (Toolbar & Command Palette Bridge)

@MainActor
final class ObsidianLiveEditorController: ObservableObject {
    weak var textView: LivePreviewTextView?

    func insertWrapped(open: String, close: String) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let sel = tv.selectedRange
        let ns = tv.text as NSString
        let selected = sel.length > 0 ? ns.substring(with: sel) : ""
        let replacement = open + selected + close
        tv.replaceCharacters(in: sel, with: replacement)
        let cursor = sel.location + (open as NSString).length + (selected as NSString).length
        tv.selectedRange = NSRange(location: cursor, length: 0)
    }

    func prefixCurrentLine(_ prefix: String) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let ns = tv.text as NSString
        let sel = tv.selectedRange
        let lineRange = ns.lineRange(for: NSRange(location: min(sel.location, ns.length), length: 0))
        tv.replaceCharacters(in: NSRange(location: lineRange.location, length: 0), with: prefix)
        let newCursor = sel.location + (prefix as NSString).length
        tv.selectedRange = NSRange(location: newCursor, length: 0)
    }

    func appendLineAndFocus(_ text: String) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let current = tv.text ?? ""
        let needsNewline = !current.isEmpty && !current.hasSuffix("\n")
        let insertion = (needsNewline ? "\n" : "") + text
        let endLoc = (current as NSString).length
        tv.replaceCharacters(in: NSRange(location: endLoc, length: 0), with: insertion)
        let finalLoc = (tv.text as NSString).length
        tv.selectedRange = NSRange(location: finalLoc, length: 0)
    }

    func copySelectionOrAll() -> String {
        guard let tv = textView else { return "" }
        let ns = (tv.text ?? "") as NSString
        if tv.selectedRange.length > 0 {
            return ns.substring(with: tv.selectedRange)
        }
        return tv.text ?? ""
    }

    func cutSelectionOrCurrentLine() -> String? {
        guard let tv = textView else { return nil }
        let ns = (tv.text ?? "") as NSString
        guard ns.length > 0 else { return nil }
        let targetRange: NSRange
        if tv.selectedRange.length > 0 {
            targetRange = tv.selectedRange
        } else {
            targetRange = ns.lineRange(for: NSRange(location: min(tv.selectedRange.location, ns.length), length: 0))
        }
        let cutText = ns.substring(with: targetRange)
        tv.replaceCharacters(in: targetRange, with: "")
        tv.selectedRange = NSRange(location: min(targetRange.location, (tv.text as NSString).length), length: 0)
        return cutText
    }

    func pasteAtCursor(_ string: String) {
        guard let tv = textView, !string.isEmpty else { return }
        tv.becomeFirstResponder()
        let sel = tv.selectedRange
        tv.replaceCharacters(in: sel, with: string)
        let nextLoc = sel.location + (string as NSString).length
        tv.selectedRange = NSRange(location: nextLoc, length: 0)
    }

    func dismissKeyboard() {
        textView?.resignFirstResponder()
    }
}

// MARK: - SwiftUI Representable Wrapper (Self-Sizing Continuous UITextView)

struct ObsidianLivePreviewEditor: UIViewRepresentable {
    @Binding var text: String
    let noteKey: String
    let foldedLines: Set<Int>
    @ObservedObject var controller: ObsidianLiveEditorController
    let onEditingChanged: (Bool) -> Void
    let onTapWikilink: (String) -> Void
    let onFoldedLinesChanged: (Set<Int>) -> Void
    let onContentCommitted: (String, Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> LivePreviewTextView {
        let tv = LivePreviewTextView()
        tv.backgroundColor = .clear
        tv.isScrollEnabled = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.tintColor = UIColor(red: 1.0, green: 166.0/255.0, blue: 0.0, alpha: 1.0)
        tv.textContainerInset = UIEdgeInsets(top: 2, left: 0, bottom: 24, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.keyboardAppearance = .dark
        tv.autocorrectionType = .default
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.delegate = context.coordinator
        tv.onTapWikilink = { target in
            context.coordinator.parent.onTapWikilink(target)
        }
        tv.onCheckboxToggled = { newText in
            context.coordinator.handleProgrammaticChange(newText, immediateSave: true)
        }
        tv.onProgrammaticEdit = { newText in
            context.coordinator.handleProgrammaticChange(newText, immediateSave: false)
        }
        tv.onFoldedLinesChanged = { newFolded in
            context.coordinator.parent.onFoldedLinesChanged(newFolded)
        }

        tv.foldedLines = foldedLines
        tv.text = text
        context.coordinator.lastNoteKey = noteKey
        context.coordinator.lastPushedText = text
        tv.restyleLivePreview()
        controller.textView = tv
        return tv
    }

    func updateUIView(_ uiView: LivePreviewTextView, context: Context) {
        context.coordinator.parent = self
        controller.textView = uiView

        var needsRestyle = false

        if uiView.foldedLines != foldedLines {
            uiView.foldedLines = foldedLines
            needsRestyle = true
        }

        let noteChanged = context.coordinator.lastNoteKey != noteKey
        if noteChanged {
            context.coordinator.lastNoteKey = noteKey
            context.coordinator.cancelPendingDebounce()
            uiView.resetRestyleCache()
        }

        // Only push external changes (note switch, undo/redo, planner drag) — NEVER clobber active typing while first responder
        let isExternalChange = (noteChanged && !(uiView.isFirstResponder && uiView.text == text)) || (!uiView.isFirstResponder && uiView.text != text)
        if isExternalChange {
            let savedSel = uiView.selectedRange
            uiView.text = text
            context.coordinator.lastPushedText = text
            let maxLoc = (text as NSString).length
            uiView.selectedRange = NSRange(location: noteChanged ? 0 : min(savedSel.location, maxLoc), length: 0)
            needsRestyle = true
        }

        if needsRestyle {
            uiView.restyleLivePreview()
            uiView.invalidateIntrinsicContentSize()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LivePreviewTextView, context: Context) -> CGSize? {
        let fallbackWidth = uiView.bounds.width > 10 ? uiView.bounds.width : 330
        let targetWidth = proposal.width ?? fallbackWidth
        uiView.layoutManager.ensureLayout(for: uiView.textContainer)
        let fitted = uiView.sizeThatFits(CGSize(width: max(40, targetWidth), height: .greatestFiniteMagnitude))
        return CGSize(width: targetWidth, height: max(120, fitted.height))
    }

    // MARK: - Coordinator (UITextViewDelegate + Debounced Sync + Smart Return Continuation)

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ObsidianLivePreviewEditor
        var lastNoteKey: String = ""
        var lastPushedText: String = ""
        private var debounceTask: Task<Void, Never>?

        init(parent: ObsidianLivePreviewEditor) {
            self.parent = parent
        }

        func cancelPendingDebounce() {
            debounceTask?.cancel()
            debounceTask = nil
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.onEditingChanged(true)
            if let liveTV = textView as? LivePreviewTextView {
                liveTV.restyleLivePreview()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    liveTV.scrollCaretToCenterIfNeeded(animated: true)
                }
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            debounceTask?.cancel()
            debounceTask = nil
            let final = textView.text ?? ""
            lastPushedText = final
            parent.text = final
            parent.onContentCommitted(final, true)
            parent.onEditingChanged(false)
            (textView as? LivePreviewTextView)?.restyleLivePreview(forceUnfocused: true)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            if let liveTV = textView as? LivePreviewTextView {
                liveTV.restyleLivePreview()
                if liveTV.isFirstResponder {
                    DispatchQueue.main.async {
                        liveTV.scrollCaretToCenterIfNeeded(animated: true)
                    }
                }
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            guard let liveTV = textView as? LivePreviewTextView else { return }
            // Never mutate textStorage attributes while iOS keyboard IME / autocorrect has active marked text
            if liveTV.markedTextRange == nil {
                liveTV.restyleLivePreview()
            }
            liveTV.invalidateIntrinsicContentSize()
            DispatchQueue.main.async {
                liveTV.scrollCaretToCenterIfNeeded(animated: true)
            }

            let snapshot = liveTV.text ?? ""
            debounceTask?.cancel()
            debounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled, let self else { return }
                self.lastPushedText = snapshot
                self.parent.text = snapshot
                self.parent.onContentCommitted(snapshot, false)
            }
        }

        /// Smart Obsidian list/task continuation on Return key + auto-unfold protection if editing touches folded range.
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if let liveTV = textView as? LivePreviewTextView {
                liveTV.unfoldIfRangeTouchesHidden(range)
            }
            guard text == "\n", range.length == 0 else { return true }
            let ns = (textView.text ?? "") as NSString
            let lineRange = ns.lineRange(for: NSRange(location: range.location, length: 0))
            let currentLine = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)

            // Empty checkbox (`- [ ] `) -> clear prefix instead of creating another empty checkbox
            if currentLine.range(of: #"^\s*[-*]\s+\[[ xX]\]\s*$"#, options: .regularExpression) != nil {
                let replaceRange = NSRange(location: lineRange.location, length: range.location - lineRange.location)
                (textView as? LivePreviewTextView)?.replaceCharacters(in: replaceRange, with: "")
                textView.selectedRange = NSRange(location: lineRange.location, length: 0)
                return false
            }

            // Active checkbox line -> continue with `- [ ] `
            if let m = currentLine.range(of: #"^(\s*)[-*]\s+\[[ xX]\]\s+"#, options: .regularExpression) {
                let indent = String(currentLine[m]).prefix(while: { $0 == " " || $0 == "\t" })
                let insertion = "\n\(indent)- [ ] "
                (textView as? LivePreviewTextView)?.replaceCharacters(in: range, with: insertion)
                textView.selectedRange = NSRange(location: range.location + (insertion as NSString).length, length: 0)
                return false
            }

            // Empty bullet (`- `) -> clear prefix
            if currentLine.range(of: #"^\s*[-*]\s*$"#, options: .regularExpression) != nil {
                let replaceRange = NSRange(location: lineRange.location, length: range.location - lineRange.location)
                (textView as? LivePreviewTextView)?.replaceCharacters(in: replaceRange, with: "")
                textView.selectedRange = NSRange(location: lineRange.location, length: 0)
                return false
            }

            // Active bullet line -> continue with `- `
            if let m = currentLine.range(of: #"^(\s*)[-*]\s+"#, options: .regularExpression) {
                let indent = String(currentLine[m]).prefix(while: { $0 == " " || $0 == "\t" })
                let insertion = "\n\(indent)- "
                (textView as? LivePreviewTextView)?.replaceCharacters(in: range, with: insertion)
                textView.selectedRange = NSRange(location: range.location + (insertion as NSString).length, length: 0)
                return false
            }

            return true
        }

        func handleProgrammaticChange(_ newText: String, immediateSave: Bool) {
            debounceTask?.cancel()
            debounceTask = nil
            lastPushedText = newText
            parent.text = newText
            parent.onContentCommitted(newText, immediateSave)
        }
    }
}

// MARK: - LivePreviewTextView (Token-Level Obsidian Live Preview + Vector Checkbox/Bullet Drawing)

final class LivePreviewTextView: UITextView, UIGestureRecognizerDelegate {

    enum DrawnGlyphKind {
        case checkbox(isDone: Bool)
        case bullet
        case quoteBar
        case foldArrow
    }

    struct DrawnGlyph {
        let tokenRange: NSRange
        let kind: DrawnGlyphKind
    }

    struct WikilinkHitRegion {
        let range: NSRange
        let target: String
    }

    struct FoldableLineRegion {
        let lineIndex: Int
        let contentRange: NSRange
        let hiddenRange: NSRange
        let isFolded: Bool
    }

    private enum TapHitAction {
        case none
        case checkbox(tokenRange: NSRange, isDone: Bool)
        case wikilink(target: String, range: NSRange)
        case foldableLine(lineIndex: Int, contentRange: NSRange)
    }

    var onTapWikilink: ((String) -> Void)?
    var onCheckboxToggled: ((String) -> Void)?
    var onProgrammaticEdit: ((String) -> Void)?
    var onFoldedLinesChanged: ((Set<Int>) -> Void)?
    var foldedLines: Set<Int> = []

    private var drawnGlyphs: [DrawnGlyph] = []
    private var wikilinkRegions: [WikilinkHitRegion] = []
    private var foldableRegions: [FoldableLineRegion] = []
    private var isStyling = false
    private var lastStyledText: String = ""
    private var lastStyledSelection: NSRange = NSRange(location: NSNotFound, length: 0)
    private var lastStyledFoldedLines: Set<Int> = []
    private var lastStyledFocused: Bool = false
    private var customTapRecognizer: UITapGestureRecognizer?
    private var customLongPressRecognizer: UILongPressGestureRecognizer?

    // Precompiled token regexes (zero compilation per keystroke)
    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,3})(\s+)(.*)$"#)
    private static let taskRegex = try! NSRegularExpression(pattern: #"^(\s*)([-*]\s+\[([ xX])\](?:\s+|$))(.*)$"#)
    private static let bulletRegex = try! NSRegularExpression(pattern: #"^(\s*)([-*](?:\s+|$))(.*)$"#)
    private static let quoteRegex = try! NSRegularExpression(pattern: #"^(\s*)(>(?:\s+|$))(.*)$"#)
    private static let boldRegex = try! NSRegularExpression(pattern: #"(\*\*)([^*]+)(\*\*)"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)(\*)([^*]+)(\*)(?!\*)"#)
    private static let wikilinkRegex = try! NSRegularExpression(pattern: #"(\[\[)([^\]]+)(\]\])"#)
    private static let timeTokenRegex = try! NSRegularExpression(pattern: #"(?:\d{1,2}-\d{1,2}-\d{4}\s+)?\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?"#)

    // Theme colors & fonts matching Keisaku/ManageMe
    private static let textColor = UIColor(red: 179/255, green: 179/255, blue: 179/255, alpha: 1.0)
    private static let headingColor = UIColor(red: 224/255, green: 224/255, blue: 228/255, alpha: 1.0)
    private static let subColor = UIColor(red: 122/255, green: 122/255, blue: 128/255, alpha: 1.0)
    private static let accentColor = UIColor(red: 1.0, green: 166/255, blue: 0.0, alpha: 1.0)
    private static let cardColor = UIColor(red: 19/255, green: 19/255, blue: 21/255, alpha: 1.0)

    private static func nunito(_ size: CGFloat, weight: String = "Light") -> UIFont {
        UIFont(name: "Nunito-\(weight)", size: size) ?? UIFont.systemFont(ofSize: size, weight: weight == "SemiBold" ? .semibold : .light)
    }

    private static let baseFont = nunito(14.5, weight: "Light")
    private static let boldFont = nunito(14.5, weight: "SemiBold")
    private static let italicFont: UIFont = {
        let base = nunito(14.5, weight: "Light")
        if let desc = base.fontDescriptor.withSymbolicTraits(.traitItalic) {
            return UIFont(descriptor: desc, size: 14.5)
        }
        return UIFont.italicSystemFont(ofSize: 14.5)
    }()
    private static let h1Font = nunito(19, weight: "Regular")
    private static let h2Font = nunito(16.5, weight: "Regular")
    private static let h3Font = nunito(15, weight: "Medium")
    private static let hiddenFont = UIFont.systemFont(ofSize: 0.01)
    private static let monoTimeFont = UIFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .light)

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setupTapRecognizer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupTapRecognizer()
    }

    private func setupTapRecognizer() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCustomTap(_:)))
        tap.cancelsTouchesInView = true
        tap.delegate = self
        addGestureRecognizer(tap)
        customTapRecognizer = tap

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleCustomLongPress(_:)))
        longPress.minimumPressDuration = 0.28
        longPress.cancelsTouchesInView = true
        longPress.delegate = self
        addGestureRecognizer(longPress)
        customLongPressRecognizer = longPress
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === customTapRecognizer {
            let pt = gestureRecognizer.location(in: self)
            if case .none = hitAction(at: pt) {
                return false
            }
            return true
        }
        if gestureRecognizer === customLongPressRecognizer {
            let pt = gestureRecognizer.location(in: self)
            switch hitAction(at: pt) {
            case .foldableLine, .wikilink:
                return true
            case .checkbox, .none:
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Allow our tap & long-press to race cleanly: quick tap finishes before 0.28s; hold fires longPress & cancels tap
        if (gestureRecognizer === customTapRecognizer && otherGestureRecognizer === customLongPressRecognizer)
            || (gestureRecognizer === customLongPressRecognizer && otherGestureRecognizer === customTapRecognizer) {
            return true
        }
        return false
    }

    private func isCursorOnRange(_ range: NSRange) -> Bool {
        guard isFirstResponder else { return false }
        let sel = selectedRange
        if sel.length == 0 {
            return sel.location >= range.location && sel.location <= NSMaxRange(range)
        }
        return NSIntersectionRange(sel, range).length > 0
    }

    private func hitAction(at pt: CGPoint) -> TapHitAction {
        // 1. Checkbox circle takes highest priority
        for glyph in drawnGlyphs {
            if case .checkbox(let isDone) = glyph.kind {
                let rect = visualRect(for: glyph.tokenRange)
                if !rect.isEmpty && rect.insetBy(dx: -8, dy: -6).contains(pt) {
                    return .checkbox(tokenRange: glyph.tokenRange, isDone: isDone)
                }
            }
        }

        // 2. [[Wikilink]]
        for link in wikilinkRegions {
            let rect = visualRect(for: link.range)
            if !rect.isEmpty && rect.insetBy(dx: -2, dy: -4).contains(pt) {
                return .wikilink(target: link.target, range: link.range)
            }
        }

        // 3. Foldable parent line (heading or line with indented children) — unless user is already editing that line
        for region in foldableRegions {
            if isCursorOnRange(region.contentRange) { continue }
            let rect = visualLineRect(for: region.contentRange)
            if !rect.isEmpty {
                let rowRect = CGRect(x: 0, y: rect.minY - 3, width: bounds.width, height: rect.height + 6)
                if rowRect.contains(pt) {
                    return .foldableLine(lineIndex: region.lineIndex, contentRange: region.contentRange)
                }
            }
        }

        return .none
    }

    func replaceCharacters(in range: NSRange, with replacement: String) {
        unfoldIfRangeTouchesHidden(range)
        let ns = (text ?? "") as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= ns.length else { return }
        textStorage.replaceCharacters(in: range, with: replacement)
        restyleLivePreview()
        invalidateIntrinsicContentSize()
        onProgrammaticEdit?(text ?? "")
    }

    func unfoldIfRangeTouchesHidden(_ range: NSRange) {
        guard !foldedLines.isEmpty else { return }
        var toUnfold: Set<Int> = []
        for region in foldableRegions where region.isFolded && region.hiddenRange.length > 0 {
            let checkRange = NSRange(location: max(0, region.hiddenRange.location - 1), length: region.hiddenRange.length + 1)
            if NSIntersectionRange(range, checkRange).length > 0
                || (range.length == 0 && range.location >= region.hiddenRange.location && range.location <= NSMaxRange(region.hiddenRange)) {
                toUnfold.insert(region.lineIndex)
            }
        }
        if !toUnfold.isEmpty {
            foldedLines.subtract(toUnfold)
            onFoldedLinesChanged?(foldedLines)
            restyleLivePreview()
            invalidateIntrinsicContentSize()
        }
    }

    // MARK: - Tap & Long-Press Handling (Checkbox Toggle, Wikilink Open/Edit, Heading Fold/Edit)

    @objc private func handleCustomTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        let pt = gesture.location(in: self)

        switch hitAction(at: pt) {
        case .checkbox(let tokenRange, let isDone):
            toggleCheckbox(in: tokenRange, currentlyDone: isDone)
        case .wikilink(let target, _):
            onTapWikilink?(target)
        case .foldableLine(let lineIndex, _):
            if foldedLines.contains(lineIndex) {
                foldedLines.remove(lineIndex)
            } else {
                foldedLines.insert(lineIndex)
            }
            onFoldedLinesChanged?(foldedLines)
            restyleLivePreview()
            invalidateIntrinsicContentSize()
        case .none:
            break
        }
    }

    @objc private func handleCustomLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let pt = gesture.location(in: self)
        // Cancel any pending tap so holding enters edit mode instead of folding/opening
        customTapRecognizer?.isEnabled = false
        customTapRecognizer?.isEnabled = true

        if let pos = closestPosition(to: pt) {
            let offset = offset(from: beginningOfDocument, to: pos)
            let clamped = max(0, min(offset, (text as NSString).length))
            becomeFirstResponder()
            selectedRange = NSRange(location: clamped, length: 0)
            restyleLivePreview()
        } else {
            becomeFirstResponder()
        }
    }

    private func toggleCheckbox(in tokenRange: NSRange, currentlyDone: Bool) {
        let ns = (text ?? "") as NSString
        guard NSMaxRange(tokenRange) <= ns.length else { return }
        let token = ns.substring(with: tokenRange)
        let updated: String
        if currentlyDone {
            updated = token.replacingOccurrences(of: "[x]", with: "[ ]", options: .caseInsensitive)
        } else {
            updated = token.replacingOccurrences(of: "[ ]", with: "[x]")
        }
        let savedSel = selectedRange
        textStorage.replaceCharacters(in: tokenRange, with: updated)
        selectedRange = NSRange(location: min(savedSel.location, (text as NSString).length), length: 0)
        restyleLivePreview()
        onCheckboxToggled?(text ?? "")
    }

    // MARK: - Token-Level Obsidian Live Preview Styling

    private func cursorTouches(_ range: NSRange, isFocused: Bool) -> Bool {
        guard isFocused else { return false }
        let sel = selectedRange
        if sel.length == 0 {
            // Strictly inside or right at the start of the token — cursor at the exact end of `- [ ] ` keeps checkbox rendered!
            return sel.location >= range.location && sel.location < NSMaxRange(range)
        }
        return NSIntersectionRange(sel, range).length > 0
    }

    private func cursorTouchesInclusive(_ range: NSRange, isFocused: Bool) -> Bool {
        guard isFocused else { return false }
        let sel = selectedRange
        if sel.length == 0 {
            return sel.location >= range.location && sel.location <= NSMaxRange(range)
        }
        return NSIntersectionRange(sel, range).length > 0
    }

    // MARK: - Folding Helpers (Headings & Indented Children — 1:1 Match with HTML)

    private static func indentLevel(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == "\t" { count += 4 }
            else if ch == " " { count += 1 }
            else { break }
        }
        return count
    }

    private static func headingLevel(_ line: String) -> Int? {
        let ns = line as NSString
        guard let m = headingRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return m.range(at: 1).length
    }

    private static func foldEndIndex(lines: [String], at idx: Int) -> Int? {
        let line = lines[idx]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // 1. Heading (#, ##, ###) folds everything until the next heading of same or higher level
        if let level = headingLevel(line) {
            var lastNonEmpty = -1
            if idx + 1 < lines.count {
                for j in (idx + 1)..<lines.count {
                    if let nextLevel = headingLevel(lines[j]), nextLevel <= level { break }
                    if !lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
                        lastNonEmpty = j
                    }
                }
            }
            return lastNonEmpty > idx ? lastNonEmpty : nil
        }

        // 2. Any parent line with indented/tabbed child lines directly below it
        let baseIndent = indentLevel(line)
        var lastChild = -1
        if idx + 1 < lines.count {
            for j in (idx + 1)..<lines.count {
                let t = lines[j].trimmingCharacters(in: .whitespaces)
                if t.isEmpty { continue }
                if headingLevel(lines[j]) != nil { break }
                if indentLevel(lines[j]) > baseIndent {
                    lastChild = j
                } else {
                    break
                }
            }
        }
        return lastChild > idx ? lastChild : nil
    }

    func resetRestyleCache() {
        lastStyledText = ""
        lastStyledSelection = NSRange(location: NSNotFound, length: 0)
    }

    func restyleLivePreview(forceUnfocused: Bool = false) {
        guard !isStyling else { return }
        // Never mutate textStorage attributes while iOS keyboard composition / autocorrect has active marked text
        guard forceUnfocused || markedTextRange == nil else { return }

        let fullString = text ?? ""
        let effectivelyFocused = forceUnfocused ? false : isFirstResponder
        let currentSel = selectedRange
        if fullString == lastStyledText
            && currentSel == lastStyledSelection
            && foldedLines == lastStyledFoldedLines
            && effectivelyFocused == lastStyledFocused {
            return
        }

        isStyling = true
        defer { isStyling = false }
        lastStyledText = fullString
        lastStyledSelection = currentSel
        lastStyledFoldedLines = foldedLines
        lastStyledFocused = effectivelyFocused

        let ns = fullString as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        var newGlyphs: [DrawnGlyph] = []
        var newLinks: [WikilinkHitRegion] = []
        var newFoldables: [FoldableLineRegion] = []

        let defaultPara = NSMutableParagraphStyle()
        defaultPara.minimumLineHeight = Self.baseFont.lineHeight
        defaultPara.lineSpacing = 4.5
        defaultPara.paragraphSpacing = 5

        let collapsedPara = NSMutableParagraphStyle()
        collapsedPara.minimumLineHeight = 0.01
        collapsedPara.maximumLineHeight = 0.01
        collapsedPara.lineSpacing = 0
        collapsedPara.paragraphSpacing = 0
        collapsedPara.paragraphSpacingBefore = 0

        // Pass 1: Collect line ranges and text for folding calculations
        struct LineInfo {
            let index: Int
            let lineRange: NSRange
            let contentRange: NSRange
            let text: String
        }
        var lineInfos: [LineInfo] = []
        var scanStart = 0
        while scanStart < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: scanStart, length: 0))
            var contentRange = lineRange
            while contentRange.length > 0 {
                let lastChar = ns.character(at: NSMaxRange(contentRange) - 1)
                if lastChar == 10 || lastChar == 13 {
                    contentRange.length -= 1
                } else {
                    break
                }
            }
            let lineText = ns.substring(with: contentRange)
            lineInfos.append(LineInfo(index: lineInfos.count, lineRange: lineRange, contentRange: contentRange, text: lineText))
            scanStart = NSMaxRange(lineRange)
        }

        let rawLines = lineInfos.map(\.text)
        var hiddenLineIndices: Set<Int> = []
        var hiddenUntilIdx = -1

        for info in lineInfos {
            if info.index <= hiddenUntilIdx {
                hiddenLineIndices.insert(info.index)
                continue
            }
            if let foldEnd = Self.foldEndIndex(lines: rawLines, at: info.index) {
                let isFolded = foldedLines.contains(info.index)
                let hiddenStart = lineInfos[info.index + 1].lineRange.location
                let hiddenEnd = NSMaxRange(lineInfos[foldEnd].lineRange)
                let hiddenRange = NSRange(location: hiddenStart, length: max(0, hiddenEnd - hiddenStart))
                newFoldables.append(FoldableLineRegion(
                    lineIndex: info.index,
                    contentRange: info.contentRange,
                    hiddenRange: hiddenRange,
                    isFolded: isFolded
                ))
                if isFolded {
                    hiddenUntilIdx = max(hiddenUntilIdx, foldEnd)
                    if info.contentRange.length > 0 {
                        newGlyphs.append(DrawnGlyph(tokenRange: info.contentRange, kind: .foldArrow))
                    }
                }
            }
        }

        textStorage.beginEditing()

        if fullRange.length > 0 {
            textStorage.setAttributes([
                .font: Self.baseFont,
                .foregroundColor: Self.textColor,
                .paragraphStyle: defaultPara
            ], range: fullRange)
        }

        // Pass 2: Style visible lines & visually collapse hidden child lines
        for info in lineInfos {
            let lineRange = info.lineRange
            let contentRange = info.contentRange
            let lineText = info.text

            if hiddenLineIndices.contains(info.index) {
                textStorage.addAttributes([
                    .font: Self.hiddenFont,
                    .foregroundColor: UIColor.clear,
                    .paragraphStyle: collapsedPara
                ], range: lineRange)
                continue
            }

            let localFull = NSRange(location: 0, length: (lineText as NSString).length)
            var isCompletedTask = false

            // 1. Headings (# / ## / ###)
            if let hm = Self.headingRegex.firstMatch(in: lineText, range: localFull) {
                let hashesRange = NSRange(location: contentRange.location + hm.range(at: 1).location, length: hm.range(at: 1).length)
                let prefixRange = NSRange(location: contentRange.location + hm.range(at: 1).location, length: hm.range(at: 1).length + hm.range(at: 2).length)
                let level = hashesRange.length
                let hFont: UIFont = (level == 1) ? Self.h1Font : (level == 2 ? Self.h2Font : Self.h3Font)
                textStorage.addAttributes([
                    .font: hFont,
                    .foregroundColor: Self.headingColor
                ], range: contentRange)

                if cursorTouches(prefixRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: prefixRange)
                } else {
                    textStorage.addAttributes([
                        .font: Self.hiddenFont,
                        .foregroundColor: UIColor.clear
                    ], range: prefixRange)
                }
            }
            // 2. Task Checkbox (- [ ] / - [x]) — checkbox stays rendered while editing text; reveals markdown only when cursor is ON checkbox
            else if let tm = Self.taskRegex.firstMatch(in: lineText, range: localFull) {
                let tokenLocal = tm.range(at: 2)
                let checkLocal = tm.range(at: 3)
                let bodyLocal = tm.range(at: 4)
                let tokenRange = NSRange(location: contentRange.location + tokenLocal.location, length: tokenLocal.length)
                let bodyRange = NSRange(location: contentRange.location + bodyLocal.location, length: bodyLocal.length)
                let checkChar = (lineText as NSString).substring(with: checkLocal).lowercased()
                isCompletedTask = (checkChar == "x")

                if isCompletedTask && bodyRange.length > 0 {
                    textStorage.addAttributes([
                        .foregroundColor: Self.subColor,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .strikethroughColor: Self.subColor
                    ], range: bodyRange)
                }

                if cursorTouches(tokenRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: tokenRange)
                } else {
                    // Fixed visual width (~26pt) for 16pt circle + 10pt gap
                    textStorage.addAttributes([
                        .foregroundColor: UIColor.clear,
                        .font: UIFont.monospacedSystemFont(ofSize: 7.2, weight: .regular)
                    ], range: tokenRange)
                    newGlyphs.append(DrawnGlyph(tokenRange: tokenRange, kind: .checkbox(isDone: isCompletedTask)))
                }
            }
            // 3. Bullet (- / *) — bullet dot stays centered in exact same 16pt column as checkbox
            else if let bm = Self.bulletRegex.firstMatch(in: lineText, range: localFull) {
                let tokenLocal = bm.range(at: 2)
                let tokenRange = NSRange(location: contentRange.location + tokenLocal.location, length: tokenLocal.length)
                if cursorTouches(tokenRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: tokenRange)
                } else {
                    // Match exact ~26pt leading column width of checkbox using kern instead of an oversized font
                    textStorage.addAttributes([
                        .foregroundColor: UIColor.clear,
                        .font: UIFont.monospacedSystemFont(ofSize: 7.2, weight: .regular),
                        .kern: 8.7
                    ], range: tokenRange)
                    newGlyphs.append(DrawnGlyph(tokenRange: tokenRange, kind: .bullet))
                }
            }
            // 4. Quote (> )
            else if let qm = Self.quoteRegex.firstMatch(in: lineText, range: localFull) {
                let tokenLocal = qm.range(at: 2)
                let tokenRange = NSRange(location: contentRange.location + tokenLocal.location, length: tokenLocal.length)
                textStorage.addAttributes([
                    .font: Self.italicFont,
                    .foregroundColor: Self.subColor
                ], range: contentRange)
                if cursorTouches(tokenRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.accentColor, range: tokenRange)
                } else {
                    textStorage.addAttributes([
                        .foregroundColor: UIColor.clear,
                        .font: UIFont.monospacedSystemFont(ofSize: 12.0, weight: .regular)
                    ], range: tokenRange)
                    newGlyphs.append(DrawnGlyph(tokenRange: tokenRange, kind: .quoteBar))
                }
            }

            // 5. Inline Time Tokens (09:00-10:30 or 26-12-2026 09:00-10:30)
            for m in Self.timeTokenRegex.matches(in: lineText, range: localFull) {
                let r = NSRange(location: contentRange.location + m.range.location, length: m.range.length)
                textStorage.addAttributes([
                    .font: Self.monoTimeFont,
                    .foregroundColor: isCompletedTask ? Self.subColor : Self.accentColor
                ], range: r)
            }

            // 6. Inline Bold (**text**) — markers hidden unless cursor touches token
            for m in Self.boldRegex.matches(in: lineText, range: localFull) {
                let fullTok = NSRange(location: contentRange.location + m.range(at: 0).location, length: m.range(at: 0).length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                textStorage.addAttribute(.font, value: Self.boldFont, range: innerR)
                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: closeR)
                }
            }

            // 7. Inline Italic (*text*)
            for m in Self.italicRegex.matches(in: lineText, range: localFull) {
                let fullTok = NSRange(location: contentRange.location + m.range(at: 0).location, length: m.range(at: 0).length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                textStorage.addAttribute(.font, value: Self.italicFont, range: innerR)
                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: closeR)
                }
            }

            // 8. Inline [[Wikilinks]] — hide [[ ]] unless cursor touches token; tap opens linked note
            for m in Self.wikilinkRegex.matches(in: lineText, range: localFull) {
                let fullTok = NSRange(location: contentRange.location + m.range(at: 0).location, length: m.range(at: 0).length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                let rawInner = (lineText as NSString).substring(with: m.range(at: 2))
                let target = rawInner.split(separator: "|", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? rawInner

                textStorage.addAttributes([
                    .foregroundColor: Self.accentColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: Self.accentColor.withAlphaComponent(0.45)
                ], range: innerR)

                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: closeR)
                    newLinks.append(WikilinkHitRegion(range: innerR, target: target))
                }
            }

        }

        textStorage.endEditing()
        if effectivelyFocused && selectedRange != currentSel && NSMaxRange(currentSel) <= (text as NSString).length {
            selectedRange = currentSel
        }
        typingAttributes = [
            .font: Self.baseFont,
            .foregroundColor: Self.textColor,
            .paragraphStyle: defaultPara
        ]
        drawnGlyphs = newGlyphs
        wikilinkRegions = newLinks
        foldableRegions = newFoldables
        setNeedsDisplay()
    }

    // MARK: - CoreGraphics Vector Rendering for Checkboxes, Centered Bullets, Quote Bars & Fold Arrows

    private func visualRect(for range: NSRange) -> CGRect {
        guard range.location != NSNotFound, NSMaxRange(range) <= (text as NSString).length else { return .zero }
        guard let startPos = position(from: beginningOfDocument, offset: range.location),
              let endPos = position(from: startPos, offset: range.length),
              let textRange = textRange(from: startPos, to: endPos) else {
            return .zero
        }
        return firstRect(for: textRange)
    }

    private func visualLineRect(for range: NSRange) -> CGRect {
        guard range.location != NSNotFound, NSMaxRange(range) <= (text as NSString).length else { return .zero }
        guard let startPos = position(from: beginningOfDocument, offset: range.location),
              let endPos = position(from: startPos, offset: range.length),
              let textRange = textRange(from: startPos, to: endPos) else {
            return .zero
        }
        let rects = selectionRects(for: textRange).map(\.rect).filter { !$0.isEmpty }
        guard let first = rects.first else { return firstRect(for: textRange) }
        return rects.dropFirst().reduce(first) { $0.union($1) }
    }

    private func endCharRect(for range: NSRange) -> CGRect {
        guard range.length > 0, NSMaxRange(range) <= (text as NSString).length else { return .zero }
        let lastRange = NSRange(location: NSMaxRange(range) - 1, length: 1)
        return visualRect(for: lastRange)
    }

    /// Keeps the active typing caret centered vertically inside the enclosing SwiftUI ScrollView (typewriter-style scrolling).
    func scrollCaretToCenterIfNeeded(animated: Bool) {
        guard isFirstResponder, let selRange = selectedTextRange else { return }
        var ancestor = superview
        while let v = ancestor {
            if let sv = v as? UIScrollView {
                layoutManager.ensureLayout(for: textContainer)
                let caret = caretRect(for: selRange.end)
                guard !caret.isEmpty, caret.origin.y.isFinite else { return }
                let caretInScroll = convert(caret, to: sv)
                let visibleH = sv.bounds.height
                guard visibleH > 40 else { return }
                let targetMidY = visibleH * 0.5
                let desiredOffsetY = caretInScroll.midY - targetMidY
                let minY = -sv.adjustedContentInset.top
                let maxY = max(minY, sv.contentSize.height + sv.adjustedContentInset.bottom - visibleH)
                let clampedY = max(minY, min(maxY, desiredOffsetY))
                if abs(sv.contentOffset.y - clampedY) > 6 {
                    sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: clampedY), animated: animated)
                }
                return
            }
            ancestor = v.superview
        }
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        var rect = super.caretRect(for: position)
        let idx = offset(from: beginningOfDocument, to: position)
        let nsLen = (text as NSString).length
        var targetFont = Self.baseFont
        if nsLen > 0 {
            let probeIdx = min(max(0, idx > 0 ? idx - 1 : 0), nsLen - 1)
            if let attrFont = textStorage.attribute(.font, at: probeIdx, effectiveRange: nil) as? UIFont,
               attrFont.pointSize >= 12.0 {
                targetFont = attrFont
            }
        }
        let idealH = ceil(targetFont.lineHeight)
        if rect.height > idealH + 1 {
            let delta = rect.height - idealH
            rect.origin.y += delta * 0.25
            rect.size.height = idealH
        }
        return rect
    }

    override func draw(_ rect: CGRect) {
        super.draw(rect)
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        for glyph in drawnGlyphs {
            if case .foldArrow = glyph.kind {
                let endR = endCharRect(for: glyph.tokenRange)
                guard !endR.isEmpty else { continue }
                // Crisp #FFA600 trailing downward chevron (⌄) matching HTML .md-fold-end-arrow
                let cx = min(bounds.width - 10, endR.maxX + 9)
                let cy = endR.midY + 0.5
                ctx.setStrokeColor(Self.accentColor.withAlphaComponent(0.85).cgColor)
                ctx.setLineWidth(1.4)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: cx - 3.5, y: cy - 1.8))
                ctx.addLine(to: CGPoint(x: cx, y: cy + 2.0))
                ctx.addLine(to: CGPoint(x: cx + 3.5, y: cy - 1.8))
                ctx.strokePath()
                continue
            }

            let r = visualRect(for: glyph.tokenRange)
            guard !r.isEmpty else { continue }
            // Anchor vertical center to the line fragment top + baseFont half-lineHeight so checkboxes & bullet dots
            // never shift vertically between an empty line (`- ` / `- [ ] `) and a line with text (`- Hello`).
            let centerY: CGFloat = {
                let nsLen = (text as NSString).length
                guard glyph.tokenRange.location < nsLen else { return r.midY }
                let gIdx = layoutManager.glyphIndexForCharacter(at: glyph.tokenRange.location)
                guard gIdx < layoutManager.numberOfGlyphs else { return r.midY }
                let frag = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
                return textContainerInset.top + frag.minY + (Self.baseFont.lineHeight * 0.5)
            }()

            switch glyph.kind {
            case .checkbox(let isDone):
                let circleRect = CGRect(x: r.minX, y: centerY - 8, width: 16, height: 16)
                if isDone {
                    ctx.setFillColor(Self.accentColor.cgColor)
                    ctx.fillEllipse(in: circleRect)

                    // Crisp dark checkmark inside filled accent circle
                    ctx.setStrokeColor(Self.cardColor.cgColor)
                    ctx.setLineWidth(1.8)
                    ctx.setLineCap(.round)
                    ctx.setLineJoin(.round)
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: circleRect.minX + 4.3, y: circleRect.midY + 0.2))
                    ctx.addLine(to: CGPoint(x: circleRect.minX + 7.0, y: circleRect.midY + 2.9))
                    ctx.addLine(to: CGPoint(x: circleRect.minX + 11.8, y: circleRect.midY - 2.6))
                    ctx.strokePath()
                } else {
                    ctx.setStrokeColor(Self.subColor.withAlphaComponent(0.6).cgColor)
                    ctx.setLineWidth(1.2)
                    ctx.strokeEllipse(in: circleRect.insetBy(dx: 0.6, dy: 0.6))
                }

            case .bullet:
                // Centered inside exact same 16pt leading column (centerX = r.minX + 8) as checkbox!
                let dotRect = CGRect(x: r.minX + 8 - 2.25, y: centerY - 2.25, width: 4.5, height: 4.5)
                ctx.setFillColor(Self.subColor.withAlphaComponent(0.85).cgColor)
                ctx.fillEllipse(in: dotRect)

            case .quoteBar:
                let barRect = CGRect(x: r.minX + 1, y: r.minY + 2, width: 1.8, height: max(14, r.height - 4))
                ctx.setFillColor(Self.accentColor.cgColor)
                ctx.fill(barRect)

            case .foldArrow:
                break
            }
        }
    }
}
