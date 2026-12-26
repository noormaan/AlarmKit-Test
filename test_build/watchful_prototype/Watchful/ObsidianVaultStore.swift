import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - YAML Frontmatter Models (Obsidian Compatible)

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

                if rawVal.isEmpty {
                    // Check if following indented lines are YAML list items (`  - item`)
                    var items: [String] = []
                    var j = i + 1
                    while j < yamlLines.count {
                        let sub = yamlLines[j].trimmingCharacters(in: .whitespaces)
                        if sub.hasPrefix("- ") {
                            items.append(String(sub.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                            j += 1
                        } else if sub.isEmpty {
                            j += 1
                        } else {
                            break
                        }
                    }
                    if !items.isEmpty {
                        props.append(ObsidianYAMLProperty(key: rawKey, isList: true, listItems: items))
                        i = j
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
                    props.append(ObsidianYAMLProperty(key: rawKey, value: cleaned))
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
                    out += "\(key):\n"
                    for item in prop.listItems where !item.trimmingCharacters(in: .whitespaces).isEmpty {
                        out += "  - \(item)\n"
                    }
                } else {
                    out += "\(key): \(prop.value)\n"
                }
            }
            out += "---\n\n"
        }
        out += body
        return out
    }
}

// MARK: - Day Planner Block Model (Parsed Live from Daily Note Markdown)

struct DayPlannerBlock: Identifiable, Hashable {
    let id: String
    let lineIndex: Int
    let startMinutes: Int
    let endMinutes: Int
    let title: String
    let isCompleted: Bool
    let isCheckbox: Bool

    var formattedTimeRange: String {
        let s = Self.formatMinutes(startMinutes)
        if endMinutes > startMinutes {
            return "\(s) – \(Self.formatMinutes(endMinutes))"
        }
        return s
    }

    static func formatMinutes(_ total: Int) -> String {
        let clamped = ((total % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    /// Parses Obsidian Day Planner lines like:
    /// `- [ ] 09:00 - 10:00 Deep work`
    /// `- [x] 14:30 Meditate`
    /// `- 18:00 - 18:45 Walk`
    static func parseBlocks(from body: String) -> [DayPlannerBlock] {
        let lines = body.components(separatedBy: "\n")
        var blocks: [DayPlannerBlock] = []

        // Regex: optional bullet (- / *), optional checkbox ([ ] / [x]), start HH:mm, optional - HH:mm, title
        let pattern = #"^\s*(?:[-*]\s+)?(?:\[([ xX])\]\s+)?(\d{1,2}):(\d{2})(?:\s*[-–]\s*(\d{1,2}):(\d{2}))?\s+(.+?)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for (idx, line) in lines.enumerated() {
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: nsRange) else { continue }

            func group(_ n: Int) -> String? {
                let r = match.range(at: n)
                guard r.location != NSNotFound, let swiftRange = Range(r, in: line) else { return nil }
                return String(line[swiftRange])
            }

            guard let shStr = group(2), let smStr = group(3),
                  let sh = Int(shStr), let sm = Int(smStr),
                  (0...23).contains(sh), (0...59).contains(sm),
                  let title = group(6), !title.isEmpty else {
                continue
            }

            let startMins = sh * 60 + sm
            var endMins = min(1439, startMins + 30)
            if let ehStr = group(4), let emStr = group(5),
               let eh = Int(ehStr), let em = Int(emStr),
               (0...23).contains(eh), (0...59).contains(em) {
                let parsedEnd = eh * 60 + em
                if parsedEnd > startMins {
                    endMins = parsedEnd
                }
            }

            let checkMark = group(1)
            let isCheckbox = checkMark != nil
            let isCompleted = (checkMark?.lowercased() == "x")

            blocks.append(
                DayPlannerBlock(
                    id: "\(idx)-\(startMins)-\(title)",
                    lineIndex: idx,
                    startMinutes: startMins,
                    endMinutes: endMins,
                    title: title,
                    isCompleted: isCompleted,
                    isCheckbox: isCheckbox
                )
            )
        }

        return blocks.sorted { $0.startMinutes < $1.startMinutes }
    }
}

// MARK: - Obsidian Bases Record (YAML File Database Row)

struct ObsidianBaseRecord: Identifiable, Hashable {
    var id: String { relativePath }
    let relativePath: String
    let fileName: String
    let title: String
    let folder: String
    let modifiedAt: Date
    let properties: [String: String]
    let tags: [String]
}

// MARK: - Obsidian Vault Store (iCloud Drive Security-Scoped Bookmark + Local Fallback)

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

