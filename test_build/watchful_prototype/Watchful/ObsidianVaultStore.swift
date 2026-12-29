import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - DD-MM-YYYY Date Helper (Obsidian & ManageMe Standard)

enum ObsidianDateHelper {
    static let dmyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd-MM-yyyy"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func formatDMY(_ date: Date) -> String {
        dmyFormatter.string(from: date)
    }

    static func dateKey(for date: Date) -> Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    /// Parses `DD-MM-YYYY` (primary) or `YYYY-MM-DD` (fallback for existing Obsidian files) into comparable `YYYYMMDD` int.
    static func parseDateKey(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: "-")
        guard parts.count == 3,
              let p0 = Int(parts[0]),
              let p1 = Int(parts[1]),
              let p2 = Int(parts[2]) else {
            return nil
        }
        // DD-MM-YYYY
        if p2 >= 1900 && (1...12).contains(p1) && (1...31).contains(p0) {
            return p2 * 10000 + p1 * 100 + p0
        }
        // YYYY-MM-DD fallback
        if p0 >= 1900 && (1...12).contains(p1) && (1...31).contains(p2) {
            return p0 * 10000 + p1 * 100 + p2
        }
        return nil
    }

    static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let d = dmyFormatter.date(from: s) { return d }
        if let d = isoFormatter.date(from: s) { return d }
        return nil
    }

    /// Formats any stored `YYYY-MM-DD` or `DD-MM-YYYY` date string for display as `DD-MM-YYYY` without modifying files on disk.
    static func displayDMY(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        if let d = parseDate(s) {
            return dmyFormatter.string(from: d)
        }
        return s
    }

    /// Converts a user-typed `DD-MM-YYYY` (or `YYYY-MM-DD`) date into Obsidian-standard `YYYY-MM-DD` for YAML storage so Obsidian Desktop/Mobile Bases keep recognizing it as a Date.
    static func toISOForYAML(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        if let d = parseDate(s) {
            return isoFormatter.string(from: d)
        }
        return s
    }

    static func isDailyNoteTitle(_ title: String) -> Bool {
        parseDateKey(title) != nil
    }
}

// MARK: - YAML Frontmatter Models (Obsidian Compatible)

enum ObsidianPropertyType: String, Hashable {
    case aliases
    case tags
    case list
    case date
    case text

    static func infer(key: String, isList: Bool = false, obsidianTypeHint: String? = nil) -> ObsidianPropertyType {
        let lower = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "aliases" { return .aliases }
        if lower == "tags" || lower == "tag" { return .tags }
        if lower == "cssclasses" { return .list }
        if let hint = obsidianTypeHint?.lowercased() {
            if hint == "date" || hint == "datetime" { return .date }
            if hint == "multitext" || hint == "aliases" { return .list }
            if hint == "tags" { return .tags }
        }
        if isList { return .list }
        if lower.contains("start") || lower.contains("end") || lower.contains("done") ||
            lower.contains("date") || lower.contains("created") || lower.contains("updated") {
            return .date
        }
        return .text
    }
}

struct IndexedVaultProperty: Identifiable, Hashable {
    var id: String { key.lowercased() }
    let key: String
    let type: ObsidianPropertyType
}

struct ObsidianYAMLProperty: Identifiable, Hashable {
    let id: UUID
    var key: String
    var value: String
    var isList: Bool
    var listItems: [String]

    init(
        id: UUID = UUID(),
        key: String,
        value: String = "",
        isList: Bool = false,
        listItems: [String] = []
    ) {
        self.id = id
        self.key = key
        self.value = value
        self.isList = isList
        self.listItems = listItems
    }
}

struct ObsidianNoteDocument: Equatable {
    var fileName: String
    var relativePath: String
    var properties: [ObsidianYAMLProperty]
    var body: String

    var displayTitle: String {
        (fileName as NSString).deletingPathExtension
    }

    func propertyValue(matching keys: [String]) -> String {
        let lowered = Set(keys.map { $0.lowercased() })
        guard let prop = properties.first(where: { lowered.contains($0.key.trimmingCharacters(in: .whitespaces).lowercased()) }) else {
            return ""
        }
        return prop.isList ? prop.listItems.joined(separator: ", ") : prop.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses a Markdown string with optional Obsidian `--- ... ---` YAML frontmatter.
    static func parse(fileName: String, relativePath: String, raw: String) -> ObsidianNoteDocument {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else {
            return ObsidianNoteDocument(
                fileName: fileName,
                relativePath: relativePath,
                properties: [],
                body: normalized
            )
        }

        var closingIndex: Int? = nil
        for i in 1..<lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                closingIndex = i
                break
            }
        }

        guard let endIdx = closingIndex else {
            return ObsidianNoteDocument(
                fileName: fileName,
                relativePath: relativePath,
                properties: [],
                body: normalized
            )
        }

        let yamlLines = Array(lines[1..<endIdx])
        let bodyLines = (endIdx + 1 < lines.count) ? Array(lines[(endIdx + 1)...]) : []
        var bodyText = bodyLines.joined(separator: "\n")
        if bodyText.hasPrefix("\n") {
            bodyText.removeFirst()
        }

        var props: [ObsidianYAMLProperty] = []
        var i = 0
        while i < yamlLines.count {
            let line = yamlLines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                i += 1
                continue
            }

            if let colonIdx = line.firstIndex(of: ":") {
                let rawKey = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                let rawVal = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
                let lowerKey = rawKey.lowercased()
                let isBuiltInList = (lowerKey == "tags" || lowerKey == "aliases" || lowerKey == "cssclasses")

                if rawVal.isEmpty {
                    var items: [String] = []
                    var j = i + 1
                    while j < yamlLines.count {
                        let sub = yamlLines[j].trimmingCharacters(in: .whitespaces)
                        if sub.hasPrefix("- ") {
                            let itemVal = String(sub.dropFirst(2))
                                .trimmingCharacters(in: .whitespaces)
                                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                            items.append(itemVal)
                            j += 1
                        } else if sub.isEmpty {
                            j += 1
                        } else {
                            break
                        }
                    }
                    if !items.isEmpty || isBuiltInList {
                        props.append(ObsidianYAMLProperty(key: rawKey, isList: true, listItems: items))
                        i = max(i + 1, j)
                        continue
                    } else {
                        props.append(ObsidianYAMLProperty(key: rawKey, value: ""))
                    }
                } else if rawVal.hasPrefix("[") && rawVal.hasSuffix("]") {
                    let inner = String(rawVal.dropFirst().dropLast())
                    let items = inner
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
                        .filter { !$0.isEmpty }
                    props.append(ObsidianYAMLProperty(key: rawKey, isList: true, listItems: items))
                } else {
                    let cleaned = rawVal.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    if isBuiltInList {
                        let items = cleaned.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        props.append(ObsidianYAMLProperty(key: rawKey, isList: true, listItems: items))
                    } else {
                        props.append(ObsidianYAMLProperty(key: rawKey, value: cleaned))
                    }
                }
            }
            i += 1
        }

        return ObsidianNoteDocument(
            fileName: fileName,
            relativePath: relativePath,
            properties: props,
            body: bodyText
        )
    }

    /// Serializes back to clean Obsidian-compatible Markdown + YAML frontmatter.
    func serialize() -> String {
        var out = ""
        if !properties.isEmpty {
            out += "---\n"
            for prop in properties {
                let key = prop.key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { continue }
                if prop.isList {
                    let validItems = prop.listItems.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    if validItems.isEmpty {
                        out += "\(key):\n"
                    } else {
                        out += "\(key):\n"
                        for item in validItems {
                            let formatted = Self.yamlSafeScalar(item)
                            out += "  - \(formatted)\n"
                        }
                    }
                } else {
                    let rawVal = ObsidianPropertyType.infer(key: key, isList: false) == .date
                        ? ObsidianDateHelper.toISOForYAML(prop.value)
                        : prop.value
                    let formatted = Self.yamlSafeScalar(rawVal)
                    out += "\(key): \(formatted)\n"
                }
            }
            out += "---\n\n"
        }
        out += body
        return out
    }

    /// Quotes YAML scalars containing Obsidian wikilinks (`[[...]]`) so Obsidian parses them cleanly.
    private static func yamlSafeScalar(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") { return trimmed }
        if trimmed.contains("[[") || trimmed.contains("]]") {
            let escaped = trimmed.replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return trimmed
    }
}

