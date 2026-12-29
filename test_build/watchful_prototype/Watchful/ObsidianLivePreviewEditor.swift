import SwiftUI
import UIKit

// MARK: - Logseq Inline Trigger & Block Zoom Models

enum LogseqInlineTrigger: Equatable {
    case slash(query: String, replaceRange: NSRange)
    case wikilink(query: String, replaceRange: NSRange)
    case tag(query: String, replaceRange: NSRange)

    var replaceRange: NSRange {
        switch self {
        case .slash(_, let r), .wikilink(_, let r), .tag(_, let r):
            return r
        }
    }
}

struct LogseqZoomBreadcrumb: Equatable, Identifiable {
    let lineIndex: Int
    let title: String
    var id: Int { lineIndex }
}

struct LogseqBlockZoomTarget: Equatable {
    let rootLineIndex: Int
    var endLineIndex: Int
    let baseIndent: Int
    let breadcrumbs: [LogseqZoomBreadcrumb]
    let subtreeText: String
}

// MARK: - Pure Logseq Outliner Helpers (Deterministic Subtree & Zoom Math)

enum LogseqOutliner {
    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,3})(\s+)(.*)$"#)

    static func indentLevel(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == "\t" { count += 4 }
            else if ch == " " { count += 1 }
            else { break }
        }
        return count
    }

    static func headingLevel(_ line: String) -> Int? {
        let ns = line as NSString
        guard let m = headingRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return m.range(at: 1).length
    }

    /// Computes the inclusive last line index belonging to the block subtree rooted at `idx`.
    /// Works for both headings (until same/higher heading) and indented outline blocks (all strictly-more-indented children).
    static func blockSubtreeEnd(lines: [String], at idx: Int, includeHeadingSection: Bool = false) -> Int {
        guard lines.indices.contains(idx) else { return idx }

        if includeHeadingSection, let hLevel = headingLevel(lines[idx]) {
            var lastNonEmpty = idx
            if idx + 1 < lines.count {
                for j in (idx + 1)..<lines.count {
                    if let nextLevel = headingLevel(lines[j]), nextLevel <= hLevel { break }
                    if !lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
                        lastNonEmpty = j
                    }
                }
            }
            return lastNonEmpty
        }

        let baseIndent = indentLevel(lines[idx])
        var lastChild = idx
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
        return lastChild
    }

    /// Strips markdown list/task/heading/priority chrome for clean breadcrumb labels.
    static func cleanBreadcrumbTitle(for rawLine: String) -> String {
        var s = rawLine.trimmingCharacters(in: .whitespaces)
        let patterns = [
            #"^#{1,3}\s+"#,
            #"^[-*]\s+\[[ xX]\]\s+"#,
            #"^[-*]\s+"#,
            #"^(?:TODO|DOING|LATER|NOW|WAITING|DONE)\s+"#,
            #"^\[#[ABC]\]\s+"#
        ]
        for pat in patterns {
            if let r = s.range(of: pat, options: .regularExpression) {
                s.removeSubrange(r)
            }
        }
        s = s.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "")
        s = s.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return "Block" }
        if s.count > 30 {
            return String(s.prefix(29)) + "…"
        }
        return s
    }

    private static func stripLeadingIndent(_ line: String, count: Int) -> String {
        guard count > 0 else { return line }
        var remaining = count
        var idx = line.startIndex
        while idx < line.endIndex && remaining > 0 {
            let ch = line[idx]
            if ch == " " {
                remaining -= 1
                idx = line.index(after: idx)
            } else if ch == "\t" {
                remaining = max(0, remaining - 4)
                idx = line.index(after: idx)
            } else {
                break
            }
        }
        return String(line[idx...])
    }

    /// Computes a Logseq Block Zoom slice + ancestor breadcrumb chain for `lineIndex`.
    static func computeBlockZoom(in body: String, atLine lineIndex: Int) -> LogseqBlockZoomTarget? {
        let lines = body.components(separatedBy: "\n")
        guard lines.indices.contains(lineIndex) else { return nil }
        let rootLine = lines[lineIndex]
        if rootLine.trimmingCharacters(in: .whitespaces).isEmpty { return nil }

        let endIdx = blockSubtreeEnd(lines: lines, at: lineIndex, includeHeadingSection: true)
        let baseIndent = indentLevel(rootLine)

        // Build ancestor breadcrumb chain walking upward
        var ancestors: [LogseqZoomBreadcrumb] = []
        var neededIndent = baseIndent
        let rootHeadingLevel = headingLevel(rootLine)
        var neededHeadingLevel = rootHeadingLevel

        if lineIndex > 0 {
            for k in stride(from: lineIndex - 1, through: 0, by: -1) {
                let candidate = lines[k]
                let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }

                if let hLevel = headingLevel(candidate) {
                    if let curH = neededHeadingLevel {
                        if hLevel < curH {
                            ancestors.append(LogseqZoomBreadcrumb(lineIndex: k, title: cleanBreadcrumbTitle(for: candidate)))
                            neededHeadingLevel = hLevel
                            neededIndent = 0
                        }
                    } else if neededIndent == 0 || indentLevel(candidate) < neededIndent {
                        ancestors.append(LogseqZoomBreadcrumb(lineIndex: k, title: cleanBreadcrumbTitle(for: candidate)))
                        neededHeadingLevel = hLevel
                        neededIndent = 0
                    }
                } else if neededHeadingLevel == nil {
                    let cIndent = indentLevel(candidate)
                    if cIndent < neededIndent {
                        ancestors.append(LogseqZoomBreadcrumb(lineIndex: k, title: cleanBreadcrumbTitle(for: candidate)))
                        neededIndent = cIndent
                    }
                }
            }
        }

        ancestors.reverse()
        ancestors.append(LogseqZoomBreadcrumb(lineIndex: lineIndex, title: cleanBreadcrumbTitle(for: rootLine)))

        let slice = Array(lines[lineIndex...endIdx]).map { line in
            line.trimmingCharacters(in: .whitespaces).isEmpty ? "" : stripLeadingIndent(line, count: baseIndent)
        }
        return LogseqBlockZoomTarget(
            rootLineIndex: lineIndex,
            endLineIndex: endIdx,
            baseIndent: baseIndent,
            breadcrumbs: ancestors,
            subtreeText: slice.joined(separator: "\n")
        )
    }

    /// Splices edits made inside a zoomed block cleanly back into the full note body, restoring `baseIndent`.
    static func spliceZoomedSubtree(
        originalBody: String,
        target: LogseqBlockZoomTarget,
        editedSubtree: String
    ) -> (body: String, updatedTarget: LogseqBlockZoomTarget) {
        var lines = originalBody.components(separatedBy: "\n")
        let safeStart = max(0, min(target.rootLineIndex, lines.count))
        let safeEnd = max(safeStart, min(target.endLineIndex, max(0, lines.count - 1)))

        let indentPad = String(repeating: " ", count: max(0, target.baseIndent))
        let editedLines = editedSubtree.components(separatedBy: "\n").map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return "" }
            return indentPad + line
        }

        if lines.isEmpty {
            lines = editedLines
        } else if safeStart <= safeEnd && safeEnd < lines.count {
            lines.replaceSubrange(safeStart...safeEnd, with: editedLines)
        } else {
            lines.append(contentsOf: editedLines)
        }

        var updated = target
        updated.endLineIndex = safeStart + max(0, editedLines.count - 1)
        if let firstEdited = editedLines.first, !updated.breadcrumbs.isEmpty {
            let lastIdx = updated.breadcrumbs.count - 1
            let oldCrumb = updated.breadcrumbs[lastIdx]
            var crumbs = updated.breadcrumbs
            crumbs[lastIdx] = LogseqZoomBreadcrumb(lineIndex: oldCrumb.lineIndex, title: cleanBreadcrumbTitle(for: firstEdited))
            updated = LogseqBlockZoomTarget(
                rootLineIndex: updated.rootLineIndex,
                endLineIndex: updated.endLineIndex,
                baseIndent: updated.baseIndent,
                breadcrumbs: crumbs,
                subtreeText: editedSubtree
            )
        }

        return (lines.joined(separator: "\n"), updated)
    }
}

// MARK: - Live Preview Editor Controller (Toolbar, Slash Menu & Command Palette Bridge)

@MainActor
final class ObsidianLiveEditorController: ObservableObject {
    weak var textView: LivePreviewTextView?

    private static let taskKeywordLineRegex = try! NSRegularExpression(
        pattern: #"^(\s*(?:[-*]\s+)?)(TODO|DOING|LATER|NOW|WAITING|DONE)(\s+|$)(.*)$"#
    )
    private static let checkboxLineRegex = try! NSRegularExpression(
        pattern: #"^(\s*[-*]\s+)(\[([ xX])\])(\s*)(.*)$"#
    )
    private static let priorityTokenRegex = try! NSRegularExpression(
        pattern: #"\[#([ABC])\]\s*"#
    )
    private static let priorityInsertPrefixRegex = try! NSRegularExpression(
        pattern: #"^(\s*(?:[-*]\s+)?(?:\[[ xX]\]\s+)?(?:(?:TODO|DOING|LATER|NOW|WAITING|DONE)\s+)?)"#
    )