    @Published var currentDate: Date = Date()
    @Published var document: ObsidianNoteDocument = ObsidianNoteDocument(
        fileName: "",
        relativePath: "",
        properties: [],
        body: ""
    )
    @Published var markdownFiles: [String] = []
    @Published var vaultFolders: [String] = [""]
    @Published var baseRecords: [ObsidianBaseRecord] = []
    @Published var statusMessage: String? = nil
    @Published var lastSavedAt: Date? = nil

    private var saveTask: Task<Void, Never>?

    private init() {
        self.dailyNotesFolder = UserDefaults.standard.string(forKey: Keys.dailyNotesFolder) ?? ""
        self.templateRelativePath = UserDefaults.standard.string(forKey: Keys.templatePath) ?? ""
        self.vaultDisplayName = UserDefaults.standard.string(forKey: Keys.vaultDisplayName) ?? "Local Vault"
        self.isConnectedToExternalVault = UserDefaults.standard.data(forKey: Keys.vaultBookmark) != nil

        refreshVaultIndex()
        loadDailyNote(for: Date())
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
            loadDailyNote(for: currentDate)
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
        loadDailyNote(for: currentDate)
    }

    // MARK: - Indexing Vault (.md files & folders)

    func refreshVaultIndex() {
        var foundFiles: [String] = []
        var foundFolders: Set<String> = [""]
        var records: [ObsidianBaseRecord] = []

        _ = withVaultURL { root in
            let fm = FileManager.default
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
                        if prop.key.lowercased() == "tags" || prop.key.lowercased() == "tag" {
                            if prop.isList {
                                tags.append(contentsOf: prop.listItems)
                            } else if !prop.value.isEmpty {
                                tags.append(contentsOf: prop.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
                            }
                        } else {
                            propDict[prop.key] = prop.isList ? prop.listItems.joined(separator: ", ") : prop.value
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
                            tags: tags
                        )
                    )
                }
            }
        }

        markdownFiles = foundFiles.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        vaultFolders = foundFolders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        baseRecords = records.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    var allBaseTags: [String] {
        Array(Set(baseRecords.flatMap { $0.tags })).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var allBasePropertyKeys: [String] {
        Array(Set(baseRecords.flatMap { $0.properties.keys })).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func updateBaseProperty(relativePath: String, key: String, value: String) {
        guard let raw = readFile(relativePath: relativePath) else { return }
        let fileName = (relativePath as NSString).lastPathComponent
        var doc = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relativePath, raw: raw)
        if let idx = doc.properties.firstIndex(where: { $0.key == key }) {
            doc.properties[idx].isList = false
            doc.properties[idx].value = value
        } else {
            doc.properties.append(ObsidianYAMLProperty(key: key, value: value))
        }
        _ = writeFile(relativePath: relativePath, content: doc.serialize())
        if document.relativePath == relativePath {
            document = doc
        }
        refreshVaultIndex()
    }

    /// Suggested template candidates (prioritizing files in a Templates folder).
    var templateCandidates: [String] {
        let templatesFirst = markdownFiles.filter { $0.localizedCaseInsensitiveContains("template") }
        let others = markdownFiles.filter { !$0.localizedCaseInsensitiveContains("template") }
        return templatesFirst + others
    }

    // MARK: - Daily Note Loading, Template Expansion & Saving

    private static let dailyDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func dailyNoteRelativePath(for date: Date) -> String {
        let name = "\(Self.dailyDateFormatter.string(from: date)).md"
        let folder = dailyNotesFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return folder.isEmpty ? name : "\(folder)/\(name)"
    }

    func loadDailyNote(for date: Date) {
        currentDate = date
        let relPath = dailyNoteRelativePath(for: date)
        let fileName = (relPath as NSString).lastPathComponent

        if let raw = readFile(relativePath: relPath) {
            document = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relPath, raw: raw)
            return
        }

        // Create from selected template (or clean Obsidian default daily note)
        let generatedRaw = buildDailyNoteFromTemplate(for: date, title: fileName.replacingOccurrences(of: ".md", with: ""))
        document = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relPath, raw: generatedRaw)
        saveCurrentNoteImmediately()
        refreshVaultIndex()
    }

    func openNote(relativePath: String) {
        let fileName = (relativePath as NSString).lastPathComponent
        let raw = readFile(relativePath: relativePath) ?? ""
        document = ObsidianNoteDocument.parse(fileName: fileName, relativePath: relativePath, raw: raw)
    }

    func applySelectedTemplateToCurrentNote() {
        let title = document.fileName.replacingOccurrences(of: ".md", with: "")
        let raw = buildDailyNoteFromTemplate(for: currentDate, title: title)
        document = ObsidianNoteDocument.parse(fileName: document.fileName, relativePath: document.relativePath, raw: raw)
        saveCurrentNoteImmediately()
    }

    private func buildDailyNoteFromTemplate(for date: Date, title: String) -> String {
        let dateStr = Self.dailyDateFormatter.string(from: date)
        let timeStr = Self.timeFormatter.string(from: Date())

        if !templateRelativePath.isEmpty, let tpl = readFile(relativePath: templateRelativePath) {
            return tpl
                .replacingOccurrences(of: "{{date}}", with: dateStr)
                .replacingOccurrences(of: "{{title}}", with: title)
                .replacingOccurrences(of: "{{time}}", with: timeStr)
                .replacingOccurrences(of: "{{date:YYYY-MM-DD}}", with: dateStr)
        }

        return """
        ---
        date: \(dateStr)
        tags:
          - daily
        ---

        - [ ] 09:00 - 09:30 Morning Zazen
        """
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            self?.saveCurrentNoteImmediately()
        }
    }

    func saveCurrentNoteImmediately() {
        guard !document.relativePath.isEmpty else { return }
        let serialized = document.serialize()
        if writeFile(relativePath: document.relativePath, content: serialized) {
            lastSavedAt = Date()
        }
    }

    // MARK: - Day Planner Two-Way Editing Helpers

    var parsedDayPlannerBlocks: [DayPlannerBlock] {
        DayPlannerBlock.parseBlocks(from: document.body)
    }

    func togglePlannerBlock(_ block: DayPlannerBlock) {
        var lines = document.body.components(separatedBy: "\n")
        guard lines.indices.contains(block.lineIndex) else { return }
        let line = lines[block.lineIndex]
        if block.isCompleted {
            lines[block.lineIndex] = line.replacingOccurrences(of: "[x]", with: "[ ]", options: .caseInsensitive)
        } else if block.isCheckbox {
            lines[block.lineIndex] = line.replacingOccurrences(of: "[ ]", with: "[x]")
        }
        document.body = lines.joined(separator: "\n")
        saveCurrentNoteImmediately()
    }

    func appendTimeBlock(startMinutes: Int, endMinutes: Int, title: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let line = "- [ ] \(DayPlannerBlock.formatMinutes(startMinutes)) - \(DayPlannerBlock.formatMinutes(endMinutes)) \(cleanTitle)"
        if document.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.body = line
        } else {
            document.body += "\n\(line)"
        }
        saveCurrentNoteImmediately()
    }

    // MARK: - Coordinated File I/O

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