// MARK: - Day Planner Block Model (3-Source Aggregation + Overlap Columns)

struct DayPlannerBlock: Identifiable, Hashable {
    let id: String
    let sourceRelativePath: String
    let sourceTitle: String
    let isExternal: Bool
    let lineIndex: Int
    let startMinutes: Int
    let endMinutes: Int
    let title: String
    let isCompleted: Bool
    let isCheckbox: Bool
    var colIndex: Int = 0
    var colCount: Int = 1

    /// Compact `HH:MM-HH:MM` format with no spaces around `-`.
    var formattedTimeRange: String {
        let s = Self.formatMinutes(startMinutes)
        if endMinutes > startMinutes {
            return "\(s)-\(Self.formatMinutes(endMinutes))"
        }
        return s
    }

    static func formatMinutes(_ total: Int) -> String {
        let clamped = max(0, min(1440, total))
        if clamped == 1440 { return "00:00" }
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    private static let scheduleLineRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^\s*(?:[-*]\s+)?(?:\[[ xX]\]\s+)?(?:\d{1,2}-\d{1,2}-\d{4}\s+)?\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?(?:\s+.*)?$"#
    )
    private static let linePrefixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^\s*(?:[-*]\s+)?(?:\[([ xX])\]\s+)?(.*)$"#
    )
    private static let datedTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|\s)(\d{1,2}-\d{1,2}-\d{4})\s+(\d{1,2}):(\d{2})(?:\s*[-–]\s*(\d{1,2}):(\d{2}))?(?=\s|$)"#
    )
    private static let undatedTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|\s)(\d{1,2}):(\d{2})(?:\s*[-–]\s*(\d{1,2}):(\d{2}))?(?=\s|$)"#
    )
    static let blockTimeReplaceRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(.*?(?:^|\s))(\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?)((?:\s|$).*)$"#
    )

    static func isScheduleTimestampLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return false }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        if let dr = datedTokenRegex, dr.firstMatch(in: line, range: range) != nil { return true }
        if let ur = undatedTokenRegex, ur.firstMatch(in: line, range: range) != nil { return true }
        return false
    }

    /// Parses both date-prefixed (`DD-MM-YYYY HH:MM-HH:MM`) and undated (`HH:MM-HH:MM`) timestamps whether placed before OR after the task text.
    static func parseBlocks(
        from body: String,
        sourceRelativePath: String,
        sourceTitle: String,
        targetDateKey: Int,
        allowUndated: Bool,
        isExternal: Bool
    ) -> [DayPlannerBlock] {
        let lines = body.components(separatedBy: "\n")
        var blocks: [DayPlannerBlock] = []

        guard let prefixRegex = linePrefixRegex,
              let datedRegex = datedTokenRegex,
              let undatedRegex = undatedTokenRegex else {
            return []
        }

        func group(_ match: NSTextCheckingResult, _ n: Int, in str: String) -> String? {
            let r = match.range(at: n)
            guard r.location != NSNotFound, let swiftRange = Range(r, in: str) else { return nil }
            return String(str[swiftRange])
        }

        func stripRange(_ nsRange: NSRange, from str: String) -> String {
            guard let r = Range(nsRange, in: str) else { return str.trimmingCharacters(in: .whitespaces) }
            var copy = str
            copy.replaceSubrange(r, with: " ")
            return copy
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }

        for (idx, line) in lines.enumerated() {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            guard !trimmedLine.isEmpty, !trimmedLine.hasPrefix("#") else { continue }

            let fullLineRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let pm = prefixRegex.firstMatch(in: line, range: fullLineRange),
                  let rest = group(pm, 2, in: line) else { continue }
            let checkMark = group(pm, 1, in: line)
            let restRange = NSRange(rest.startIndex..<rest.endIndex, in: rest)

            // 1. Date-prefixed timestamp (before OR after text) -> applies ONLY to that exact date
            if let dm = datedRegex.firstMatch(in: rest, range: restRange) {
                guard let dateStr = group(dm, 1, in: rest),
                      ObsidianDateHelper.parseDateKey(dateStr) == targetDateKey,
                      let shStr = group(dm, 2, in: rest), let smStr = group(dm, 3, in: rest),
                      let sh = Int(shStr), let sm = Int(smStr),
                      (0...23).contains(sh), (0...59).contains(sm) else {
                    continue
                }
                let startMins = sh * 60 + sm
                var endMins = min(1440, startMins + 30)
                if let ehStr = group(dm, 4, in: rest), let emStr = group(dm, 5, in: rest),
                   let eh = Int(ehStr), let em = Int(emStr),
                   (0...24).contains(eh), (0...59).contains(em) {
                    let parsedEnd = min(1440, eh * 60 + em)
                    if parsedEnd > startMins { endMins = parsedEnd }
                }
                let rawTitle = stripRange(dm.range, from: rest)
                blocks.append(
                    DayPlannerBlock(
                        id: "\(sourceRelativePath):\(idx)",
                        sourceRelativePath: sourceRelativePath,
                        sourceTitle: sourceTitle,
                        isExternal: isExternal,
                        lineIndex: idx,
                        startMinutes: startMins,
                        endMinutes: endMins,
                        title: rawTitle.isEmpty ? (isExternal ? sourceTitle : "") : rawTitle,
                        isCompleted: checkMark?.lowercased() == "x",
                        isCheckbox: checkMark != nil
                    )
                )
                continue
            }

            // 2. Undated timestamp (before OR after text) -> included for daily note OR active project range
            guard allowUndated, let um = undatedRegex.firstMatch(in: rest, range: restRange) else { continue }
            guard let shStr = group(um, 1, in: rest), let smStr = group(um, 2, in: rest),
                  let sh = Int(shStr), let sm = Int(smStr),
                  (0...23).contains(sh), (0...59).contains(sm) else {
                continue
            }
            let startMins = sh * 60 + sm
            var endMins = min(1440, startMins + 30)
            if let ehStr = group(um, 3, in: rest), let emStr = group(um, 4, in: rest),
               let eh = Int(ehStr), let em = Int(emStr),
               (0...24).contains(eh), (0...59).contains(em) {
                let parsedEnd = min(1440, eh * 60 + em)
                if parsedEnd > startMins { endMins = parsedEnd }
            }
            let rawTitle = stripRange(um.range, from: rest)
            blocks.append(
                DayPlannerBlock(
                    id: "\(sourceRelativePath):\(idx)",
                    sourceRelativePath: sourceRelativePath,
                    sourceTitle: sourceTitle,
                    isExternal: isExternal,
                    lineIndex: idx,
                    startMinutes: startMins,
                    endMinutes: endMins,
                    title: rawTitle.isEmpty ? (isExternal ? sourceTitle : "") : rawTitle,
                    isCompleted: checkMark?.lowercased() == "x",
                    isCheckbox: checkMark != nil
                )
            )
        }

        return blocks
    }

    /// Apple Calendar-style side-by-side column assignment for overlapping blocks.
    static func assignOverlapColumns(_ blocks: [DayPlannerBlock]) -> [DayPlannerBlock] {
        var sorted = blocks.sorted {
            if $0.startMinutes != $1.startMinutes { return $0.startMinutes < $1.startMinutes }
            return ($0.endMinutes - $0.startMinutes) > ($1.endMinutes - $1.startMinutes)
        }
        guard !sorted.isEmpty else { return [] }

        var clusterRanges: [Range<Int>] = []
        var clusterStart = 0
        var clusterEnd = max(sorted[0].startMinutes + 10, sorted[0].endMinutes)

        for i in 1..<sorted.count {
            let b = sorted[i]
            let bEnd = max(b.startMinutes + 10, b.endMinutes)
            if b.startMinutes < clusterEnd {
                clusterEnd = max(clusterEnd, bEnd)
            } else {
                clusterRanges.append(clusterStart..<i)
                clusterStart = i
                clusterEnd = bEnd
            }
        }
        clusterRanges.append(clusterStart..<sorted.count)

        for range in clusterRanges {
            var colEnds: [Int] = []
            for idx in range {
                let b = sorted[idx]
                let bEnd = max(b.startMinutes + 10, b.endMinutes)
                if let col = colEnds.firstIndex(where: { $0 <= b.startMinutes }) {
                    colEnds[col] = bEnd
                    sorted[idx].colIndex = col
                } else {
                    sorted[idx].colIndex = colEnds.count
                    colEnds.append(bEnd)
                }
            }
            let totalCols = max(1, colEnds.count)
            for idx in range {
                sorted[idx].colCount = totalCols
            }
        }

        return sorted
    }
}