    func insertWrapped(open: String, close: String) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let sel = tv.selectedRange
        let ns = (tv.text ?? "") as NSString
        let safeLoc = min(sel.location, ns.length)
        let safeSel = NSRange(location: safeLoc, length: min(sel.length, max(0, ns.length - safeLoc)))
        let selected = safeSel.length > 0 ? ns.substring(with: safeSel) : ""
        let replacement = open + selected + close
        let cursor = safeSel.location + (open as NSString).length + (selected as NSString).length
        tv.performInputSafeReplacement(in: safeSel, with: replacement, newCursorLocation: cursor)
    }

    func prefixCurrentLine(_ prefix: String) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let ns = (tv.text ?? "") as NSString
        let sel = tv.selectedRange
        let clampedLoc = min(sel.location, ns.length)
        let lineRange = ns.lineRange(for: NSRange(location: clampedLoc, length: 0))
        let lineText = ns.substring(with: lineRange)
        // Headings always insert at column 0; bullets/checkboxes/quotes preserve leading indentation
        let indentLen: Int = prefix.hasPrefix("#") ? 0 : (lineText.prefix(while: { $0 == " " || $0 == "\t" }) as NSString).length
        let insertAt = lineRange.location + indentLen
        let newCursor = clampedLoc >= insertAt ? (clampedLoc + (prefix as NSString).length) : clampedLoc
        tv.performInputSafeReplacement(in: NSRange(location: insertAt, length: 0), with: prefix, newCursorLocation: newCursor)
    }

    func appendLineAndFocus(_ text: String) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let current = tv.text ?? ""
        let needsNewline = !current.isEmpty && !current.hasSuffix("\n")
        let insertion = (needsNewline ? "\n" : "") + text
        let endLoc = (current as NSString).length
        tv.performInputSafeReplacement(in: NSRange(location: endLoc, length: 0), with: insertion, newCursorLocation: endLoc + (insertion as NSString).length)
    }

    func replaceTriggerRange(_ range: NSRange, with replacement: String, cursorOffsetFromEnd: Int = 0) {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let ns = (tv.text ?? "") as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= ns.length else { return }
        let targetCursor = range.location + (replacement as NSString).length + cursorOffsetFromEnd
        tv.performInputSafeReplacement(in: range, with: replacement, newCursorLocation: targetCursor)
    }

    // MARK: - Logseq Outliner Operations (Indent / Outdent / Move Up / Move Down / Cycle Task / Priority / Fold All)

    private func lineStartOffsets(in lines: [String]) -> [Int] {
        var offsets: [Int] = []
        offsets.reserveCapacity(lines.count)
        var acc = 0
        for line in lines {
            offsets.append(acc)
            acc += (line as NSString).length + 1
        }
        return offsets
    }

    func currentLineIndex() -> Int? {
        guard let tv = textView else { return nil }
        let full = tv.text ?? ""
        let lines = full.components(separatedBy: "\n")
        let offsets = lineStartOffsets(in: lines)
        let cursor = min(tv.selectedRange.location, (full as NSString).length)
        var found = 0
        for i in 0..<offsets.count {
            if offsets[i] <= cursor {
                found = i
            } else {
                break
            }
        }
        return found
    }

    /// Logseq `Tab`: Indents the current block and its entire indented subtree by 2 spaces.
    func indentCurrentBlock() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let full = tv.text ?? ""
        var lines = full.components(separatedBy: "\n")
        guard !lines.isEmpty else { return }
        let offsets = lineStartOffsets(in: lines)
        let sel = tv.selectedRange
        guard let idx = currentLineIndex(), lines.indices.contains(idx) else { return }

        let endIdx = LogseqOutliner.blockSubtreeEnd(lines: lines, at: idx)
        let cursorInLine = max(0, sel.location - offsets[idx])

        for i in idx...endIdx {
            if i == idx || !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                lines[i] = "  " + lines[i]
            }
        }

        let updated = lines.joined(separator: "\n")
        let newOffsets = lineStartOffsets(in: lines)
        let newCursor = min(newOffsets[idx] + cursorInLine + 2, (updated as NSString).length)
        applyFullTextMutation(on: tv, updatedText: updated, newCursorLocation: newCursor)
    }

    /// Logseq `Shift+Tab`: Outdents the current block and its entire indented subtree by up to 2 spaces.
    func outdentCurrentBlock() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let full = tv.text ?? ""
        var lines = full.components(separatedBy: "\n")
        guard !lines.isEmpty else { return }
        let offsets = lineStartOffsets(in: lines)
        let sel = tv.selectedRange
        guard let idx = currentLineIndex(), lines.indices.contains(idx) else { return }
        guard LogseqOutliner.indentLevel(lines[idx]) > 0 else { return }

        let endIdx = LogseqOutliner.blockSubtreeEnd(lines: lines, at: idx)
        let cursorInLine = max(0, sel.location - offsets[idx])
        var removedOnRoot = 0

        for i in idx...endIdx {
            let line = lines[i]
            if line.hasPrefix("\t") {
                lines[i] = String(line.dropFirst(1))
                if i == idx { removedOnRoot = 1 }
            } else if line.hasPrefix("  ") {
                lines[i] = String(line.dropFirst(2))
                if i == idx { removedOnRoot = 2 }
            } else if line.hasPrefix(" ") {
                lines[i] = String(line.dropFirst(1))
                if i == idx { removedOnRoot = 1 }
            }
        }

        let updated = lines.joined(separator: "\n")
        let newOffsets = lineStartOffsets(in: lines)
        let newCursor = min(newOffsets[idx] + max(0, cursorInLine - removedOnRoot), (updated as NSString).length)
        applyFullTextMutation(on: tv, updatedText: updated, newCursorLocation: newCursor)
    }

    /// Logseq `Cmd+Shift+Up`: Moves the current block (with all its indented children) above its previous sibling block.
    func moveCurrentBlockUp() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let full = tv.text ?? ""
        var lines = full.components(separatedBy: "\n")
        guard lines.count > 1 else { return }
        let offsets = lineStartOffsets(in: lines)
        let sel = tv.selectedRange
        guard let idx = currentLineIndex(), idx > 0, lines.indices.contains(idx) else { return }

        let endIdx = LogseqOutliner.blockSubtreeEnd(lines: lines, at: idx)
        let baseIndent = LogseqOutliner.indentLevel(lines[idx])
        let cursorInLine = max(0, sel.location - offsets[idx])

        var prevStart = idx - 1
        if !lines[prevStart].trimmingCharacters(in: .whitespaces).isEmpty {
            while prevStart > 0 && LogseqOutliner.indentLevel(lines[prevStart]) > baseIndent {
                prevStart -= 1
            }
            if LogseqOutliner.indentLevel(lines[prevStart]) < baseIndent {
                return
            }
        }

        let currentSlice = Array(lines[idx...endIdx])
        let prevSlice = Array(lines[prevStart...(idx - 1)])
        lines.replaceSubrange(prevStart...endIdx, with: currentSlice + prevSlice)

        let updated = lines.joined(separator: "\n")
        let newOffsets = lineStartOffsets(in: lines)
        let newCursor = min(newOffsets[prevStart] + cursorInLine, (updated as NSString).length)
        applyFullTextMutation(on: tv, updatedText: updated, newCursorLocation: newCursor)
    }

    /// Logseq `Cmd+Shift+Down`: Moves the current block (with all its indented children) below its next sibling block.
    func moveCurrentBlockDown() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let full = tv.text ?? ""
        var lines = full.components(separatedBy: "\n")
        guard lines.count > 1 else { return }
        let offsets = lineStartOffsets(in: lines)
        let sel = tv.selectedRange
        guard let idx = currentLineIndex(), lines.indices.contains(idx) else { return }

        let endIdx = LogseqOutliner.blockSubtreeEnd(lines: lines, at: idx)
        guard endIdx + 1 < lines.count else { return }

        let baseIndent = LogseqOutliner.indentLevel(lines[idx])
        let cursorInLine = max(0, sel.location - offsets[idx])
        let nextStart = endIdx + 1
        let nextEnd: Int

        if lines[nextStart].trimmingCharacters(in: .whitespaces).isEmpty {
            nextEnd = nextStart
        } else {
            if LogseqOutliner.indentLevel(lines[nextStart]) < baseIndent {
                return
            }
            nextEnd = LogseqOutliner.blockSubtreeEnd(lines: lines, at: nextStart)
        }

        let currentSlice = Array(lines[idx...endIdx])
        let nextSlice = Array(lines[nextStart...nextEnd])
        lines.replaceSubrange(idx...nextEnd, with: nextSlice + currentSlice)

        let targetLineIdx = idx + nextSlice.count
        let updated = lines.joined(separator: "\n")
        let newOffsets = lineStartOffsets(in: lines)
        let newCursor = min(newOffsets[targetLineIdx] + cursorInLine, (updated as NSString).length)
        applyFullTextMutation(on: tv, updatedText: updated, newCursorLocation: newCursor)
    }

    /// Logseq `Cmd+Enter`: Cycles Logseq task workflow (`TODO → DOING → DONE → plain`, `LATER → NOW → DONE → plain`) or Obsidian checkboxes (`- [ ] → - [x] → plain`).
    func cycleTaskStateOnCurrentLine() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let full = tv.text ?? ""
        var lines = full.components(separatedBy: "\n")
        guard let idx = currentLineIndex(), lines.indices.contains(idx) else { return }

        let line = lines[idx]
        let nsLine = line as NSString
        let lineRange = NSRange(location: 0, length: nsLine.length)
        let oldOffsets = lineStartOffsets(in: lines)
        let cursorInLine = max(0, tv.selectedRange.location - oldOffsets[idx])

        let newLine: String
        let cursorDelta: Int

        if let m = Self.taskKeywordLineRegex.firstMatch(in: line, range: lineRange) {
            let prefix = nsLine.substring(with: m.range(at: 1))
            let keyword = nsLine.substring(with: m.range(at: 2))
            let rest = nsLine.substring(with: m.range(at: 4))
            let nextKeyword: String?
            switch keyword {
            case "TODO": nextKeyword = "DOING"
            case "DOING": nextKeyword = "DONE"
            case "LATER": nextKeyword = "NOW"
            case "NOW": nextKeyword = "DONE"
            case "WAITING": nextKeyword = "DOING"
            case "DONE": nextKeyword = nil
            default: nextKeyword = nil
            }
            newLine = (nextKeyword != nil) ? (prefix + nextKeyword! + " " + rest) : (prefix + rest)
            cursorDelta = (newLine as NSString).length - nsLine.length
        } else if let m = Self.checkboxLineRegex.firstMatch(in: line, range: lineRange) {
            let prefix = nsLine.substring(with: m.range(at: 1))
            let mark = nsLine.substring(with: m.range(at: 3)).lowercased()
            let rest = nsLine.substring(with: m.range(at: 5))
            newLine = (mark == "x") ? (prefix + rest) : (prefix + "[x] " + rest)
            cursorDelta = (newLine as NSString).length - nsLine.length
        } else {
            let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
            let trimmed = String(line.dropFirst(indent.count))
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let bullet = String(trimmed.prefix(2))
                let rest = String(trimmed.dropFirst(2))
                newLine = indent + bullet + "TODO " + rest
            } else {
                newLine = indent + "- TODO " + trimmed
            }
            cursorDelta = (newLine as NSString).length - nsLine.length
        }

        lines[idx] = newLine
        let updated = lines.joined(separator: "\n")
        let newOffsets = lineStartOffsets(in: lines)
        let lineMax = (newLine as NSString).length
        let newCursor = newOffsets[idx] + max(0, min(lineMax, cursorInLine + cursorDelta))
        applyFullTextMutation(on: tv, updatedText: updated, newCursorLocation: newCursor, immediateSave: true)
    }

    /// Logseq Priority Cycling (`[#A] → [#B] → [#C] → none`) on the current block.
    func cyclePriorityOnCurrentLine() {
        guard let tv = textView else { return }
        tv.becomeFirstResponder()
        let full = tv.text ?? ""
        var lines = full.components(separatedBy: "\n")
        guard let idx = currentLineIndex(), lines.indices.contains(idx) else { return }

        let line = lines[idx]
        let nsLine = line as NSString
        let lineRange = NSRange(location: 0, length: nsLine.length)
        let oldOffsets = lineStartOffsets(in: lines)
        let cursorInLine = max(0, tv.selectedRange.location - oldOffsets[idx])

        let newLine: String
        if let m = Self.priorityTokenRegex.firstMatch(in: line, range: lineRange) {
            let level = nsLine.substring(with: m.range(at: 1))
            let replacement: String
            switch level {
            case "A": replacement = "[#B] "
            case "B": replacement = "[#C] "
            default: replacement = ""
            }
            newLine = nsLine.replacingCharacters(in: m.range, with: replacement)
        } else if let pm = Self.priorityInsertPrefixRegex.firstMatch(in: line, range: lineRange) {
            let insertLoc = NSMaxRange(pm.range(at: 1))
            newLine = nsLine.replacingCharacters(in: NSRange(location: insertLoc, length: 0), with: "[#A] ")
        } else {
            newLine = "[#A] " + line
        }

        let delta = (newLine as NSString).length - nsLine.length
        lines[idx] = newLine
        let updated = lines.joined(separator: "\n")
        let newOffsets = lineStartOffsets(in: lines)
        let lineMax = (newLine as NSString).length
        let newCursor = newOffsets[idx] + max(0, min(lineMax, cursorInLine + delta))
        applyFullTextMutation(on: tv, updatedText: updated, newCursorLocation: newCursor, immediateSave: true)
    }

    func collapseAllBlocks() {
        guard let tv = textView else { return }
        let lines = (tv.text ?? "").components(separatedBy: "\n")
        var folded: Set<Int> = []
        for i in 0..<lines.count {
            if LivePreviewTextView.foldEndIndex(lines: lines, at: i) != nil {
                folded.insert(i)
            }
        }
        tv.foldedLines = folded
        tv.onFoldedLinesChanged?(folded)
        tv.restyleLivePreview()
        tv.invalidateIntrinsicContentSizeIfNeeded()
    }

    func expandAllBlocks() {
        guard let tv = textView else { return }
        tv.foldedLines = []
        tv.onFoldedLinesChanged?([])
        tv.restyleLivePreview()
        tv.invalidateIntrinsicContentSizeIfNeeded()
    }

    private func applyFullTextMutation(
        on tv: LivePreviewTextView,
        updatedText: String,
        newCursorLocation: Int,
        immediateSave: Bool = false
    ) {
        let fullRange = NSRange(location: 0, length: ((tv.text ?? "") as NSString).length)
        tv.performInputSafeReplacement(
            in: fullRange,
            with: updatedText,
            newCursorLocation: newCursorLocation,
            immediateSave: immediateSave
        )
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
        tv.performInputSafeReplacement(in: targetRange, with: "", newCursorLocation: targetRange.location)
        return cutText
    }

    func pasteAtCursor(_ string: String) {
        guard let tv = textView, !string.isEmpty else { return }
        tv.becomeFirstResponder()
        let sel = tv.selectedRange
        let nextLoc = sel.location + (string as NSString).length
        tv.performInputSafeReplacement(in: sel, with: string, newCursorLocation: nextLoc)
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
    var onTapTag: (String) -> Void = { _ in }
    var onTapExternalURL: (URL) -> Void = { _ in }
    var onTriggerChanged: (LogseqInlineTrigger?) -> Void = { _ in }
    var onZoomIntoBlock: (Int) -> Void = { _ in }
    let onFoldedLinesChanged: (Set<Int>) -> Void
    let onContentCommitted: (String, Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> LivePreviewTextView {
        // Explicit TextKit 1 construction prevents mid-flight TextKit 2 -> TextKit 1 fallback layout/IME glitches on iOS 17–26
        let tv = LivePreviewTextView(usingTextLayoutManager: false)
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
        tv.editorController = controller
        tv.onTapWikilink = { target in
            context.coordinator.parent.onTapWikilink(target)
        }
        tv.onTapTag = { tag in
            context.coordinator.parent.onTapTag(tag)
        }
        tv.onTapExternalURL = { url in
            context.coordinator.parent.onTapExternalURL(url)
        }
        tv.onTriggerChanged = { trigger in
            DispatchQueue.main.async {
                context.coordinator.parent.onTriggerChanged(trigger)
            }
        }
        tv.onZoomIntoBlock = { lineIndex in
            context.coordinator.parent.onZoomIntoBlock(lineIndex)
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
        uiView.editorController = controller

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
            uiView.clearInlineTrigger()
        }

        // Only push external changes (note switch, zoom switch, undo/redo, planner drag) — NEVER clobber active typing while first responder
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
            uiView.invalidateIntrinsicContentSizeIfNeeded()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LivePreviewTextView, context: Context) -> CGSize? {
        let fallbackWidth = uiView.bounds.width > 10 ? uiView.bounds.width : 330
        let targetWidth = max(40, proposal.width ?? fallbackWidth)
        if abs(uiView.textContainer.size.width - targetWidth) > 0.5 {
            uiView.textContainer.size = CGSize(width: targetWidth, height: .greatestFiniteMagnitude)
        }
        uiView.layoutManager.ensureLayout(for: uiView.textContainer)
        let fitted = uiView.sizeThatFits(CGSize(width: targetWidth, height: .greatestFiniteMagnitude))
        return CGSize(width: targetWidth, height: max(120, ceil(fitted.height)))
    }

    // MARK: - Coordinator (UITextViewDelegate + Debounced Sync + Smart Return + IME-Safe Auto-Pairing)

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
                liveTV.detectAndEmitInlineTrigger()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    liveTV.scrollCaretToCenterIfNeeded(animated: true, force: true)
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
            if let liveTV = textView as? LivePreviewTextView {
                liveTV.clearInlineTrigger()
                liveTV.restyleLivePreview(forceUnfocused: true)
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            guard let liveTV = textView as? LivePreviewTextView else { return }
            guard !liveTV.isPerformingProgrammaticEdit else { return }
            liveTV.restyleLivePreview()
            liveTV.detectAndEmitInlineTrigger()
            if liveTV.isFirstResponder {
                liveTV.scheduleCoalescedCaretScroll(animated: true)
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            guard let liveTV = textView as? LivePreviewTextView else { return }
            guard !liveTV.isPerformingProgrammaticEdit else { return }

            // Never mutate textStorage attributes while iOS keyboard IME / autocorrect has active marked text
            if liveTV.markedTextRange == nil {
                liveTV.restyleLivePreview()
                liveTV.detectAndEmitInlineTrigger()
            }
            liveTV.invalidateIntrinsicContentSizeIfNeeded()
            liveTV.scheduleCoalescedCaretScroll(animated: true)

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

        /// Smart Obsidian/Logseq list continuation, hardware Tab indent, and IME-safe bracket auto-pairing.
        /// Uses UITextInput `replace(_:withText:)` via `performInputSafeReplacement` so iOS keyboard autocorrect NEVER desyncs.
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard let liveTV = textView as? LivePreviewTextView else { return true }
            if liveTV.isPerformingProgrammaticEdit { return true }

            liveTV.unfoldIfRangeTouchesHidden(range)

            // CRITICAL: Never intercept while iOS keyboard IME / autocorrect / dictation has active marked text
            guard textView.markedTextRange == nil else { return true }

            let ns = (textView.text ?? "") as NSString

            // 1. Hardware Keyboard Tab -> Logseq block indent
            if text == "\t" && range.length == 0 {
                parent.controller.indentCurrentBlock()
                return false
            }

            // 2. Smart Return key (Obsidian checkboxes, Logseq tasks & bullets)
            if text == "\n" && range.length == 0 {
                let clampedLoc = min(range.location, ns.length)
                let lineRange = ns.lineRange(for: NSRange(location: clampedLoc, length: 0))
                let currentLine = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)

                // Empty checkbox (`- [ ] `) -> clear prefix
                if currentLine.range(of: #"^\s*[-*]\s+\[[ xX]\]\s*$"#, options: .regularExpression) != nil {
                    let replaceRange = NSRange(location: lineRange.location, length: max(0, clampedLoc - lineRange.location))
                    liveTV.performInputSafeReplacement(in: replaceRange, with: "", newCursorLocation: lineRange.location)
                    return false
                }

                // Active checkbox line -> continue with `- [ ] `
                if let m = currentLine.range(of: #"^(\s*)[-*]\s+\[[ xX]\]\s+"#, options: .regularExpression) {
                    let indent = String(currentLine[m]).prefix(while: { $0 == " " || $0 == "\t" })
                    let insertion = "\n\(indent)- [ ] "
                    liveTV.performInputSafeReplacement(
                        in: range,
                        with: insertion,
                        newCursorLocation: range.location + (insertion as NSString).length
                    )
                    return false
                }

                // Empty Logseq task bullet (`- TODO ` / `- DOING ` / etc.) -> clear prefix
                if currentLine.range(of: #"^\s*[-*]\s+(?:TODO|DOING|LATER|NOW|WAITING|DONE)\s*$"#, options: .regularExpression) != nil {
                    let replaceRange = NSRange(location: lineRange.location, length: max(0, clampedLoc - lineRange.location))
                    liveTV.performInputSafeReplacement(in: replaceRange, with: "", newCursorLocation: lineRange.location)
                    return false
                }

                // Empty bullet (`- `) -> outdent if indented, else clear prefix
                if currentLine.range(of: #"^\s*[-*]\s*$"#, options: .regularExpression) != nil {
                    if LogseqOutliner.indentLevel(currentLine) >= 2 {
                        parent.controller.outdentCurrentBlock()
                        return false
                    }
                    let replaceRange = NSRange(location: lineRange.location, length: max(0, clampedLoc - lineRange.location))
                    liveTV.performInputSafeReplacement(in: replaceRange, with: "", newCursorLocation: lineRange.location)
                    return false
                }

                // Active bullet line (including Logseq task bullets like `- TODO Write spec`) -> continue with `- `
                if let m = currentLine.range(of: #"^(\s*)[-*]\s+"#, options: .regularExpression) {
                    let indent = String(currentLine[m]).prefix(while: { $0 == " " || $0 == "\t" })
                    let insertion = "\n\(indent)- "
                    liveTV.performInputSafeReplacement(
                        in: range,
                        with: insertion,
                        newCursorLocation: range.location + (insertion as NSString).length
                    )
                    return false
                }

                return true
            }

            // 3. Paired Backspace (deleting opening char of empty `[]`, `()`, `` `` deletes both)
            if text.isEmpty && range.length == 1 && NSMaxRange(range) < ns.length {
                let deleting = ns.substring(with: range)
                let nextChar = ns.substring(with: NSRange(location: NSMaxRange(range), length: 1))
                let isEmptyPair = (deleting == "[" && nextChar == "]")
                    || (deleting == "(" && nextChar == ")")
                    || (deleting == "`" && nextChar == "`")
                if isEmptyPair {
                    liveTV.performInputSafeReplacement(
                        in: NSRange(location: range.location, length: 2),
                        with: "",
                        newCursorLocation: range.location
                    )
                    return false
                }
            }

            // 4. IME-Safe Auto-Pairing & Closing Skip-Over (`[`, `(`, `` ` ``)
            if range.length == 0 && text.count == 1 {
                let nextChar: String? = (range.location < ns.length)
                    ? ns.substring(with: NSRange(location: range.location, length: 1))
                    : nil

                // Skip over matching auto-closed delimiter
                if (text == "]" || text == ")" || text == "`"), nextChar == text {
                    textView.selectedRange = NSRange(location: range.location + 1, length: 0)
                    liveTV.detectAndEmitInlineTrigger()
                    return false
                }

                // Auto-pair opening delimiter only when followed by whitespace, EOL, or closing bracket
                let canPairAfter: Bool = {
                    guard let nc = nextChar else { return true }
                    return nc == " " || nc == "\n" || nc == "\t" || nc == "]" || nc == ")" || nc == "," || nc == "."
                }()

                if canPairAfter {
                    let closeChar: String?
                    switch text {
                    case "[": closeChar = "]"
                    case "(": closeChar = ")"
                    case "`": closeChar = "`"
                    default: closeChar = nil
                    }
                    if let close = closeChar {
                        liveTV.performInputSafeReplacement(
                            in: range,
                            with: text + close,
                            newCursorLocation: range.location + 1
                        )
                        return false
                    }
                }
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

// MARK: - LivePreviewTextView (Hybrid Obsidian + Logseq Outliner Engine & CoreGraphics Vector Drawing)

final class LivePreviewTextView: UITextView, UIGestureRecognizerDelegate {

    enum DrawnGlyphKind {
        case checkbox(isDone: Bool)
        case bullet(isFolded: Bool, lineIndex: Int)
        case quoteBar
        case foldArrow
        case horizontalRule
        case taskBadge(keyword: String)
        case priorityBadge(level: String)
        case inlineCodePill
    }

    struct DrawnGlyph {
        let tokenRange: NSRange
        let kind: DrawnGlyphKind
    }

    struct BulletThreadGuide {
        let lineContentRange: NSRange
        let indentLevels: Int
        let activeLevel: Int?
    }

    struct WikilinkHitRegion {
        let range: NSRange
        let target: String
    }

    struct TagHitRegion {
        let range: NSRange
        let tag: String
    }

    struct ExternalLinkHitRegion {
        let range: NSRange
        let url: URL
    }

    struct TaskKeywordHitRegion {
        let range: NSRange
        let keyword: String
    }

    struct PriorityHitRegion {
        let range: NSRange
        let level: String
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
        case taskKeyword(range: NSRange, keyword: String)
        case priority(range: NSRange, level: String)
        case wikilink(target: String, range: NSRange)
        case tag(name: String, range: NSRange)
        case externalURL(url: URL, range: NSRange)
        case foldableLine(lineIndex: Int, contentRange: NSRange)
    }

    weak var editorController: ObsidianLiveEditorController?
    var onTapWikilink: ((String) -> Void)?
    var onTapTag: ((String) -> Void)?
    var onTapExternalURL: ((URL) -> Void)?
    var onTriggerChanged: ((LogseqInlineTrigger?) -> Void)?
    var onZoomIntoBlock: ((Int) -> Void)?
    var onCheckboxToggled: ((String) -> Void)?
    var onProgrammaticEdit: ((String) -> Void)?
    var onFoldedLinesChanged: ((Set<Int>) -> Void)?
    var foldedLines: Set<Int> = []

    fileprivate var isPerformingProgrammaticEdit = false

    private var drawnGlyphs: [DrawnGlyph] = []
    private var threadGuides: [BulletThreadGuide] = []
    private var wikilinkRegions: [WikilinkHitRegion] = []
    private var tagRegions: [TagHitRegion] = []
    private var externalLinkRegions: [ExternalLinkHitRegion] = []
    private var taskKeywordRegions: [TaskKeywordHitRegion] = []
    private var priorityRegions: [PriorityHitRegion] = []
    private var foldableRegions: [FoldableLineRegion] = []

    private var isStyling = false
    private var lastStyledText: String = ""
    private var lastStyledSelection: NSRange = NSRange(location: NSNotFound, length: 0)
    private var lastStyledFoldedLines: Set<Int> = []
    private var lastStyledFocused: Bool = false
    private var lastEmittedTrigger: LogseqInlineTrigger? = nil
    private var lastIntrinsicHeight: CGFloat = 0
    private var lastScrolledCaretLineY: CGFloat = -.infinity
    private var caretScrollScheduled = false

    private var customTapRecognizer: UITapGestureRecognizer?
    private var customDoubleTapRecognizer: UITapGestureRecognizer?
    private var customLongPressRecognizer: UILongPressGestureRecognizer?

    // Precompiled token regexes (zero compilation per keystroke)
    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,3})(\s+)(.*)$"#)
    private static let hrRegex = try! NSRegularExpression(pattern: #"^\s*(?:---+|\*\*\*+|___+)\s*$"#)
    private static let taskRegex = try! NSRegularExpression(pattern: #"^(\s*)([-*]\s+\[([ xX])\](?:\s+|$))(.*)$"#)
    private static let bulletRegex = try! NSRegularExpression(pattern: #"^(\s*)([-*](?:\s+|$))(.*)$"#)
    private static let quoteRegex = try! NSRegularExpression(pattern: #"^(\s*)(>(?:\s+|$))(.*)$"#)
    private static let logseqKeywordRegex = try! NSRegularExpression(pattern: #"^(\s*(?:[-*]\s+)?)(TODO|DOING|LATER|NOW|WAITING|DONE)(\s+|$)(.*)$"#)
    private static let priorityRegex = try! NSRegularExpression(pattern: #"(\[#)([ABC])(\])"#)
    private static let boldRegex = try! NSRegularExpression(pattern: #"(\*\*)([^*]+)(\*\*)"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)(\*)([^*]+)(\*)(?!\*)"#)
    private static let strikeRegex = try! NSRegularExpression(pattern: #"(~~)([^~\n]+)(~~)"#)
    private static let highlightRegex = try! NSRegularExpression(pattern: #"(==)([^=\n]+)(==)"#)
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"(`)([^`\n]+)(`)"#)
    private static let externalLinkRegex = try! NSRegularExpression(pattern: #"(?<!\[)(\[)([^\]\n]+)(\]\()((?:https?://)[^\s\)\n]+)(\))"#)
    private static let wikilinkRegex = try! NSRegularExpression(pattern: #"(\[\[)([^\]]+)(\]\])"#)
    private static let inlineTagRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_#/\[])(#([A-Za-z][A-Za-z0-9_/-]*))"#)
    private static let timeTokenRegex = try! NSRegularExpression(pattern: #"(?:\d{1,2}-\d{1,2}-\d{4}\s+)?\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?"#)

    // Theme colors & fonts matching Keisaku/ManageMe
    private static let textColor = UIColor(red: 179/255, green: 179/255, blue: 179/255, alpha: 1.0)
    private static let headingColor = UIColor(red: 224/255, green: 224/255, blue: 228/255, alpha: 1.0)
    private static let subColor = UIColor(red: 122/255, green: 122/255, blue: 128/255, alpha: 1.0)
    private static let accentColor = UIColor(red: 1.0, green: 166/255, blue: 0.0, alpha: 1.0)
    private static let accentBright = UIColor(red: 1.0, green: 196/255, blue: 82/255, alpha: 1.0)
    private static let urgentColor = UIColor(red: 1.0, green: 122/255, blue: 89/255, alpha: 1.0)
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
    private static let listTokenFont = UIFont.monospacedSystemFont(ofSize: 7.2, weight: .regular)
    private static let indentSpaceFont = UIFont.monospacedSystemFont(ofSize: 15.0, weight: .regular)
    private static let badgeBracketFont = UIFont.monospacedSystemFont(ofSize: 3.4, weight: .regular)
    private static let monoTimeFont = UIFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .light)
    private static let inlineCodeFont = UIFont.monospacedSystemFont(ofSize: 12.8, weight: .regular)
    private static let taskBadgeFont = UIFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold)
    private static let priorityBadgeFont = UIFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold)

    // Exact measured widths so checkbox column (26pt), bullet column (26pt), indent levels (18pt/level), and hanging indents never shift by even 0.5pt
    private static let fixedBodyLineHeight: CGFloat = ceil(baseFont.lineHeight) + 1.0
    private static let listColumnWidth: CGFloat = ("- [ ] " as NSString).size(withAttributes: [.font: listTokenFont]).width
    private static let singleListGlyphWidth: CGFloat = ("-" as NSString).size(withAttributes: [.font: listTokenFont]).width
    private static let singleIndentSpaceWidth: CGFloat = (" " as NSString).size(withAttributes: [.font: indentSpaceFont]).width
    private static let twoSpaceIndentWidth: CGFloat = ("  " as NSString).size(withAttributes: [.font: indentSpaceFont]).width

    // Only touch our own presentation keys — never wipe UIKit's internal IME/autocorrect/spelling attributes!
    private static let managedAttributeKeys: [NSAttributedString.Key] = [
        .font, .foregroundColor, .paragraphStyle,
        .strikethroughStyle, .strikethroughColor,
        .underlineStyle, .underlineColor,
        .backgroundColor, .kern
    ]

    private static func makeBodyParagraphStyle(headIndent: CGFloat = 0) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = fixedBodyLineHeight
        p.maximumLineHeight = fixedBodyLineHeight
        p.lineSpacing = 3.5
        p.paragraphSpacing = 5.0
        p.headIndent = headIndent
        return p
    }

    private static func makeHeadingParagraphStyle(for font: UIFont) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        let h = ceil(font.lineHeight) + 2.0
        p.minimumLineHeight = h
        p.maximumLineHeight = h
        p.lineSpacing = 3.0
        p.paragraphSpacing = 6.0
        return p
    }

    private static let defaultBodyPara = makeBodyParagraphStyle(headIndent: 0)
    private static let h1Para = makeHeadingParagraphStyle(for: h1Font)
    private static let h2Para = makeHeadingParagraphStyle(for: h2Font)
    private static let h3Para = makeHeadingParagraphStyle(for: h3Font)
    private static let collapsedPara: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = 0.01
        p.maximumLineHeight = 0.01
        p.lineSpacing = 0
        p.paragraphSpacing = 0
        p.paragraphSpacingBefore = 0
        return p
    }()

    // MARK: - Hardware Keyboard Logseq Shortcuts (Shift+Tab, Cmd+Shift+Up/Down, Cmd+Enter)

    override var keyCommands: [UIKeyCommand]? {
        var cmds = super.keyCommands ?? []
        let outdent = UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(handleShortcutOutdent))
        outdent.wantsPriorityOverSystemBehavior = true
        let moveUp = UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [.command, .shift], action: #selector(handleShortcutMoveUp))
        moveUp.wantsPriorityOverSystemBehavior = true
        let moveDown = UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [.command, .shift], action: #selector(handleShortcutMoveDown))
        moveDown.wantsPriorityOverSystemBehavior = true
        let cycleTask = UIKeyCommand(input: "\r", modifierFlags: .command, action: #selector(handleShortcutCycleTask))
        cycleTask.wantsPriorityOverSystemBehavior = true
        cmds.append(contentsOf: [outdent, moveUp, moveDown, cycleTask])
        return cmds
    }

    @objc private func handleShortcutOutdent() { editorController?.outdentCurrentBlock() }
    @objc private func handleShortcutMoveUp() { editorController?.moveCurrentBlockUp() }
    @objc private func handleShortcutMoveDown() { editorController?.moveCurrentBlockDown() }
    @objc private func handleShortcutCycleTask() { editorController?.cycleTaskStateOnCurrentLine() }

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

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleBulletDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = true
        doubleTap.delegate = self
        addGestureRecognizer(doubleTap)
        customDoubleTapRecognizer = doubleTap

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleCustomLongPress(_:)))
        longPress.minimumPressDuration = 0.28
        longPress.cancelsTouchesInView = true
        longPress.delegate = self
        addGestureRecognizer(longPress)
        customLongPressRecognizer = longPress
    }

    private func hitBulletLineIndex(at pt: CGPoint) -> Int? {
        for glyph in drawnGlyphs {
            if case .bullet(_, let lineIndex) = glyph.kind {
                let rect = visualRect(for: glyph.tokenRange)
                if !rect.isEmpty {
                    let bulletBox = CGRect(x: rect.minX - 6, y: rect.minY - 6, width: 28, height: rect.height + 12)
                    if bulletBox.contains(pt) {
                        return lineIndex
                    }
                }
            }
        }
        return nil
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === customDoubleTapRecognizer {
            let pt = gestureRecognizer.location(in: self)
            return hitBulletLineIndex(at: pt) != nil
        }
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
            case .foldableLine, .wikilink, .tag, .externalURL, .taskKeyword, .priority:
                return true
            case .checkbox, .none:
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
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

        // 2. Logseq Task Keyword badge
        for tk in taskKeywordRegions {
            let rect = visualRect(for: tk.range)
            if !rect.isEmpty && rect.insetBy(dx: -5, dy: -5).contains(pt) {
                return .taskKeyword(range: tk.range, keyword: tk.keyword)
            }
        }

        // 3. Logseq Priority badge
        for pr in priorityRegions {
            let rect = visualRect(for: pr.range)
            if !rect.isEmpty && rect.insetBy(dx: -5, dy: -5).contains(pt) {
                return .priority(range: pr.range, level: pr.level)
            }
        }

        // 4. [[Wikilink]]
        for link in wikilinkRegions {
            let rect = visualRect(for: link.range)
            if !rect.isEmpty && rect.insetBy(dx: -2, dy: -4).contains(pt) {
                return .wikilink(target: link.target, range: link.range)
            }
        }

        // 5. External [label](https://...) link
        for ext in externalLinkRegions {
            let rect = visualRect(for: ext.range)
            if !rect.isEmpty && rect.insetBy(dx: -2, dy: -4).contains(pt) {
                return .externalURL(url: ext.url, range: ext.range)
            }
        }

        // 6. Clickable #tag
        for tag in tagRegions {
            let rect = visualRect(for: tag.range)
            if !rect.isEmpty && rect.insetBy(dx: -2, dy: -4).contains(pt) {
                return .tag(name: tag.tag, range: tag.range)
            }
        }

        // 7. Foldable parent line (heading or line with indented children) — unless user is already editing that line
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

    // MARK: - UITextInput-Safe Programmatic Replacement (Keeps iOS Keyboard Autocorrect & Undo 100% Synced)

    func performInputSafeReplacement(
        in range: NSRange,
        with replacement: String,
        newCursorLocation: Int? = nil,
        immediateSave: Bool = false
    ) {
        unfoldIfRangeTouchesHidden(range)
        let ns = (text ?? "") as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= ns.length else { return }

        isPerformingProgrammaticEdit = true
        if let startPos = position(from: beginningOfDocument, offset: range.location),
           let endPos = position(from: startPos, offset: range.length),
           let uiRange = textRange(from: startPos, to: endPos) {
            // UITextInput `replace(_:withText:)` properly notifies `inputDelegate` so iOS keyboard
            // autocorrect & word buffer never desync (fixes "Life -> fe" word-eating!).
            self.replace(uiRange, withText: replacement)
        } else {
            textStorage.replaceCharacters(in: range, with: replacement)
        }

        let finalLen = ((text ?? "") as NSString).length
        let targetCursor = newCursorLocation ?? (range.location + (replacement as NSString).length)
        let clampedCursor = max(0, min(targetCursor, finalLen))
        selectedRange = NSRange(location: clampedCursor, length: 0)
        typingAttributes = [
            .font: Self.baseFont,
            .foregroundColor: Self.textColor,
            .paragraphStyle: Self.defaultBodyPara
        ]
        isPerformingProgrammaticEdit = false

        resetRestyleCache()
        restyleLivePreview()
        invalidateIntrinsicContentSizeIfNeeded()
        detectAndEmitInlineTrigger()
        scheduleCoalescedCaretScroll(animated: true)

        if immediateSave {
            onCheckboxToggled?(text ?? "")
        } else {
            onProgrammaticEdit?(text ?? "")
        }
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
            invalidateIntrinsicContentSizeIfNeeded()
        }
    }

    func invalidateIntrinsicContentSizeIfNeeded() {
        let width = bounds.width > 10 ? bounds.width : 330
        if abs(textContainer.size.width - width) > 0.5 {
            textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        }
        layoutManager.ensureLayout(for: textContainer)
        let newH = ceil(sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        if abs(newH - lastIntrinsicHeight) > 0.5 {
            lastIntrinsicHeight = newH
            invalidateIntrinsicContentSize()
        }
    }

    // MARK: - Live Inline Trigger Detection (`/`, `[[`, `#`)

    func clearInlineTrigger() {
        if lastEmittedTrigger != nil {
            lastEmittedTrigger = nil
            onTriggerChanged?(nil)
        }
    }

    func detectAndEmitInlineTrigger() {
        let detected = computeInlineTrigger()
        if detected != lastEmittedTrigger {
            lastEmittedTrigger = detected
            onTriggerChanged?(detected)
        }
    }

    private func computeInlineTrigger() -> LogseqInlineTrigger? {
        guard isFirstResponder, markedTextRange == nil, selectedRange.length == 0 else { return nil }
        let ns = (text ?? "") as NSString
        let cursor = selectedRange.location
        guard cursor >= 0, cursor <= ns.length else { return nil }

        let lineRange = ns.lineRange(for: NSRange(location: cursor, length: 0))
        let prefixLen = cursor - lineRange.location
        guard prefixLen > 0 else { return nil }
        let prefix = ns.substring(with: NSRange(location: lineRange.location, length: prefixLen))
        let nsPrefix = prefix as NSString

        // 1. [[Wikilink]] autocomplete
        let lastOpenWiki = nsPrefix.range(of: "[[", options: .backwards)
        if lastOpenWiki.location != NSNotFound {
            let afterOpen = nsPrefix.substring(from: NSMaxRange(lastOpenWiki))
            if !afterOpen.contains("]]") && !afterOpen.contains("\n") && afterOpen.count <= 60 {
                let startGlobal = lineRange.location + lastOpenWiki.location
                var replaceLen = cursor - startGlobal
                if cursor + 2 <= ns.length, ns.substring(with: NSRange(location: cursor, length: 2)) == "]]" {
                    replaceLen += 2
                }
                return .wikilink(query: afterOpen, replaceRange: NSRange(location: startGlobal, length: replaceLen))
            }
        }

        // 2. `/` Slash Command trigger (must be at line start or preceded by whitespace)
        let lastSlash = nsPrefix.range(of: "/", options: .backwards)
        if lastSlash.location != NSNotFound {
            let afterSlash = nsPrefix.substring(from: NSMaxRange(lastSlash))
            let validBoundary: Bool = {
                if lastSlash.location == 0 { return true }
                let prevChar = nsPrefix.character(at: lastSlash.location - 1)
                return prevChar == 32 || prevChar == 9
            }()
            if validBoundary
                && afterSlash.count <= 24
                && afterSlash.range(of: #"^[A-Za-z0-9_-]*$"#, options: .regularExpression) != nil {
                let startGlobal = lineRange.location + lastSlash.location
                return .slash(query: afterSlash, replaceRange: NSRange(location: startGlobal, length: cursor - startGlobal))
            }
        }

        // 3. `#` Tag autocomplete (ignore `# ` / `## ` Markdown headings at start of line)
        let lastHash = nsPrefix.range(of: "#", options: .backwards)
        if lastHash.location != NSNotFound {
            let afterHash = nsPrefix.substring(from: NSMaxRange(lastHash))
            let validBoundary: Bool = {
                if lastHash.location == 0 { return !afterHash.isEmpty && !afterHash.hasPrefix("#") }
                let prevChar = nsPrefix.character(at: lastHash.location - 1)
                return prevChar == 32 || prevChar == 9
            }()
            if validBoundary
                && afterHash.count <= 32
                && afterHash.range(of: #"^[A-Za-z0-9_/-]*$"#, options: .regularExpression) != nil {
                let startGlobal = lineRange.location + lastHash.location
                return .tag(query: afterHash, replaceRange: NSRange(location: startGlobal, length: cursor - startGlobal))
            }
        }

        return nil
    }

    // MARK: - Tap, Double-Tap & Long-Press Handling

    @objc private func handleBulletDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        let pt = gesture.location(in: self)
        if let lineIdx = hitBulletLineIndex(at: pt) {
            onZoomIntoBlock?(lineIdx)
        }
    }

    @objc private func handleCustomTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        let pt = gesture.location(in: self)

        switch hitAction(at: pt) {
        case .checkbox(let tokenRange, let isDone):
            toggleCheckbox(in: tokenRange, currentlyDone: isDone)
        case .taskKeyword(let range, let keyword):
            cycleTaskKeyword(in: range, current: keyword)
        case .priority(let range, let level):
            cyclePriorityBadge(in: range, current: level)
        case .wikilink(let target, _):
            onTapWikilink?(target)
        case .tag(let name, _):
            onTapTag?(name)
        case .externalURL(let url, _):
            onTapExternalURL?(url)
        case .foldableLine(let lineIndex, _):
            if foldedLines.contains(lineIndex) {
                foldedLines.remove(lineIndex)
            } else {
                foldedLines.insert(lineIndex)
            }
            onFoldedLinesChanged?(foldedLines)
            restyleLivePreview()
            invalidateIntrinsicContentSizeIfNeeded()
        case .none:
            break
        }
    }

    @objc private func handleCustomLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let pt = gesture.location(in: self)
        customTapRecognizer?.isEnabled = false
        customTapRecognizer?.isEnabled = true

        if let pos = closestPosition(to: pt) {
            let offset = offset(from: beginningOfDocument, to: pos)
            let clamped = max(0, min(offset, (text as NSString).length))
            becomeFirstResponder()
            selectedRange = NSRange(location: clamped, length: 0)
            restyleLivePreview()
            detectAndEmitInlineTrigger()
        } else {
            becomeFirstResponder()
        }
    }

    private func toggleCheckbox(in tokenRange: NSRange, currentlyDone: Bool) {
        let ns = (text ?? "") as NSString
        guard NSMaxRange(tokenRange) <= ns.length else { return }
        let token = ns.substring(with: tokenRange)
        let updated = currentlyDone
            ? token.replacingOccurrences(of: "[x]", with: "[ ]", options: .caseInsensitive)
            : token.replacingOccurrences(of: "[ ]", with: "[x]")
        let savedSel = selectedRange.location
        performInputSafeReplacement(in: tokenRange, with: updated, newCursorLocation: savedSel, immediateSave: true)
    }

    private func cycleTaskKeyword(in tokenRange: NSRange, current: String) {
        let ns = (text ?? "") as NSString
        guard NSMaxRange(tokenRange) <= ns.length else { return }
        let next: String
        switch current {
        case "TODO": next = "DOING"
        case "DOING": next = "DONE"
        case "DONE": next = "TODO"
        case "LATER": next = "NOW"
        case "NOW": next = "DONE"
        case "WAITING": next = "DOING"
        default: next = "TODO"
        }
        let savedSel = selectedRange.location
        performInputSafeReplacement(in: tokenRange, with: next, newCursorLocation: savedSel, immediateSave: true)
    }

    private func cyclePriorityBadge(in tokenRange: NSRange, current: String) {
        let ns = (text ?? "") as NSString
        guard NSMaxRange(tokenRange) <= ns.length else { return }
        let next: String
        switch current {
        case "A": next = "[#B]"
        case "B": next = "[#C]"
        default: next = "[#A]"
        }
        let savedSel = selectedRange.location
        performInputSafeReplacement(in: tokenRange, with: next, newCursorLocation: savedSel, immediateSave: true)
    }

    // MARK: - Token-Level Obsidian + Logseq Live Preview Styling

    private func cursorTouches(_ range: NSRange, isFocused: Bool) -> Bool {
        guard isFocused else { return false }
        let sel = selectedRange
        if sel.length == 0 {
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

    private func overlapsAny(_ range: NSRange, in ranges: [NSRange]) -> Bool {
        for r in ranges {
            if NSIntersectionRange(range, r).length > 0 { return true }
        }
        return false
    }

    // MARK: - Folding Helpers (Headings & Indented Children)

    static func indentLevel(_ line: String) -> Int {
        LogseqOutliner.indentLevel(line)
    }

    static func headingLevel(_ line: String) -> Int? {
        LogseqOutliner.headingLevel(line)
    }

    static func foldEndIndex(lines: [String], at idx: Int) -> Int? {
        let line = lines[idx]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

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
        var newThreadGuides: [BulletThreadGuide] = []
        var newLinks: [WikilinkHitRegion] = []
        var newTags: [TagHitRegion] = []
        var newExternalLinks: [ExternalLinkHitRegion] = []
        var newTaskKeywords: [TaskKeywordHitRegion] = []
        var newPriorities: [PriorityHitRegion] = []
        var newFoldables: [FoldableLineRegion] = []

        // Pass 1: Collect line ranges and text for folding & bullet-threading calculations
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
        var foldedParentIndices: Set<Int> = []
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
                    foldedParentIndices.insert(info.index)
                    hiddenUntilIdx = max(hiddenUntilIdx, foldEnd)
                    if info.contentRange.length > 0 {
                        newGlyphs.append(DrawnGlyph(tokenRange: info.contentRange, kind: .foldArrow))
                    }
                }
            }
        }

        // Compute active cursor line index for Logseq active bullet-threading highlight
        var activeLineIndex: Int? = nil
        if effectivelyFocused {
            for info in lineInfos {
                if currentSel.location >= info.lineRange.location && currentSel.location <= NSMaxRange(info.lineRange) {
                    activeLineIndex = info.index
                    break
                }
            }
        }
        var activeThreadLevelsByLine: [Int: Int] = [:]
        if let activeIdx = activeLineIndex, lineInfos.indices.contains(activeIdx) {
            let activeIndent = Self.indentLevel(lineInfos[activeIdx].text)
            if activeIndent >= 2 {
                let activeParentLevel = (activeIndent / 2) - 1
                activeThreadLevelsByLine[activeIdx] = activeParentLevel
                var k = activeIdx - 1
                while k >= 0 {
                    let kIndent = Self.indentLevel(lineInfos[k].text)
                    if kIndent < activeIndent { break }
                    activeThreadLevelsByLine[k] = activeParentLevel
                    k -= 1
                }
            }
        }

        textStorage.beginEditing()

        // Reset ONLY our presentation attributes — preserves UIKit's internal IME/autocorrect/spelling attributes!
        if fullRange.length > 0 {
            for key in Self.managedAttributeKeys {
                textStorage.removeAttribute(key, range: fullRange)
            }
            textStorage.addAttributes([
                .font: Self.baseFont,
                .foregroundColor: Self.textColor,
                .paragraphStyle: Self.defaultBodyPara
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
                    .paragraphStyle: Self.collapsedPara
                ], range: lineRange)
                continue
            }

            let nsLine = lineText as NSString
            let localFull = NSRange(location: 0, length: nsLine.length)

            // Normalize leading indentation width (exact 18pt per 2 spaces -> child bullet dots align under parent text!)
            let indentSpaces = Self.indentLevel(lineText)
            var leadingWsCharCount = 0
            for ch in lineText {
                if ch == " " || ch == "\t" { leadingWsCharCount += 1 } else { break }
            }
            let visualIndentWidth = CGFloat(indentSpaces) * Self.singleIndentSpaceWidth
            if leadingWsCharCount > 0 {
                let indentRange = NSRange(location: contentRange.location, length: leadingWsCharCount)
                textStorage.addAttribute(.font, value: Self.indentSpaceFont, range: indentRange)
            }

            if indentSpaces >= 2 && contentRange.length > 0 {
                newThreadGuides.append(BulletThreadGuide(
                    lineContentRange: contentRange,
                    indentLevels: indentSpaces / 2,
                    activeLevel: activeThreadLevelsByLine[info.index]
                ))
            }

            var isCompletedTask = false
            var isHeadingLine = false
            var protectedRanges: [NSRange] = []

            // 0. Horizontal Rule (`---`, `***`, `___`)
            if Self.hrRegex.firstMatch(in: lineText, range: localFull) != nil {
                if cursorTouchesInclusive(contentRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: contentRange)
                } else {
                    textStorage.addAttributes([
                        .font: Self.hiddenFont,
                        .foregroundColor: UIColor.clear
                    ], range: contentRange)
                    newGlyphs.append(DrawnGlyph(tokenRange: contentRange, kind: .horizontalRule))
                }
                continue
            }

            // 1. Headings (# / ## / ###)
            if let hm = Self.headingRegex.firstMatch(in: lineText, range: localFull) {
                isHeadingLine = true
                let hashesRange = NSRange(location: contentRange.location + hm.range(at: 1).location, length: hm.range(at: 1).length)
                let prefixRange = NSRange(location: contentRange.location + hm.range(at: 1).location, length: hm.range(at: 1).length + hm.range(at: 2).length)
                let level = hashesRange.length
                let hFont: UIFont = (level == 1) ? Self.h1Font : (level == 2 ? Self.h2Font : Self.h3Font)
                let hPara: NSParagraphStyle = (level == 1) ? Self.h1Para : (level == 2 ? Self.h2Para : Self.h3Para)
                textStorage.addAttributes([
                    .font: hFont,
                    .foregroundColor: Self.headingColor,
                    .paragraphStyle: hPara
                ], range: lineRange)

                if cursorTouches(prefixRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: prefixRange)
                } else {
                    textStorage.addAttributes([
                        .font: Self.hiddenFont,
                        .foregroundColor: UIColor.clear
                    ], range: prefixRange)
                }
            }
            // 2. Task Checkbox (- [ ] / - [x]) — exact fixed 26pt column + matching hanging indent for wrapped lines
            else if let tm = Self.taskRegex.firstMatch(in: lineText, range: localFull) {
                let tokenLocal = tm.range(at: 2)
                let checkLocal = tm.range(at: 3)
                let bodyLocal = tm.range(at: 4)
                let tokenRange = NSRange(location: contentRange.location + tokenLocal.location, length: tokenLocal.length)
                let bodyRange = NSRange(location: contentRange.location + bodyLocal.location, length: bodyLocal.length)
                let checkChar = nsLine.substring(with: checkLocal).lowercased()
                isCompletedTask = (checkChar == "x")

                // Hanging indent aligns wrapped lines directly under the task text, never overlapping checkbox or threading lines
                textStorage.addAttribute(
                    .paragraphStyle,
                    value: Self.makeBodyParagraphStyle(headIndent: visualIndentWidth + Self.listColumnWidth),
                    range: lineRange
                )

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
                    textStorage.addAttributes([
                        .foregroundColor: UIColor.clear,
                        .font: Self.listTokenFont
                    ], range: tokenRange)
                    // If token is `- [ ]` (5 chars, no trailing space yet), pad char 0 kern so column width stays identical to 6-char `- [ ] `
                    if tokenRange.length < 6 && tokenRange.length >= 2 {
                        let deficit = Self.listColumnWidth - (CGFloat(tokenRange.length) * Self.singleListGlyphWidth)
                        if deficit > 0.1 {
                            textStorage.addAttribute(.kern, value: deficit, range: NSRange(location: tokenRange.location, length: 1))
                        }
                    }
                    newGlyphs.append(DrawnGlyph(tokenRange: tokenRange, kind: .checkbox(isDone: isCompletedTask)))
                }
            }
            // 3. Bullet (- / *) — zero-jump fixed 26pt column (extra kern applied ONLY to char 0, NEVER trailing space!) + hanging indent
            else if let bm = Self.bulletRegex.firstMatch(in: lineText, range: localFull) {
                let tokenLocal = bm.range(at: 2)
                let tokenRange = NSRange(location: contentRange.location + tokenLocal.location, length: tokenLocal.length)

                textStorage.addAttribute(
                    .paragraphStyle,
                    value: Self.makeBodyParagraphStyle(headIndent: visualIndentWidth + Self.listColumnWidth),
                    range: lineRange
                )

                if cursorTouches(tokenRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: tokenRange)
                } else {
                    textStorage.addAttributes([
                        .foregroundColor: UIColor.clear,
                        .font: Self.listTokenFont
                    ], range: tokenRange)
                    // Apply spacing kern ONLY on char 0 (`-`) so CoreText ALWAYS honors it even on an empty `- ` line (ZERO horizontal jump!)
                    if tokenRange.length >= 2 {
                        let neededKern = max(0, Self.listColumnWidth - (CGFloat(tokenRange.length) * Self.singleListGlyphWidth))
                        textStorage.addAttribute(.kern, value: neededKern, range: NSRange(location: tokenRange.location, length: 1))
                    }
                    newGlyphs.append(DrawnGlyph(
                        tokenRange: tokenRange,
                        kind: .bullet(isFolded: foldedParentIndices.contains(info.index), lineIndex: info.index)
                    ))
                }
            }
            // 4. Quote (> )
            else if let qm = Self.quoteRegex.firstMatch(in: lineText, range: localFull) {
                let tokenLocal = qm.range(at: 2)
                let tokenRange = NSRange(location: contentRange.location + tokenLocal.location, length: tokenLocal.length)
                textStorage.addAttributes([
                    .font: Self.italicFont,
                    .foregroundColor: Self.subColor,
                    .paragraphStyle: Self.makeBodyParagraphStyle(headIndent: visualIndentWidth + 14.0)
                ], range: lineRange)
                if cursorTouches(tokenRange, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.accentColor, range: tokenRange)
                } else {
                    textStorage.addAttributes([
                        .foregroundColor: UIColor.clear,
                        .font: UIFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
                    ], range: tokenRange)
                    newGlyphs.append(DrawnGlyph(tokenRange: tokenRange, kind: .quoteBar))
                }
            } else if visualIndentWidth > 0 {
                // Indented plain paragraph keeps clean hanging alignment
                textStorage.addAttribute(
                    .paragraphStyle,
                    value: Self.makeBodyParagraphStyle(headIndent: visualIndentWidth),
                    range: lineRange
                )
            }

            // 4b. Logseq Task Workflow Keywords (TODO / DOING / LATER / NOW / WAITING / DONE)
            if !isHeadingLine, let km = Self.logseqKeywordRegex.firstMatch(in: lineText, range: localFull) {
                let kwLocal = km.range(at: 2)
                let bodyLocal = km.range(at: 4)
                let kwRange = NSRange(location: contentRange.location + kwLocal.location, length: kwLocal.length)
                let bodyRange = NSRange(location: contentRange.location + bodyLocal.location, length: bodyLocal.length)
                let keyword = nsLine.substring(with: kwLocal)

                if keyword == "DONE" {
                    isCompletedTask = true
                    if bodyRange.length > 0 {
                        textStorage.addAttributes([
                            .foregroundColor: Self.subColor,
                            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                            .strikethroughColor: Self.subColor
                        ], range: bodyRange)
                    }
                }

                let kwColor: UIColor
                switch keyword {
                case "DOING", "NOW": kwColor = Self.accentBright
                case "TODO", "LATER": kwColor = Self.accentColor
                default: kwColor = Self.subColor
                }

                textStorage.addAttributes([
                    .font: Self.taskBadgeFont,
                    .foregroundColor: kwColor
                ], range: kwRange)
                protectedRanges.append(kwLocal)

                if !cursorTouchesInclusive(kwRange, isFocused: effectivelyFocused) {
                    newGlyphs.append(DrawnGlyph(tokenRange: kwRange, kind: .taskBadge(keyword: keyword)))
                    newTaskKeywords.append(TaskKeywordHitRegion(range: kwRange, keyword: keyword))
                }
            }

            // 4c. Logseq Priority Markers (`[#A]`, `[#B]`, `[#C]`)
            for pm in Self.priorityRegex.matches(in: lineText, range: localFull) {
                let fullLocal = pm.range(at: 0)
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
                let openR = NSRange(location: contentRange.location + pm.range(at: 1).location, length: pm.range(at: 1).length)
                let letterR = NSRange(location: contentRange.location + pm.range(at: 2).location, length: pm.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + pm.range(at: 3).location, length: pm.range(at: 3).length)
                let level = nsLine.substring(with: pm.range(at: 2))

                let pColor: UIColor = (level == "A") ? Self.urgentColor : (level == "B" ? Self.accentColor : Self.subColor)
                textStorage.addAttributes([
                    .font: Self.priorityBadgeFont,
                    .foregroundColor: pColor
                ], range: letterR)
                protectedRanges.append(fullLocal)

                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.badgeBracketFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.badgeBracketFont, .foregroundColor: UIColor.clear], range: closeR)
                    newGlyphs.append(DrawnGlyph(tokenRange: fullTok, kind: .priorityBadge(level: level)))
                    newPriorities.append(PriorityHitRegion(range: fullTok, level: level))
                }
            }

            // 5. Inline Code (`code`) — protect inner content from other inline syntax rules
            for m in Self.inlineCodeRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                protectedRanges.append(fullLocal)
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                textStorage.addAttributes([
                    .font: Self.inlineCodeFont,
                    .foregroundColor: Self.headingColor
                ], range: innerR)
                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.badgeBracketFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.badgeBracketFont, .foregroundColor: UIColor.clear], range: closeR)
                    newGlyphs.append(DrawnGlyph(tokenRange: innerR, kind: .inlineCodePill))
                }
            }

            // 6. External Markdown Links (`[label](https://...)`) — protect URL from #tag/italic/time matching
            for m in Self.externalLinkRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                protectedRanges.append(fullLocal)
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let labelR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let midR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                let urlR = NSRange(location: contentRange.location + m.range(at: 4).location, length: m.range(at: 4).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 5).location, length: m.range(at: 5).length)
                let urlStr = nsLine.substring(with: m.range(at: 4))

                textStorage.addAttributes([
                    .foregroundColor: Self.accentColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: Self.accentColor.withAlphaComponent(0.45)
                ], range: labelR)

                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: midR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: urlR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    let hiddenAttrs: [NSAttributedString.Key: Any] = [.font: Self.hiddenFont, .foregroundColor: UIColor.clear]
                    textStorage.addAttributes(hiddenAttrs, range: openR)
                    textStorage.addAttributes(hiddenAttrs, range: midR)
                    textStorage.addAttributes(hiddenAttrs, range: urlR)
                    textStorage.addAttributes(hiddenAttrs, range: closeR)
                    if let parsedURL = URL(string: urlStr) {
                        newExternalLinks.append(ExternalLinkHitRegion(range: labelR, url: parsedURL))
                    }
                }
            }

            // 7. Inline [[Wikilinks]] — protect inner title from #tag / bold / italic matching
            for m in Self.wikilinkRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                protectedRanges.append(fullLocal)
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                let rawInner = nsLine.substring(with: m.range(at: 2))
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

            // 8. Inline Time Tokens (09:00-10:30 or 26-12-2026 09:00-10:30)
            for m in Self.timeTokenRegex.matches(in: lineText, range: localFull) {
                if overlapsAny(m.range, in: protectedRanges) { continue }
                let r = NSRange(location: contentRange.location + m.range.location, length: m.range.length)
                textStorage.addAttributes([
                    .font: Self.monoTimeFont,
                    .foregroundColor: isCompletedTask ? Self.subColor : Self.accentColor
                ], range: r)
            }

            // 9. Inline Bold (**text**)
            for m in Self.boldRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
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

            // 10. Inline Italic (*text*)
            for m in Self.italicRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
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

            // 11. Inline Strikethrough (~~text~~)
            for m in Self.strikeRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                textStorage.addAttributes([
                    .foregroundColor: Self.subColor,
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    .strikethroughColor: Self.subColor
                ], range: innerR)
                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: closeR)
                }
            }

            // 12. Inline Highlight (==text==)
            for m in Self.highlightRegex.matches(in: lineText, range: localFull) {
                let fullLocal = m.range(at: 0)
                if overlapsAny(fullLocal, in: protectedRanges) { continue }
                let fullTok = NSRange(location: contentRange.location + fullLocal.location, length: fullLocal.length)
                let openR = NSRange(location: contentRange.location + m.range(at: 1).location, length: m.range(at: 1).length)
                let innerR = NSRange(location: contentRange.location + m.range(at: 2).location, length: m.range(at: 2).length)
                let closeR = NSRange(location: contentRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                textStorage.addAttributes([
                    .foregroundColor: UIColor(red: 1.0, green: 240/255, blue: 196/255, alpha: 1.0),
                    .backgroundColor: Self.accentColor.withAlphaComponent(0.22)
                ], range: innerR)
                if cursorTouchesInclusive(fullTok, isFocused: effectivelyFocused) {
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: openR)
                    textStorage.addAttribute(.foregroundColor, value: Self.subColor, range: closeR)
                } else {
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: openR)
                    textStorage.addAttributes([.font: Self.hiddenFont, .foregroundColor: UIColor.clear], range: closeR)
                }
            }

            // 13. Clickable Inline `#tags` (skipping code, URLs, wikilinks, priorities)
            for m in Self.inlineTagRegex.matches(in: lineText, range: localFull) {
                let tagLocal = m.range(at: 1)
                if overlapsAny(tagLocal, in: protectedRanges) { continue }
                let fullTagRange = NSRange(location: contentRange.location + tagLocal.location, length: tagLocal.length)
                let tagName = nsLine.substring(with: m.range(at: 2))
                textStorage.addAttributes([
                    .foregroundColor: Self.accentColor.withAlphaComponent(0.92),
                    .backgroundColor: Self.accentColor.withAlphaComponent(0.10)
                ], range: fullTagRange)
                if !cursorTouchesInclusive(fullTagRange, isFocused: effectivelyFocused) {
                    newTags.append(TagHitRegion(range: fullTagRange, tag: tagName))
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
            .paragraphStyle: Self.defaultBodyPara
        ]
        drawnGlyphs = newGlyphs
        threadGuides = newThreadGuides
        wikilinkRegions = newLinks
        tagRegions = newTags
        externalLinkRegions = newExternalLinks
        taskKeywordRegions = newTaskKeywords
        priorityRegions = newPriorities
        foldableRegions = newFoldables
        setNeedsDisplay()
    }

    // MARK: - CoreGraphics Vector Rendering (Bullet Threading, Checkboxes, Halo Bullets, Badges, HR & Fold Arrows)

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

    /// Coalesced typewriter scrolling — prevents competing scroll animations on rapid typing and only scrolls when line Y moves or exits comfort zone.
    func scheduleCoalescedCaretScroll(animated: Bool) {
        guard !caretScrollScheduled else { return }
        caretScrollScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.caretScrollScheduled = false
            self.scrollCaretToCenterIfNeeded(animated: animated, force: false)
        }
    }

    func scrollCaretToCenterIfNeeded(animated: Bool, force: Bool = false) {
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

                // Skip horizontal typing on the exact same line when caret is already comfortably visible
                let lineChanged = abs(caret.origin.y - lastScrolledCaretLineY) > 2.0
                let caretRelY = caretInScroll.midY - sv.contentOffset.y
                let outsideComfortZone = caretRelY > visibleH * 0.56 || caretRelY < 24
                if !force && !lineChanged && !outsideComfortZone {
                    return
                }
                lastScrolledCaretLineY = caret.origin.y

                let targetMidY = visibleH * 0.5
                let desiredOffsetY = caretInScroll.midY - targetMidY
                let minY = -sv.adjustedContentInset.top
                let maxY = max(minY, sv.contentSize.height + sv.adjustedContentInset.bottom - visibleH)
                let clampedY = max(minY, min(maxY, desiredOffsetY))
                if abs(sv.contentOffset.y - clampedY) > 8 {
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

    private func lineCenterY(at charLocation: Int, fallback: CGFloat) -> CGFloat {
        let nsLen = (text as NSString).length
        guard charLocation >= 0, charLocation < nsLen else { return fallback }
        let gIdx = layoutManager.glyphIndexForCharacter(at: charLocation)
        guard gIdx < layoutManager.numberOfGlyphs else { return fallback }
        let frag = layoutManager.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
        return textContainerInset.top + frag.minY + (Self.fixedBodyLineHeight * 0.5)
    }

    override func draw(_ rect: CGRect) {
        // 1. Draw behind-text bullet threading guides, inline code pills, task badges & priority badges
        if let ctx = UIGraphicsGetCurrentContext() {
            let nsLen = (text as NSString).length

            // Logseq Bullet Threading Guides (exact 18pt per indent level, centered under ancestor bullet dots at +8pt)
            for guide in threadGuides {
                guard guide.lineContentRange.location < nsLen, guide.lineContentRange.length > 0 else { continue }
                let startG = layoutManager.glyphIndexForCharacter(at: guide.lineContentRange.location)
                let endCharIdx = min(nsLen - 1, NSMaxRange(guide.lineContentRange) - 1)
                let endG = layoutManager.glyphIndexForCharacter(at: endCharIdx)
                guard startG < layoutManager.numberOfGlyphs, endG < layoutManager.numberOfGlyphs else { continue }
                let topFrag = layoutManager.lineFragmentRect(forGlyphAt: startG, effectiveRange: nil)
                let botFrag = layoutManager.lineFragmentRect(forGlyphAt: endG, effectiveRange: nil)
                let yTop = textContainerInset.top + topFrag.minY - 2.5
                let yBot = textContainerInset.top + botFrag.minY + Self.fixedBodyLineHeight + 5.0

                for level in 0..<guide.indentLevels {
                    let x = textContainerInset.left + CGFloat(level) * Self.twoSpaceIndentWidth + 8.0
                    let isActive = (guide.activeLevel == level)
                    ctx.setStrokeColor(
                        isActive
                            ? Self.accentColor.withAlphaComponent(0.32).cgColor
                            : UIColor.white.withAlphaComponent(0.08).cgColor
                    )
                    ctx.setLineWidth(isActive ? 1.2 : 1.0)
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: x, y: yTop))
                    ctx.addLine(to: CGPoint(x: x, y: yBot))
                    ctx.strokePath()
                }
            }

            // Crisp vertically-centered pills behind inline code, task keywords & priority markers
            for glyph in drawnGlyphs {
                switch glyph.kind {
                case .inlineCodePill:
                    let r = visualRect(for: glyph.tokenRange)
                    guard !r.isEmpty else { continue }
                    let cy = lineCenterY(at: glyph.tokenRange.location, fallback: r.midY)
                    let pillRect = CGRect(x: r.minX - 3.0, y: cy - 8.5, width: r.width + 6.0, height: 17.5)
                    let path = UIBezierPath(roundedRect: pillRect, cornerRadius: 5)
                    UIColor.white.withAlphaComponent(0.08).setFill()
                    path.fill()

                case .taskBadge(let keyword):
                    let r = visualRect(for: glyph.tokenRange)
                    guard !r.isEmpty else { continue }
                    let cy = lineCenterY(at: glyph.tokenRange.location, fallback: r.midY) + 0.5
                    let pillRect = CGRect(x: r.minX - 3.5, y: cy - 7.75, width: r.width + 7.0, height: 15.5)
                    let path = UIBezierPath(roundedRect: pillRect, cornerRadius: 4.5)
                    switch keyword {
                    case "DOING", "NOW":
                        Self.accentColor.withAlphaComponent(0.22).setFill()
                        Self.accentColor.withAlphaComponent(0.65).setStroke()
                    case "TODO", "LATER":
                        Self.accentColor.withAlphaComponent(0.11).setFill()
                        Self.accentColor.withAlphaComponent(0.38).setStroke()
                    default:
                        UIColor.white.withAlphaComponent(0.05).setFill()
                        UIColor.white.withAlphaComponent(0.14).setStroke()
                    }
                    path.lineWidth = 0.8
                    path.fill()
                    path.stroke()

                case .priorityBadge(let level):
                    let r = visualRect(for: glyph.tokenRange)
                    guard !r.isEmpty else { continue }
                    let cy = lineCenterY(at: glyph.tokenRange.location, fallback: r.midY) + 0.5
                    let pillRect = CGRect(x: r.minX - 1.5, y: cy - 7.75, width: r.width + 3.0, height: 15.5)
                    let path = UIBezierPath(roundedRect: pillRect, cornerRadius: 4.5)
                    let baseColor: UIColor = (level == "A") ? Self.urgentColor : (level == "B" ? Self.accentColor : Self.subColor)
                    baseColor.withAlphaComponent(0.14).setFill()
                    baseColor.withAlphaComponent(0.45).setStroke()
                    path.lineWidth = 0.8
                    path.fill()
                    path.stroke()

                default:
                    break
                }
            }
        }

        // 2. Render text
        super.draw(rect)

        // 3. Draw foreground vector glyphs (checkboxes, halo bullets, quote bars, HR lines, fold chevrons)
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        for glyph in drawnGlyphs {
            switch glyph.kind {
            case .inlineCodePill, .taskBadge, .priorityBadge:
                continue

            case .foldArrow:
                let endR = endCharRect(for: glyph.tokenRange)
                guard !endR.isEmpty else { continue }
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

            case .horizontalRule:
                let lineY = lineCenterY(at: glyph.tokenRange.location, fallback: rect.midY)
                ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
                ctx.setLineWidth(1.0)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: textContainerInset.left, y: lineY))
                ctx.addLine(to: CGPoint(x: bounds.width - textContainerInset.right, y: lineY))
                ctx.strokePath()
                continue

            case .checkbox, .bullet, .quoteBar:
                break
            }

            let r = visualRect(for: glyph.tokenRange)
            guard !r.isEmpty else { continue }
            let centerY = lineCenterY(at: glyph.tokenRange.location, fallback: r.midY)

            switch glyph.kind {
            case .checkbox(let isDone):
                let circleRect = CGRect(x: r.minX, y: centerY - 8, width: 16, height: 16)
                if isDone {
                    ctx.setFillColor(Self.accentColor.cgColor)
                    ctx.fillEllipse(in: circleRect)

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

            case .bullet(let isFolded, _):
                let cx = r.minX + 8
                if isFolded {
                    let haloRect = CGRect(x: cx - 5.5, y: centerY - 5.5, width: 11, height: 11)
                    ctx.setFillColor(Self.accentColor.withAlphaComponent(0.20).cgColor)
                    ctx.fillEllipse(in: haloRect)
                    ctx.setStrokeColor(Self.accentColor.withAlphaComponent(0.55).cgColor)
                    ctx.setLineWidth(0.9)
                    ctx.strokeEllipse(in: haloRect.insetBy(dx: 0.45, dy: 0.45))
                }
                let dotRect = CGRect(x: cx - 2.25, y: centerY - 2.25, width: 4.5, height: 4.5)
                ctx.setFillColor((isFolded ? Self.accentColor : Self.subColor.withAlphaComponent(0.85)).cgColor)
                ctx.fillEllipse(in: dotRect)

            case .quoteBar:
                let barRect = CGRect(x: r.minX + 1, y: centerY - 7.5, width: 1.8, height: 15.0)
                ctx.setFillColor(Self.accentColor.cgColor)
                ctx.fill(barRect)

            default:
                break
            }
        }
    }
}