// MARK: - Obsidian Bases Record & 5 ManageMe Filtered Bases

struct ObsidianBaseRecord: Identifiable, Hashable {
    var id: String { relativePath }
    let relativePath: String
    let fileName: String
    let title: String
    let folder: String
    let modifiedAt: Date
    let properties: [String: String]
    let tags: [String]
    let body: String

    func propertyValue(matching keys: [String]) -> String {
        let lowered = Set(keys.map { $0.lowercased() })
        for (k, v) in properties where lowered.contains(k.trimmingCharacters(in: .whitespaces).lowercased()) {
            return v.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }
}

enum ManageMeBaseKind: String, CaseIterable, Identifiable {
    case today
    case overdue
    case active
    case todo
    case scheduled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .overdue: return "Overdue"
        case .active: return "Active"
        case .todo: return "To Do"
        case .scheduled: return "Scheduled"
        }
    }

    var rightColumnLabel: String {
        switch self {
        case .scheduled: return "starts"
        default: return "ends"
        }
    }

    var defaultExpanded: Bool {
        switch self {
        case .today, .overdue, .active: return true
        case .todo, .scheduled: return false
        }
    }

    func rightColumnValue(for record: ObsidianBaseRecord) -> String {
        switch self {
        case .scheduled:
            let s = record.propertyValue(matching: ["project starts", "start"])
            return s.isEmpty ? "—" : ObsidianDateHelper.displayDMY(s)
        default:
            let e = record.propertyValue(matching: ["project ends", "end"])
            return e.isEmpty ? "—" : ObsidianDateHelper.displayDMY(e)
        }
    }

    func matches(_ record: ObsidianBaseRecord, todayKey: Int) -> Bool {
        // Daily notes and template files don't belong in project Bases
        if ObsidianDateHelper.isDailyNoteTitle(record.title) { return false }
        if record.relativePath.localizedCaseInsensitiveContains("template") { return false }

        let startStr = record.propertyValue(matching: ["project starts", "start"])
        let endStr = record.propertyValue(matching: ["project ends", "end"])
        let doneStr = record.propertyValue(matching: ["project done", "done"])
        guard doneStr.isEmpty else { return false }

        let startKey = ObsidianDateHelper.parseDateKey(startStr)
        let endKey = ObsidianDateHelper.parseDateKey(endStr)

        switch self {
        case .today:
            return endKey != nil && endKey == todayKey
        case .overdue:
            return endKey != nil && endKey! < todayKey
        case .active:
            return startKey != nil && startKey! <= todayKey && endKey != nil && endKey! >= todayKey
        case .todo:
            return !endStr.isEmpty && startStr.isEmpty && endKey != nil && endKey! > todayKey
        case .scheduled:
            return !startStr.isEmpty && startKey != nil && startKey! > todayKey
        }
    }
}

// MARK: - Navigation History Entry

enum ManageMeHistoryEntry: Equatable {
    case daily(Date)
    case note(relativePath: String)
}

// MARK: - Obsidian Vault Store (iCloud Drive Security-Scoped Bookmark + Local Fallback)

struct LogseqReferenceLine: Identifiable, Hashable {
    let id: String
    let lineIndex: Int
    let text: String
    let matchedTerm: String
}

struct LogseqReferenceGroup: Identifiable, Hashable {
    var id: String { sourceRelativePath }
    let sourceRelativePath: String
    let sourceTitle: String
    let lines: [LogseqReferenceLine]
}

@MainActor
final class ObsidianVaultStore: ObservableObject {
    static let shared = ObsidianVaultStore()

    private enum Keys {
        static let vaultBookmark = "keisaku.obsidian.vaultBookmark"
        static let vaultDisplayName = "keisaku.obsidian.vaultDisplayName"
        static let dailyNotesFolder = "keisaku.obsidian.dailyNotesFolder"
        static let templatePath = "keisaku.obsidian.templatePath"
    }

    @Published var vaultDisplayName: String = "Local Vault"
    @Published var isConnectedToExternalVault: Bool = false
    @Published var dailyNotesFolder: String {
        didSet { UserDefaults.standard.set(dailyNotesFolder, forKey: Keys.dailyNotesFolder) }
    }
    @Published var templateRelativePath: String {
        didSet { UserDefaults.standard.set(templateRelativePath, forKey: Keys.templatePath) }
    }

    /// Date anchored to the Day Planner (only changes via top `<` / `>` arrows or `Today` pill).
    @Published var currentDate: Date = Date()
    /// The Daily Note document corresponding to `currentDate` (drives the planner's daily blocks).
    @Published var plannerDailyDocument: ObsidianNoteDocument = ObsidianNoteDocument(
        fileName: "", relativePath: "", properties: [], body: ""
    )
    /// The active Note document currently shown in the bottom Note container (daily note OR standalone note).
    @Published var document: ObsidianNoteDocument = ObsidianNoteDocument(
        fileName: "", relativePath: "", properties: [], body: ""
    )
    @Published var isViewingDailyNote: Bool = true

    @Published var markdownFiles: [String] = []
    @Published var vaultFolders: [String] = [""]
    @Published var baseRecords: [ObsidianBaseRecord] = []
    @Published var indexedProperties: [IndexedVaultProperty] = []
    @Published private(set) var cachedScheduledBlocks: [DayPlannerBlock] = []
    @Published private(set) var cachedBaseRecordsByKind: [ManageMeBaseKind: [ObsidianBaseRecord]] = [:]
    @Published private(set) var cachedLinkedReferences: [LogseqReferenceGroup] = []
    @Published private(set) var cachedUnlinkedReferences: [LogseqReferenceGroup] = []
    @Published private(set) var cachedAllTags: [String] = []
    @Published var statusMessage: String? = nil
    @Published var lastSavedAt: Date? = nil

    // Navigation history stack (Back / Forward)
    @Published private(set) var navHistory: [ManageMeHistoryEntry] = []
    @Published private(set) var navHistoryIndex: Int = -1

    // Per-note Undo / Redo stacks
    private struct NoteSnapshot: Equatable {
        let properties: [ObsidianYAMLProperty]
        let body: String
    }
    private var undoStacks: [String: [NoteSnapshot]] = [:]
    private var redoStacks: [String: [NoteSnapshot]] = [:]

    func recordUndoSnapshot() {
        let key = document.relativePath
        guard !key.isEmpty else { return }
        let snap = NoteSnapshot(properties: document.properties, body: document.body)
        if undoStacks[key]?.last == snap { return }
        var stack = undoStacks[key] ?? []
        stack.append(snap)
        if stack.count > 40 { stack.removeFirst() }
        undoStacks[key] = stack
        redoStacks[key] = []
    }

    func undoCurrentNote() {
        let key = document.relativePath
        guard !key.isEmpty, var stack = undoStacks[key], !stack.isEmpty else { return }
        let current = NoteSnapshot(properties: document.properties, body: document.body)
        var redo = redoStacks[key] ?? []
        redo.append(current)
        redoStacks[key] = redo

        let prev = stack.removeLast()
        undoStacks[key] = stack
        document.properties = prev.properties
        document.body = prev.body
        saveCurrentNoteImmediately()
    }

    func redoCurrentNote() {
        let key = document.relativePath
        guard !key.isEmpty, var redo = redoStacks[key], !redo.isEmpty else { return }
        let current = NoteSnapshot(properties: document.properties, body: document.body)
        var stack = undoStacks[key] ?? []
        stack.append(current)
        undoStacks[key] = stack

        let next = redo.removeLast()
        redoStacks[key] = redo
        document.properties = next.properties
        document.body = next.body
        saveCurrentNoteImmediately()
    }

    /// Deletes the currently open standalone note from disk and jumps back to the current planner daily note.
    func deleteCurrentStandaloneNote() {
        guard !isViewingDailyNote else { return }
        let targetPath = document.relativePath
        guard !targetPath.isEmpty else { return }
        _ = withVaultURL { root in
            let url = root.appendingPathComponent(targetPath)
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
        undoStacks.removeValue(forKey: targetPath)
        redoStacks.removeValue(forKey: targetPath)
        navHistory.removeAll {
            if case .note(let p) = $0 { return p == targetPath }
            return false
        }
        navHistoryIndex = min(navHistoryIndex, navHistory.count - 1)
        refreshVaultIndex()
        jumpToCurrentPlannerDailyNote()
    }

    private var saveTask: Task<Void, Never>?

    private init() {
        self.dailyNotesFolder = UserDefaults.standard.string(forKey: Keys.dailyNotesFolder) ?? ""
        self.templateRelativePath = UserDefaults.standard.string(forKey: Keys.templatePath) ?? ""
        self.vaultDisplayName = UserDefaults.standard.string(forKey: Keys.vaultDisplayName) ?? "Local Vault"
        self.isConnectedToExternalVault = UserDefaults.standard.data(forKey: Keys.vaultBookmark) != nil

        refreshVaultIndex()
        loadPlannerDate(Date(), alsoFocusDailyNote: true, recordHistory: true)
    }

    // MARK: - Vault Root Resolution (iCloud Drive Bookmark or Local Sandbox Fallback)

    private var localFallbackVaultURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let url = docs.appendingPathComponent("KeisakuVault", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    private func withVaultURL<T>(_ body: (URL) throws -> T) -> T? {
        if let bookmark = UserDefaults.standard.data(forKey: Keys.vaultBookmark) {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                if isStale, let refreshed = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(refreshed, forKey: Keys.vaultBookmark)
                }
                return try? body(url)
            }
        }
        return try? body(localFallbackVaultURL)
    }

    func connectVaultFolder(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: Keys.vaultBookmark)
            UserDefaults.standard.set(url.lastPathComponent, forKey: Keys.vaultDisplayName)
            vaultDisplayName = url.lastPathComponent
            isConnectedToExternalVault = true
            statusMessage = "Connected to \(url.lastPathComponent)"
            refreshVaultIndex()
            loadPlannerDate(currentDate, alsoFocusDailyNote: true, recordHistory: true)
        } catch {
            statusMessage = "Could not connect folder: \(error.localizedDescription)"
        }
    }

    func disconnectExternalVault() {
        UserDefaults.standard.removeObject(forKey: Keys.vaultBookmark)
        UserDefaults.standard.removeObject(forKey: Keys.vaultDisplayName)
        vaultDisplayName = "Local Vault"
        isConnectedToExternalVault = false
        templateRelativePath = ""
        dailyNotesFolder = ""
        refreshVaultIndex()
        loadPlannerDate(currentDate, alsoFocusDailyNote: true, recordHistory: true)
    }

    // MARK: - Indexing Vault (.md files, folders & Obsidian Property Types)

    func refreshVaultIndex() {
        var foundFiles: [String] = []
        var foundFolders: Set<String> = [""]
        var records: [ObsidianBaseRecord] = []
        var obsidianTypeHints: [String: String] = [:]

        // Built-in Obsidian default properties
        var propOrder: [String] = ["aliases", "cssclasses", "tags"]
        var propMap: [String: IndexedVaultProperty] = [
            "aliases": IndexedVaultProperty(key: "aliases", type: .aliases),
            "cssclasses": IndexedVaultProperty(key: "cssclasses", type: .list),
            "tags": IndexedVaultProperty(key: "tags", type: .tags)
        ]

        _ = withVaultURL { root in
            let fm = FileManager.default

            // Read `.obsidian/types.json` if present in the vault
            let typesURL = root.appendingPathComponent(".obsidian/types.json")
            if let data = try? Data(contentsOf: typesURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let typesDict = json["types"] as? [String: String] {
                for (k, v) in typesDict {
                    obsidianTypeHints[k.lowercased()] = v
                    let lower = k.lowercased()
                    if propMap[lower] == nil {
                        propOrder.append(lower)
                        propMap[lower] = IndexedVaultProperty(
                            key: k,
                            type: ObsidianPropertyType.infer(key: k, obsidianTypeHint: v)
                        )
                    }
                }
            }

            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            let rootPath = root.standardizedFileURL.path
            for case let fileURL as URL in enumerator {
                let fullPath = fileURL.standardizedFileURL.path
                guard fullPath.hasPrefix(rootPath) else { continue }
                var rel = String(fullPath.dropFirst(rootPath.count))
                if rel.hasPrefix("/") { rel.removeFirst() }
                guard !rel.isEmpty else { continue }

                let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                if values?.isDirectory == true {
                    foundFolders.insert(rel)
                } else if fileURL.pathExtension.lowercased() == "md" {
                    foundFiles.append(rel)

                    let raw = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                    let fileName = fileURL.lastPathComponent
                    let parsed = ObsidianNoteDocument.parse(fileName: fileName, relativePath: rel, raw: raw)
                    var propDict: [String: String] = [:]
                    var tags: [String] = []
                    for prop in parsed.properties {
                        let cleanKey = prop.key.trimmingCharacters(in: .whitespacesAndNewlines)
                        let lowerKey = cleanKey.lowercased()
                        if !cleanKey.isEmpty, propMap[lowerKey] == nil {
                            propOrder.append(lowerKey)
                            propMap[lowerKey] = IndexedVaultProperty(
                                key: cleanKey,
                                type: ObsidianPropertyType.infer(
                                    key: cleanKey,
                                    isList: prop.isList,
                                    obsidianTypeHint: obsidianTypeHints[lowerKey]
                                )
                            )
                        }
                        if lowerKey == "tags" || lowerKey == "tag" {
                            if prop.isList {
                                tags.append(contentsOf: prop.listItems)
                            } else if !prop.value.isEmpty {
                                tags.append(contentsOf: prop.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
                            }
                        } else {
                            propDict[cleanKey] = prop.isList ? prop.listItems.joined(separator: ", ") : prop.value
                        }
                    }
                    let folder = (rel as NSString).deletingLastPathComponent
                    records.append(
                        ObsidianBaseRecord(
                            relativePath: rel,
                            fileName: fileName,
                            title: (fileName as NSString).deletingPathExtension,
                            folder: folder,
                            modifiedAt: values?.contentModificationDate ?? Date.distantPast,
                            properties: propDict,
                            tags: tags,
                            body: parsed.body
                        )
                    )
                }
            }
        }

        markdownFiles = foundFiles.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        vaultFolders = foundFolders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        baseRecords = records.sorted { $0.modifiedAt > $1.modifiedAt }
        indexedProperties = propOrder.compactMap { propMap[$0] }
        recomputeBaseCaches()
        recomputeScheduledBlocks()
        recomputeAllTags()
        recomputeReferencesForActiveNote()
    }

    private static let inlineTagExtractRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|\s)#([A-Za-z][A-Za-z0-9_/-]*)"#
    )

    func recomputeAllTags() {
        var seen: [String: String] = [:]
        for rec in baseRecords {
            for t in rec.tags {
                let clean = t.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                if !clean.isEmpty {
                    seen[clean.lowercased()] = seen[clean.lowercased()] ?? clean
                }
            }
            if let regex = Self.inlineTagExtractRegex {
                let ns = rec.body as NSString
                let matches = regex.matches(in: rec.body, range: NSRange(location: 0, length: ns.length))
                for m in matches {
                    let r = m.range(at: 1)
                    if r.location != NSNotFound {
                        let tag = ns.substring(with: r)
                        seen[tag.lowercased()] = seen[tag.lowercased()] ?? tag
                    }
                }
            }
        }
        cachedAllTags = seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Fast O(current note) tag merge during auto-save so typing in large vaults never scans every file on disk.
    private func mergeTagsFromCurrentDocument() {
        var seen: [String: String] = [:]
        for t in cachedAllTags {
            seen[t.lowercased()] = t
        }
        var changed = false
        for prop in document.properties {
            let k = prop.key.trimmingCharacters(in: .whitespaces).lowercased()
            guard k == "tags" || k == "tag" else { continue }
            let items = prop.isList ? prop.listItems : prop.value.split(separator: ",").map(String.init)
            for item in items {
                let clean = item.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                if !clean.isEmpty, seen[clean.lowercased()] == nil {
                    seen[clean.lowercased()] = clean
                    changed = true
                }
            }
        }
        if let regex = Self.inlineTagExtractRegex {
            let ns = document.body as NSString
            for m in regex.matches(in: document.body, range: NSRange(location: 0, length: ns.length)) {
                let r = m.range(at: 1)
                if r.location != NSNotFound {
                    let tag = ns.substring(with: r)
                    if seen[tag.lowercased()] == nil {
                        seen[tag.lowercased()] = tag
                        changed = true
                    }
                }
            }
        }
        if changed {
            cachedAllTags = seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
    }

    /// Logseq-style Linked References & Unlinked References scanner for the currently open note (supports [[Page]], [[Page|Alias]], and YAML aliases).
    func recomputeReferencesForActiveNote() {
        let activePath = document.relativePath
        let activeTitle = document.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !activePath.isEmpty, !activeTitle.isEmpty else {
            cachedLinkedReferences = []
            cachedUnlinkedReferences = []
            return
        }

        // Gather canonical title + YAML aliases
        var targets: [String] = [activeTitle]
        for prop in document.properties where prop.key.trimmingCharacters(in: .whitespaces).lowercased() == "aliases" {
            let items = prop.isList ? prop.listItems : prop.value.split(separator: ",").map { String($0) }
            for a in items {
                let clean = a.trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.count >= 2 && !targets.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
                    targets.append(clean)
                }
            }
        }

        let escapedLinkAlts = targets.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let linkedRegex = try? NSRegularExpression(
            pattern: #"\[\[("# + escapedLinkAlts + #")(?:\|[^\]]+)?\]\]"#,
            options: [.caseInsensitive]
        )

        let unlinkedTargets = targets.filter { $0.count >= 3 }
        let unlinkedRegex: NSRegularExpression? = unlinkedTargets.isEmpty ? nil : (try? NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9_\[])("# + unlinkedTargets.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + #")(?![A-Za-z0-9_\]])"#,
            options: [.caseInsensitive]
        ))

        var linkedGroups: [LogseqReferenceGroup] = []
        var unlinkedGroups: [LogseqReferenceGroup] = []

        for rec in baseRecords {
            guard rec.relativePath != activePath else { continue }
            var linkedLines: [LogseqReferenceLine] = []
            var unlinkedLines: [LogseqReferenceLine] = []

            // Check YAML property values for [[wikilink]] references
            for (k, v) in rec.properties {
                if let lr = linkedRegex,
                   let m = lr.firstMatch(in: v, range: NSRange(location: 0, length: (v as NSString).length)) {
                    let matched = (v as NSString).substring(with: m.range(at: 1))
                    linkedLines.append(LogseqReferenceLine(
                        id: "\(rec.relativePath):prop:\(k)",
                        lineIndex: -1,
                        text: "\(k): \(v)",
                        matchedTerm: matched
                    ))
                }
            }

            let bodyLines = rec.body.components(separatedBy: "\n")
            for (idx, line) in bodyLines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                let nsLine = line as NSString
                let fullRange = NSRange(location: 0, length: nsLine.length)

                if let lr = linkedRegex, let m = lr.firstMatch(in: line, range: fullRange) {
                    let matched = nsLine.substring(with: m.range(at: 1))
                    linkedLines.append(LogseqReferenceLine(
                        id: "\(rec.relativePath):\(idx)",
                        lineIndex: idx,
                        text: trimmed,
                        matchedTerm: matched
                    ))
                } else if let ur = unlinkedRegex, let m = ur.firstMatch(in: line, range: fullRange) {
                    // Ensure match isn't inside an existing [[...]] wikilink
                    let before = nsLine.substring(to: m.range.location)
                    let openCount = before.components(separatedBy: "[[").count - 1
                    let closeCount = before.components(separatedBy: "]]").count - 1
                    if openCount <= closeCount {
                        let matched = nsLine.substring(with: m.range(at: 1))
                        unlinkedLines.append(LogseqReferenceLine(
                            id: "\(rec.relativePath):u:\(idx)",
                            lineIndex: idx,
                            text: trimmed,
                            matchedTerm: matched
                        ))
                    }
                }
            }

            if !linkedLines.isEmpty {
                linkedGroups.append(LogseqReferenceGroup(
                    sourceRelativePath: rec.relativePath,
                    sourceTitle: rec.title,
                    lines: linkedLines
                ))
            }
            if !unlinkedLines.isEmpty {
                unlinkedGroups.append(LogseqReferenceGroup(
                    sourceRelativePath: rec.relativePath,
                    sourceTitle: rec.title,
                    lines: unlinkedLines
                ))
            }
        }

        cachedLinkedReferences = linkedGroups
        cachedUnlinkedReferences = unlinkedGroups
    }

    /// Logseq 1-tap "Link" action: turns an unlinked mention into `[[Current Title]]` (or `[[Current Title|term]]`) in the source file.
    func linkUnlinkedMention(in sourceRelativePath: String, lineIndex: Int, matchedTerm: String) {
        let canonicalTitle = document.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !canonicalTitle.isEmpty, lineIndex >= 0 else { return }
        let replacement = matchedTerm.caseInsensitiveCompare(canonicalTitle) == .orderedSame
            ? "[[\(canonicalTitle)]]"
            : "[[\(canonicalTitle)|\(matchedTerm)]]"

        let escaped = NSRegularExpression.escapedPattern(for: matchedTerm)
        guard let regex = try? NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9_\[])("# + escaped + #")(?![A-Za-z0-9_\]])"#,
            options: [.caseInsensitive]
        ) else { return }

        mutateLine(in: sourceRelativePath, at: lineIndex) { line in
            let ns = line as NSString
            guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let swiftR = Range(m.range, in: line) else {
                return line
            }
            var updated = line
            updated.replaceSubrange(swiftR, with: replacement)
            return updated
        }
    }

    /// Returns the body portion of the active Daily Note template (used by `/template` slash command).
    func activeDailyTemplateBody(for date: Date = Date()) -> String {
        let raw = buildDailyNoteFromTemplate(for: date, title: ObsidianDateHelper.formatDMY(date))
        let parsed = ObsidianNoteDocument.parse(fileName: "template.md", relativePath: "template.md", raw: raw)
        return parsed.body
    }

    func knownProperties(excluding currentProps: [ObsidianYAMLProperty]) -> [IndexedVaultProperty] {
        let existing = Set(currentProps.map { $0.key.trimmingCharacters(in: .whitespaces).lowercased() })
        return indexedProperties.filter { !existing.contains($0.key.lowercased()) }
    }

    func records(for base: ManageMeBaseKind) -> [ObsidianBaseRecord] {
        cachedBaseRecordsByKind[base] ?? []
    }

    func recomputeBaseCaches() {
        let todayKey = ObsidianDateHelper.dateKey(for: Date())
        var dict: [ManageMeBaseKind: [ObsidianBaseRecord]] = [:]
        for base in ManageMeBaseKind.allCases {
            dict[base] = baseRecords.filter { base.matches($0, todayKey: todayKey) }
        }
        cachedBaseRecordsByKind = dict
    }

    var templateCandidates: [String] {
        let templatesFirst = markdownFiles.filter { $0.localizedCaseInsensitiveContains("template") }
        let others = markdownFiles.filter { !$0.localizedCaseInsensitiveContains("template") }
        return templatesFirst + others
    }

    // MARK: - Daily Note & Standalone Note Loading

    func dailyNoteRelativePath(for date: Date) -> String {
        let folder = dailyNotesFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let dmyName = "\(ObsidianDateHelper.formatDMY(date)).md"
        let dmyPath = folder.isEmpty ? dmyName : "\(folder)/\(dmyName)"
        if fileExists(relativePath: dmyPath) { return dmyPath }

        // Fallback if the user's vault already has an existing YYYY-MM-DD.md file for this date
        let isoName = "\(ObsidianDateHelper.isoFormatter.string(from: date)).md"
        let isoPath = folder.isEmpty ? isoName : "\(folder)/\(isoName)"
        if fileExists(relativePath: isoPath) { return isoPath }

        return dmyPath
    }

    func loadPlannerDate(_ date: Date, alsoFocusDailyNote: Bool, recordHistory: Bool = true) {
        currentDate = date
        let relPath = dailyNoteRelativePath(for: date)
        let fileName = (relPath as NSString).lastPathComponent

        let loaded: ObsidianNoteDocument
        if let raw = readFile(relativePath: relPath) {
            loaded = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relPath, raw: raw)
        } else {
            let title = (fileName as NSString).deletingPathExtension
            let generatedRaw = buildDailyNoteFromTemplate(for: date, title: title)
            loaded = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relPath, raw: generatedRaw)
            _ = writeFile(relativePath: relPath, content: loaded.serialize())
            refreshVaultIndex()
        }

        plannerDailyDocument = loaded

        if alsoFocusDailyNote || isViewingDailyNote {
            document = loaded
            isViewingDailyNote = true
            if recordHistory {
                pushHistory(.daily(date))
            }
        }
        recomputeScheduledBlocks()
        recomputeReferencesForActiveNote()
    }

    func jumpToCurrentPlannerDailyNote() {
        document = plannerDailyDocument
        isViewingDailyNote = true
        pushHistory(.daily(currentDate))
        recomputeReferencesForActiveNote()
    }

    func jumpToToday() {
        loadPlannerDate(Date(), alsoFocusDailyNote: true, recordHistory: true)
    }

    func openNote(relativePath: String, recordHistory: Bool = true) {
        let fileName = (relativePath as NSString).lastPathComponent
        let raw = readFile(relativePath: relativePath) ?? ""
        let parsed = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relativePath, raw: raw)
        document = parsed
        isViewingDailyNote = (relativePath == plannerDailyDocument.relativePath)
        if recordHistory {
            pushHistory(isViewingDailyNote ? .daily(currentDate) : .note(relativePath: relativePath))
        }
        recomputeReferencesForActiveNote()
    }

    /// Creates a completely plain standalone note (`properties: []`, `body: ""`) and opens it.
    func createNewPlainNote() {
        var baseName = "Untitled"
        var candidate = "\(baseName).md"
        var counter = 2
        while fileExists(relativePath: candidate) {
            baseName = "Untitled \(counter)"
            candidate = "\(baseName).md"
            counter += 1
        }
        let doc = ObsidianNoteDocument(
            fileName: candidate,
            relativePath: candidate,
            properties: [],
            body: ""
        )
        _ = writeFile(relativePath: candidate, content: "")
        document = doc
        isViewingDailyNote = false
        pushHistory(.note(relativePath: candidate))
        refreshVaultIndex()
    }

    /// Renames the active standalone note file on disk (daily notes remain locked).
    /// Date keys (`YYYYMMDD`) for all existing daily notes in the vault (used by the top-bar calendar popup).
    var existingDailyDateKeys: Set<Int> {
        Set(baseRecords.compactMap { ObsidianDateHelper.parseDateKey($0.title) })
    }

    func renameCurrentStandaloneNote(to rawTitle: String) {
        guard !isViewingDailyNote else { return }
        let sanitized = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        guard !sanitized.isEmpty else { return }
        let baseTitle = sanitized.hasSuffix(".md") ? String(sanitized.dropLast(3)) : sanitized
        let newFileName = "\(baseTitle).md"
        let folder = (document.relativePath as NSString).deletingLastPathComponent
        let newRelPath = folder.isEmpty ? newFileName : "\(folder)/\(newFileName)"
        guard newRelPath != document.relativePath else { return }

        let oldPath = document.relativePath
        let moved = withVaultURL { root -> Bool in
            let oldURL = root.appendingPathComponent(oldPath)
            let newURL = root.appendingPathComponent(newRelPath)
            guard !FileManager.default.fileExists(atPath: newURL.path) else { return false }
            try FileManager.default.moveItem(at: oldURL, to: newURL)
            return true
        } ?? false

        if moved {
            document.fileName = newFileName
            document.relativePath = newRelPath

            // Auto-apply selected Daily Note template when a new empty note is named in DD-MM-YYYY format
            let isEmptyPlainNote = document.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && document.properties.isEmpty
            if isEmptyPlainNote,
               baseTitle.range(of: #"^\d{2}-\d{2}-\d{4}$"#, options: .regularExpression) != nil,
               let parsedDate = ObsidianDateHelper.parseDate(baseTitle) {
                let rawTemplate = buildDailyNoteFromTemplate(for: parsedDate, title: baseTitle)
                document = ObsidianNoteDocument.parse(fileName: newFileName, relativePath: newRelPath, raw: rawTemplate)
                _ = writeFile(relativePath: newRelPath, content: document.serialize())
            }

            // Update history entries pointing to oldPath
            for i in navHistory.indices {
                if case .note(let p) = navHistory[i], p == oldPath {
                    navHistory[i] = .note(relativePath: newRelPath)
                }
            }
            refreshVaultIndex()
        }
    }

    /// Obsidian-style `[[wikilink]]` resolution: matches standalone note, daily note, or creates on demand.
    func openWikilink(_ rawTarget: String) {
        let clean = rawTarget.split(separator: "|").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !clean.isEmpty else { return }

        // 1. Existing note matching title (case-insensitive)
        if let match = baseRecords.first(where: { $0.title.caseInsensitiveCompare(clean) == .orderedSame }) {
            openNote(relativePath: match.relativePath)
            return
        }

        // 2. Daily note date (DD-MM-YYYY)
        if let parsedDate = ObsidianDateHelper.parseDate(clean) {
            loadPlannerDate(parsedDate, alsoFocusDailyNote: true, recordHistory: true)
            return
        }

        // 3. Create new plain note on demand
        let safeName = clean.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let relPath = "\(safeName).md"
        let doc = ObsidianNoteDocument(fileName: relPath, relativePath: relPath, properties: [], body: "")
        _ = writeFile(relativePath: relPath, content: "")
        document = doc
        isViewingDailyNote = false
        pushHistory(.note(relativePath: relPath))
        refreshVaultIndex()
    }

    // MARK: - Navigation History (Back / Forward)

    var canGoBack: Bool { navHistoryIndex > 0 }
    var canGoForward: Bool { navHistoryIndex >= 0 && navHistoryIndex < navHistory.count - 1 }

    private func pushHistory(_ entry: ManageMeHistoryEntry) {
        if navHistoryIndex >= 0, navHistoryIndex < navHistory.count, navHistory[navHistoryIndex] == entry {
            return
        }
        if navHistoryIndex + 1 < navHistory.count {
            navHistory.removeSubrange((navHistoryIndex + 1)...)
        }
        navHistory.append(entry)
        navHistoryIndex = navHistory.count - 1
    }

    func goBack() {
        guard canGoBack else { return }
        navHistoryIndex -= 1
        applyHistoryEntry(navHistory[navHistoryIndex])
    }

    func goForward() {
        guard canGoForward else { return }
        navHistoryIndex += 1
        applyHistoryEntry(navHistory[navHistoryIndex])
    }

    private func applyHistoryEntry(_ entry: ManageMeHistoryEntry) {
        switch entry {
        case .daily(let date):
            loadPlannerDate(date, alsoFocusDailyNote: true, recordHistory: false)
        case .note(let relPath):
            openNote(relativePath: relPath, recordHistory: false)
        }
    }

    // MARK: - Templates & Saving

    func applySelectedTemplateToCurrentNote() {
        let title = document.displayTitle
        let raw = buildDailyNoteFromTemplate(for: currentDate, title: title)
        document = ObsidianNoteDocument.parse(fileName: document.fileName, relativePath: document.relativePath, raw: raw)
        if isViewingDailyNote {
            plannerDailyDocument = document
        }
        saveCurrentNoteImmediately()
    }

    private func buildDailyNoteFromTemplate(for date: Date, title: String) -> String {
        let dmyStr = ObsidianDateHelper.formatDMY(date)
        let isoStr = ObsidianDateHelper.isoFormatter.string(from: date)
        let timeStr = ObsidianDateHelper.timeFormatter.string(from: Date())

        if !templateRelativePath.isEmpty, let tpl = readFile(relativePath: templateRelativePath) {
            return tpl
                .replacingOccurrences(of: "{{date}}", with: dmyStr)
                .replacingOccurrences(of: "{{title}}", with: title)
                .replacingOccurrences(of: "{{time}}", with: timeStr)
                .replacingOccurrences(of: "{{date:DD-MM-YYYY}}", with: dmyStr)
                .replacingOccurrences(of: "{{date:YYYY-MM-DD}}", with: isoStr)
        }

        return """
        ---
        date: \(dmyStr)
        tags:
          - daily
        ---

        ## Schedule
        - [ ] 09:00-09:30 Morning Zazen
        """
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self?.saveCurrentNoteImmediately()
        }
    }

    func saveCurrentNoteImmediately() {
        guard !document.relativePath.isEmpty else { return }
        if isViewingDailyNote {
            plannerDailyDocument = document
        }
        syncCurrentDocumentIntoBaseCache()
        recomputeBaseCaches()
        mergeTagsFromCurrentDocument()
        recomputeScheduledBlocks()
        if document.properties.contains(where: { $0.key.trimmingCharacters(in: .whitespaces).lowercased() == "aliases" }) {
            recomputeReferencesForActiveNote()
        }
        let serialized = document.serialize()
        if writeFile(relativePath: document.relativePath, content: serialized) {
            lastSavedAt = Date()
        }
    }

    /// Updates the in-memory `baseRecords` entry for `document` immediately so Bases & Schedule react live without waiting for disk re-index.
    private func syncCurrentDocumentIntoBaseCache() {
        let rel = document.relativePath
        guard !rel.isEmpty else { return }
        var propDict: [String: String] = [:]
        var tags: [String] = []
        for prop in document.properties {
            let k = prop.key.trimmingCharacters(in: .whitespacesAndNewlines)
            if k.lowercased() == "tags" || k.lowercased() == "tag" {
                tags.append(contentsOf: prop.isList ? prop.listItems : prop.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            } else {
                propDict[k] = prop.isList ? prop.listItems.joined(separator: ", ") : prop.value
            }
        }
        let updated = ObsidianBaseRecord(
            relativePath: rel,
            fileName: document.fileName,
            title: document.displayTitle,
            folder: (rel as NSString).deletingLastPathComponent,
            modifiedAt: Date(),
            properties: propDict,
            tags: tags,
            body: document.body
        )
        if let idx = baseRecords.firstIndex(where: { $0.relativePath == rel }) {
            baseRecords[idx] = updated
        } else {
            baseRecords.insert(updated, at: 0)
        }
        // Also ensure any newly typed property key is indexed immediately
        for prop in document.properties {
            let k = prop.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !k.isEmpty else { continue }
            if !indexedProperties.contains(where: { $0.key.caseInsensitiveCompare(k) == .orderedSame }) {
                indexedProperties.append(IndexedVaultProperty(key: k, type: ObsidianPropertyType.infer(key: k, isList: prop.isList)))
            }
        }
    }

    // MARK: - 3-Source Schedule Aggregation & Two-Way Block Editing

    /// O(1) cached schedule blocks for `currentDate` (recomputed only when files or date change).
    var scheduledBlocksForPlannerDate: [DayPlannerBlock] {
        cachedScheduledBlocks
    }

    func recomputeScheduledBlocks() {
        let targetKey = ObsidianDateHelper.dateKey(for: currentDate)
        let dailyDoc = isViewingDailyNote ? document : plannerDailyDocument

        var allBlocks = DayPlannerBlock.parseBlocks(
            from: dailyDoc.body,
            sourceRelativePath: dailyDoc.relativePath,
            sourceTitle: dailyDoc.displayTitle,
            targetDateKey: targetKey,
            allowUndated: true,
            isExternal: false
        )

        for record in baseRecords {
            if record.relativePath == dailyDoc.relativePath { continue }
            if ObsidianDateHelper.isDailyNoteTitle(record.title) { continue }
            if record.relativePath.localizedCaseInsensitiveContains("template") { continue }

            let startKey = ObsidianDateHelper.parseDateKey(record.propertyValue(matching: ["project starts", "start"]))
            let endKey = ObsidianDateHelper.parseDateKey(record.propertyValue(matching: ["project ends", "end"]))
            let doneKey = ObsidianDateHelper.parseDateKey(record.propertyValue(matching: ["project done", "done"]))

            let inRange = (startKey != nil && endKey != nil && startKey! <= targetKey && endKey! >= targetKey)
            let completedBeforeDay = (doneKey != nil && doneKey! < targetKey)
            let allowUndated = inRange && !completedBeforeDay

            let parsed = DayPlannerBlock.parseBlocks(
                from: record.body,
                sourceRelativePath: record.relativePath,
                sourceTitle: record.title,
                targetDateKey: targetKey,
                allowUndated: allowUndated,
                isExternal: true
            )
            allBlocks.append(contentsOf: parsed)
        }

        cachedScheduledBlocks = DayPlannerBlock.assignOverlapColumns(allBlocks)
    }

    func togglePlannerBlock(_ block: DayPlannerBlock) {
        mutateLine(in: block.sourceRelativePath, at: block.lineIndex) { line in
            if block.isCompleted {
                return line.replacingOccurrences(of: "[x]", with: "[ ]", options: .caseInsensitive)
            } else if block.isCheckbox {
                return line.replacingOccurrences(of: "[ ]", with: "[x]")
            }
            return line
        }
    }

    func updateBlockTime(_ block: DayPlannerBlock, newStartMinutes: Int, newEndMinutes: Int) {
        updateBlocksTimeBatch([(block, newStartMinutes, newEndMinutes)])
    }

    /// Batched time-block update (used by multi-block group drag): mutates all affected lines per file and saves/re-indexes once.
    func updateBlocksTimeBatch(_ updates: [(DayPlannerBlock, Int, Int)]) {
        guard !updates.isEmpty, let regex = DayPlannerBlock.blockTimeReplaceRegex else { return }

        var byPath: [String: [(Int, Int, Int)]] = [:]
        for (block, ns, ne) in updates {
            byPath[block.sourceRelativePath, default: []].append((block.lineIndex, ns, ne))
        }

        func applyLineTime(_ line: String, start: Int, end: Int) -> String {
            let formatted = "\(DayPlannerBlock.formatMinutes(start))-\(DayPlannerBlock.formatMinutes(end))"
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: nsRange),
                  let r1 = Range(match.range(at: 1), in: line),
                  let r3 = Range(match.range(at: 3), in: line) else {
                return line
            }
            return "\(line[r1])\(formatted)\(line[r3])"
        }

        var needsIndexRefresh = false

        for (relativePath, entries) in byPath {
            if relativePath == document.relativePath {
                var lines = document.body.components(separatedBy: "\n")
                for (idx, ns, ne) in entries where lines.indices.contains(idx) {
                    lines[idx] = applyLineTime(lines[idx], start: ns, end: ne)
                }
                document.body = lines.joined(separator: "\n")
                saveCurrentNoteImmediately()
            } else if relativePath == plannerDailyDocument.relativePath {
                var lines = plannerDailyDocument.body.components(separatedBy: "\n")
                for (idx, ns, ne) in entries where lines.indices.contains(idx) {
                    lines[idx] = applyLineTime(lines[idx], start: ns, end: ne)
                }
                plannerDailyDocument.body = lines.joined(separator: "\n")
                _ = writeFile(relativePath: relativePath, content: plannerDailyDocument.serialize())
                needsIndexRefresh = true
            } else if let raw = readFile(relativePath: relativePath) {
                let fileName = (relativePath as NSString).lastPathComponent
                var doc = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relativePath, raw: raw)
                var lines = doc.body.components(separatedBy: "\n")
                for (idx, ns, ne) in entries where lines.indices.contains(idx) {
                    lines[idx] = applyLineTime(lines[idx], start: ns, end: ne)
                }
                doc.body = lines.joined(separator: "\n")
                _ = writeFile(relativePath: relativePath, content: doc.serialize())
                needsIndexRefresh = true
            }
        }

        if needsIndexRefresh {
            refreshVaultIndex()
        }
    }

    /// Inserts a newly dropped 30-min timeline block right above the `## Schedule` heading in the active planner daily note.
    func insertTimeBlockAboveSchedule(startMinutes: Int, endMinutes: Int, titleSuffix: String = "") {
        let cleanSuffix = titleSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
        let timePart = "\(DayPlannerBlock.formatMinutes(startMinutes))-\(DayPlannerBlock.formatMinutes(endMinutes))"
        let newLine = cleanSuffix.isEmpty ? "\(timePart) " : "\(timePart) \(cleanSuffix)"

        func insertLine(in body: String) -> String {
            var lines = body.components(separatedBy: "\n")
            if let schedIdx = lines.firstIndex(where: {
                $0.trimmingCharacters(in: .whitespaces).range(of: #"^#{1,3}\s+schedule\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            }) {
                var insertAt = schedIdx
                if insertAt > 0 && lines[insertAt - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                    insertAt -= 1
                }
                lines.insert(newLine, at: insertAt)
            } else {
                lines.insert(newLine, at: 0)
            }
            return lines.joined(separator: "\n")
        }

        if plannerDailyDocument.relativePath == document.relativePath {
            document.body = insertLine(in: document.body)
            saveCurrentNoteImmediately()
        } else {
            plannerDailyDocument.body = insertLine(in: plannerDailyDocument.body)
            _ = writeFile(relativePath: plannerDailyDocument.relativePath, content: plannerDailyDocument.serialize())
            refreshVaultIndex()
        }
    }

    private func mutateLine(in relativePath: String, at lineIndex: Int, transform: (String) -> String) {
        if relativePath == document.relativePath {
            var lines = document.body.components(separatedBy: "\n")
            guard lines.indices.contains(lineIndex) else { return }
            lines[lineIndex] = transform(lines[lineIndex])
            document.body = lines.joined(separator: "\n")
            saveCurrentNoteImmediately()
            return
        }

        if relativePath == plannerDailyDocument.relativePath {
            var lines = plannerDailyDocument.body.components(separatedBy: "\n")
            guard lines.indices.contains(lineIndex) else { return }
            lines[lineIndex] = transform(lines[lineIndex])
            plannerDailyDocument.body = lines.joined(separator: "\n")
            _ = writeFile(relativePath: relativePath, content: plannerDailyDocument.serialize())
            refreshVaultIndex()
            return
        }

        guard let raw = readFile(relativePath: relativePath) else { return }
        let fileName = (relativePath as NSString).lastPathComponent
        var doc = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relativePath, raw: raw)
        var lines = doc.body.components(separatedBy: "\n")
        guard lines.indices.contains(lineIndex) else { return }
        lines[lineIndex] = transform(lines[lineIndex])
        doc.body = lines.joined(separator: "\n")
        _ = writeFile(relativePath: relativePath, content: doc.serialize())

        // Update in-memory baseRecords immediately
        if let idx = baseRecords.firstIndex(where: { $0.relativePath == relativePath }) {
            let old = baseRecords[idx]
            baseRecords[idx] = ObsidianBaseRecord(
                relativePath: old.relativePath,
                fileName: old.fileName,
                title: old.title,
                folder: old.folder,
                modifiedAt: Date(),
                properties: old.properties,
                tags: old.tags,
                body: doc.body
            )
        }
        recomputeScheduledBlocks()
        recomputeReferencesForActiveNote()
    }

    // MARK: - Coordinated File I/O

    private func fileExists(relativePath: String) -> Bool {
        withVaultURL { root in
            FileManager.default.fileExists(atPath: root.appendingPathComponent(relativePath).path)
        } ?? false
    }

    private func readFile(relativePath: String) -> String? {
        withVaultURL { root in
            let fileURL = root.appendingPathComponent(relativePath)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
            var result: String? = nil
            let coordinator = NSFileCoordinator()
            var err: NSError?
            coordinator.coordinate(readingItemAt: fileURL, options: [], error: &err) { coordinatedURL in
                result = try? String(contentsOf: coordinatedURL, encoding: .utf8)
            }
            return result
        } ?? nil
    }

    @discardableResult
    private func writeFile(relativePath: String, content: String) -> Bool {
        withVaultURL { root in
            let fileURL = root.appendingPathComponent(relativePath)
            let parent = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            var ok = false
            let coordinator = NSFileCoordinator()
            var err: NSError?
            coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &err) { coordinatedURL in
                do {
                    try content.write(to: coordinatedURL, atomically: true, encoding: .utf8)
                    ok = true
                } catch {
                    ok = false
                }
            }
            return ok
        } ?? false
    }
}

// MARK: - UIKit Folder Picker Wrapper (Select Obsidian Vault in iCloud Drive)

struct ObsidianFolderPicker: UIViewControllerRepresentable {
    let onPickFolder: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPickFolder: onPickFolder)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPickFolder: (URL) -> Void

        init(onPickFolder: @escaping (URL) -> Void) {
            self.onPickFolder = onPickFolder
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPickFolder(url)
        }
    }
}
