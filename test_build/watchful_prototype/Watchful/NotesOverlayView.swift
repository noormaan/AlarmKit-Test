import SwiftUI
import UIKit

// MARK: - Precompiled Markdown Regexes (Zero Compilation During Rendering)

private enum MarkdownLineRegex {
    static let scheduleHeading = try? NSRegularExpression(pattern: #"^#{1,3}\s+schedule\s*$"#, options: [.caseInsensitive])
    static let anyHeading = try? NSRegularExpression(pattern: #"^#{1,3}\s+"#)
    static let taskLine = try? NSRegularExpression(pattern: #"^\s*[-*]\s+\[([ xX])\]\s*(.*)$"#)
    static let leadingTime = try? NSRegularExpression(pattern: #"^((?:\d{1,2}-\d{1,2}-\d{4}\s+)?\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?)(?:\s+|$)"#)
    static let dashSpaces = try? NSRegularExpression(pattern: #"\s*[-–]\s*"#)
    static let wikilink = try? NSRegularExpression(pattern: #"\[\[([^\]]+)\]\]"#)
    static let emptyCheckbox = try? NSRegularExpression(pattern: #"^\s*[-*]\s+\[[ xX]\]\s+$"#)
    static let checkboxPrefix = try? NSRegularExpression(pattern: #"^\s*[-*]\s+\[[ xX]\]\s+"#)
    static let bulletPrefix = try? NSRegularExpression(pattern: #"^\s*[-*]\s+"#)

    static func matches(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) != nil
    }
}

// MARK: - ManageMe v2 Standalone App View (Elastic 2-Block Planner + Obsidian Note + Bottom Nav)

struct ManageMeAppView: View {
    let onReturnToLauncher: () -> Void

    @StateObject private var vault = ObsidianVaultStore.shared
    @StateObject private var plannerAlarms = DayPlannerAlarmManager.shared

    // Elastic 2-block focus
    enum FocusBlock { case planner, note }
    @State private var focusedBlock: FocusBlock = .planner

    // Planner coordination signals (actual zoom/clock state lives inside isolated ManageMePlannerCardView)
    @State private var snapTrigger: Int = 0
    @State private var zoomCommandFactor: CGFloat = 1.0
    @State private var zoomCommandTrigger: Int = 0
    @State private var alarmSyncTask: Task<Void, Never>? = nil

    // Note & Properties state
    @State private var propertiesOpen: Bool = false
    @State private var baseExpanded: [ManageMeBaseKind: Bool] = ManageMeFoldPersistence.loadBaseExpanded()
    @State private var foldedLinesByNote: [String: Set<Int>] = ManageMeFoldPersistence.loadFoldedLines()
    @State private var editingLineIndex: Int? = nil
    @State private var activeLineBuffer: String = ""
    @State private var draftNoteTitle: String = ""
    @FocusState private var isTitleFocused: Bool

    // Inline "+ Property" draft state
    @State private var isAddingProperty: Bool = false
    @State private var draftPropertyKey: String = ""
    @FocusState private var isDraftPropKeyFocused: Bool
    @State private var newlyAddedPropID: UUID? = nil

    // Bottom Navigation Bar mode (Normal | Search | Command Palette | Delete Property Picker)
    enum NavPaletteMode { case normal, search, command, deleteProperty }
    @State private var navMode: NavPaletteMode = .normal
    @State private var navQuery: String = ""
    @FocusState private var isNavInputFocused: Bool

    // Top-right ManageMe Menu Sheet & iCloud Folder Picker
    @State private var showMenuSheet: Bool = false
    @State private var showFolderPicker: Bool = false

    private var isViewingTodayDate: Bool {
        ObsidianDateHelper.dateKey(for: vault.currentDate) == ObsidianDateHelper.dateKey(for: Date())
    }

    private var isActivelyEditingNote: Bool {
        editingLineIndex != nil || isTitleFocused || isAddingProperty || navMode != .normal
    }

    var body: some View {
        ZStack {
            Color.keisakuBackground.ignoresSafeArea()

            VStack(spacing: KeisakuStyle.cardGap) {
                topBar

                GeometryReader { geo in
                    let collapsePlanner = (focusedBlock == .note && isActivelyEditingNote)
                    let effectiveGap: CGFloat = collapsePlanner ? 0 : KeisakuStyle.cardGap
                    let availH = max(240, geo.size.height - effectiveGap)
                    let plannerH: CGFloat = collapsePlanner ? 0 : (focusedBlock == .planner ? availH * 0.72 : availH * 0.28)
                    let noteH = availH - plannerH

                    VStack(spacing: effectiveGap) {
                        ManageMePlannerCardView(
                            blocks: vault.cachedScheduledBlocks,
                            isPlannerFocused: focusedBlock == .planner,
                            isCollapsed: collapsePlanner,
                            snapTrigger: snapTrigger,
                            zoomCommandFactor: zoomCommandFactor,
                            zoomCommandTrigger: zoomCommandTrigger,
                            onFocusPlanner: { focusBlock(.planner) },
                            onDoubleTapOpenSource: { relPath in
                                exitNavMode()
                                vault.openNote(relativePath: relPath)
                                focusBlock(.note)
                            },
                            onToggleComplete: { block in
                                vault.togglePlannerBlock(block)
                            },
                            onCommitTimeChange: { block, newStart, newEnd in
                                vault.updateBlockTime(block, newStartMinutes: newStart, newEndMinutes: newEnd)
                            }
                        )
                        .frame(height: plannerH)
                        .opacity(collapsePlanner ? 0 : 1)
                        .clipped()

                        noteCard
                            .frame(height: noteH)
                    }
                    .animation(.easeInOut(duration: 0.30), value: focusedBlock)
                    .animation(.easeInOut(duration: 0.28), value: collapsePlanner)
                }

                bottomNavBar
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showMenuSheet) {
            ManageMeMenuSheet(
                vault: vault,
                plannerAlarms: plannerAlarms,
                onPickVaultFolder: {
                    showMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showFolderPicker = true
                    }
                },
                onReturnToLauncher: {
                    showMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        onReturnToLauncher()
                    }
                }
            )
        }
        .sheet(isPresented: $showFolderPicker) {
            ObsidianFolderPicker { url in
                vault.connectVaultFolder(url: url)
            }
        }
        .onAppear {
            draftNoteTitle = vault.document.displayTitle
            snapTrigger += 1
            scheduleDebouncedAlarmSync()
        }
        .onChange(of: vault.document.relativePath) { _, _ in
            draftNoteTitle = vault.document.displayTitle
            editingLineIndex = nil
            isAddingProperty = false
        }
        .onChange(of: vault.cachedScheduledBlocks) { _, _ in
            scheduleDebouncedAlarmSync()
        }
        .onChange(of: vault.currentDate) { _, _ in
            scheduleDebouncedAlarmSync()
        }
    }

    // MARK: - Top Bar (Date Navigation + Conditional Today Pill + Menu)

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    stepPlannerDate(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .light))
                        .foregroundStyle(Color.keisakuSub)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.keisakuSub.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth))
                }
                .buttonStyle(.plain)

                Button {
                    exitNavMode()
                    vault.jumpToCurrentPlannerDailyNote()
                    focusBlock(.note)
                } label: {
                    Text(ObsidianDateHelper.formatDMY(vault.currentDate))
                        .font(.custom("Nunito-Light", size: 18))
                        .monospacedDigit()
                        .foregroundStyle(Color.keisakuText)
                }
                .buttonStyle(.plain)

                Button {
                    stepPlannerDate(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .light))
                        .foregroundStyle(Color.keisakuSub)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.keisakuSub.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(spacing: 8) {
                if !isViewingTodayDate {
                    Button {
                        exitNavMode()
                        vault.jumpToToday()
                        snapTrigger += 1
                    } label: {
                        Text("Today")
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(Color.keisakuSub)
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.keisakuSub.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showMenuSheet = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Color.keisakuSub)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.keisakuSub.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 30)
    }

    // MARK: - Bottom Block: Obsidian Note Area (Live Preview + Inline Properties + Schedule + 5 Bases / Search & Command Lists)

    private var noteCard: some View {
        VStack(spacing: 0) {
            if navMode != .normal {
                paletteListView
            } else {
                noteHeaderBar

                if propertiesOpen {
                    propertiesDrawer
                }

                ZStack(alignment: .top) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            noteLivePreviewLines()

                            if vault.isViewingDailyNote {
                                basesSection
                            }

                            // Tappable bottom breathing room to append/edit a new line
                            Color.clear
                                .frame(height: 36)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    focusBlock(.note)
                                    appendAndEditLine("")
                                }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                        .padding(.bottom, 24)
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        TapGesture().onEnded {
                            if focusedBlock != .note {
                                focusBlock(.note)
                            }
                        }
                    )

                    // Matching 20pt top & bottom fade on Note scroll edges
                    VStack {
                        LinearGradient(
                            colors: [Color.keisakuCard, Color.keisakuCard.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 20)
                        .allowsHitTesting(false)

                        Spacer()

                        LinearGradient(
                            colors: [Color.keisakuCard.opacity(0), Color.keisakuCard],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 20)
                        .allowsHitTesting(false)
                    }

                    // Floating property selector stretching freely beyond the property divider
                    if propertiesOpen && isAddingProperty {
                        floatingPropertySuggestions
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .zIndex(30)
                    }
                }

                if focusedBlock == .note && editingLineIndex != nil {
                    obsidianFormattingToolbar
                }
            }
        }
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous))
        .overlay {
            if focusedBlock != .note {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        focusBlock(.note)
                    }
            }
        }
    }

    // MARK: Note Header (Title Left + Properties Toggle Right)

    private var noteHeaderBar: some View {
        HStack(spacing: 10) {
            if vault.isViewingDailyNote {
                Text(ObsidianDateHelper.formatDMY(vault.currentDate))
                    .font(.custom("Nunito-Light", size: 15))
                    .monospacedDigit()
                    .foregroundStyle(Color.keisakuText)
                    .lineLimit(1)
            } else {
                TextField("Untitled", text: $draftNoteTitle)
                    .font(.custom("Nunito-Light", size: 15))
                    .foregroundStyle(Color.keisakuText)
                    .focused($isTitleFocused)
                    .submitLabel(.return)
                    .onSubmit {
                        vault.renameCurrentStandaloneNote(to: draftNoteTitle)
                        startEditingLine(0)
                    }
                    .onChange(of: isTitleFocused) { _, focused in
                        if focused { focusBlock(.note) }
                        else { vault.renameCurrentStandaloneNote(to: draftNoteTitle) }
                    }
            }

            Spacer(minLength: 8)

            Button {
                focusBlock(.note)
                withAnimation(.easeInOut(duration: 0.22)) {
                    propertiesOpen.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Text("Properties")
                        .font(.custom("Nunito-Light", size: 10.5))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .light))
                        .rotationEffect(.degrees(propertiesOpen ? 180 : 0))
                }
                .foregroundStyle(Color.keisakuSub)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.keisakuCardOff, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            propertiesOpen ? Color.keisakuSub.opacity(0.45) : Color.keisakuDivider,
                            lineWidth: KeisakuStyle.strokeWidth
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 11)
        .padding(.bottom, 7)
    }

    // MARK: Collapsible YAML Properties Drawer + Inline Vault-Indexed Property Picker

    private var propertiesDrawer: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach($vault.document.properties) { $prop in
                let pType = ObsidianPropertyType.infer(key: prop.key, isList: prop.isList)
                HStack(alignment: .center, spacing: 10) {
                    HStack(spacing: 6) {
                        propertyTypeIcon(pType)
                            .font(.system(size: 11, weight: .light))
                            .foregroundStyle(Color.keisakuSub.opacity(0.85))
                            .frame(width: 14)
                        Text(prop.key)
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                    }
                    .frame(width: 102, alignment: .leading)

                    if prop.isList {
                        InlinePropertyListEditor(
                            placeholder: "",
                            items: $prop.listItems,
                            autoFocus: newlyAddedPropID == prop.id,
                            onTapWikilink: { target in
                                exitNavMode()
                                vault.openWikilink(target)
                                focusBlock(.note)
                            },
                            onChange: {
                                vault.scheduleSave()
                            }
                        )
                    } else {
                        InlinePropertyValueField(
                            placeholder: pType == .date ? "DD-MM-YYYY" : "",
                            text: pType == .date
                                ? Binding(
                                    get: { ObsidianDateHelper.displayDMY(prop.value) },
                                    set: { prop.value = $0 }
                                )
                                : $prop.value,
                            autoFocus: newlyAddedPropID == prop.id,
                            onTapWikilink: { target in
                                exitNavMode()
                                vault.openWikilink(target)
                                focusBlock(.note)
                            },
                            onChange: {
                                vault.scheduleSave()
                            }
                        )
                    }
                }
            }

            if isAddingProperty {
                inlineNewPropertyInputRow
            }

            Button {
                isAddingProperty = true
                draftPropertyKey = ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isDraftPropKeyFocused = true
                }
            } label: {
                Text("+ Property")
                    .font(.custom("Nunito-Light", size: 11))
                    .foregroundStyle(Color.keisakuSub)
                    .padding(.top, 2)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.keisakuDivider).frame(height: 1)
        }
    }

    private var inlineNewPropertyInputRow: some View {
        let q = draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let available = vault.knownProperties(excluding: vault.document.properties)
        let filtered = available.filter { q.isEmpty || $0.key.lowercased().contains(q) }

        return HStack(spacing: 10) {
            TextField("property…", text: $draftPropertyKey)
                .font(.custom("Nunito-Light", size: 12))
                .foregroundStyle(Color.keisakuText)
                .tint(Color.keisakuAccent)
                .focused($isDraftPropKeyFocused)
                .padding(.vertical, 3)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.keisakuAccent.opacity(0.6)).frame(height: 1)
                }
                .onSubmit {
                    let chosen = filtered.first?.key ?? draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    commitNewProperty(key: chosen)
                }

            Button {
                isAddingProperty = false
                draftPropertyKey = ""
                isDraftPropKeyFocused = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .light))
                    .foregroundStyle(Color.keisakuSub)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
        }
    }

    private var floatingPropertySuggestions: some View {
        let q = draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let available = vault.knownProperties(excluding: vault.document.properties)
        let filtered = available.filter { q.isEmpty || $0.key.lowercased().contains(q) }

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 2) {
                if filtered.isEmpty && !q.isEmpty {
                    let customKey = draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    let inferred = ObsidianPropertyType.infer(key: customKey)
                    Button {
                        commitNewProperty(key: customKey)
                    } label: {
                        HStack(spacing: 8) {
                            propertyTypeIcon(inferred)
                                .font(.system(size: 12, weight: .light))
                                .foregroundStyle(Color.keisakuAccent)
                                .frame(width: 16)
                            Text("+ \"\(customKey)\"")
                                .font(.custom("Nunito-Light", size: 13))
                                .foregroundStyle(Color.keisakuAccent)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.keisakuAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, entry in
                        Button {
                            commitNewProperty(key: entry.key)
                        } label: {
                            HStack(spacing: 8) {
                                propertyTypeIcon(entry.type)
                                    .font(.system(size: 12, weight: .light))
                                    .foregroundStyle(idx == 0 ? Color.keisakuAccent : Color.keisakuSub)
                                    .frame(width: 16)
                                Text(entry.key)
                                    .font(.custom("Nunito-Light", size: 13))
                                    .foregroundStyle(idx == 0 ? Color.keisakuAccent : Color.keisakuText)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                idx == 0 ? Color.keisakuAccent.opacity(0.09) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 9)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: 220, alignment: .top)
        .background(Color(red: 22/255, green: 22/255, blue: 25/255), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .shadow(color: Color.black.opacity(0.55), radius: 16, y: 8)
    }

    private func commitNewProperty(key: String) {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        isAddingProperty = false
        draftPropertyKey = ""
        guard !clean.isEmpty else { return }
        let lower = clean.lowercased()
        let isList = (lower == "tags" || lower == "aliases" || lower == "cssclasses")
        vault.recordUndoSnapshot()
        let prop = ObsidianYAMLProperty(key: clean, value: "", isList: isList, listItems: [])
        vault.document.properties.append(prop)
        newlyAddedPropID = prop.id
        vault.scheduleSave()
    }

    private func deleteProperty(at idx: Int) {
        guard vault.document.properties.indices.contains(idx) else { return }
        vault.recordUndoSnapshot()
        vault.document.properties.remove(at: idx)
        vault.saveCurrentNoteImmediately()
    }

    private func propertyTypeIcon(_ type: ObsidianPropertyType) -> Image {
        switch type {
        case .aliases: return Image(systemName: "arrow.turn.down.right")
        case .tags: return Image(systemName: "tag")
        case .list: return Image(systemName: "list.bullet")
        case .date: return Image(systemName: "calendar")
        case .text: return Image(systemName: "text.alignleft")
        }
    }

    // MARK: Per-Line Live Preview Markdown (Universal Heading & Indented-Child Folding)

    private struct VisibleMarkdownLine: Identifiable {
        let id: Int
        let text: String
        let hasChildren: Bool
        let isFolded: Bool
        let indentPx: CGFloat
    }

    private func indentLevel(_ line: String) -> Int {
        var spaces = 0
        for ch in line {
            if ch == " " { spaces += 1 }
            else if ch == "\t" { spaces += 2 }
            else { break }
        }
        return spaces
    }

    private func headingLevel(_ line: String) -> Int? {
        if line.hasPrefix("### ") { return 3 }
        if line.hasPrefix("## ") { return 2 }
        if line.hasPrefix("# ") { return 1 }
        return nil
    }

    private func foldEndIndex(in lines: [String], at idx: Int) -> Int? {
        let line = lines[idx]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // 1. Heading folds everything until next heading of same or higher level
        if let level = headingLevel(line) {
            var lastNonEmpty = -1
            for j in (idx + 1)..<lines.count {
                if let nextLevel = headingLevel(lines[j]), nextLevel <= level { break }
                if !lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
                    lastNonEmpty = j
                }
            }
            return lastNonEmpty > idx ? lastNonEmpty : nil
        }

        // 2. Any parent line with indented/tabbed lines directly below it
        let baseIndent = indentLevel(line)
        var lastChild = -1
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
        return lastChild > idx ? lastChild : nil
    }

    private func currentNoteFoldedSet(lines: [String]) -> Set<Int> {
        let key = vault.document.relativePath
        if let existing = foldedLinesByNote[key] {
            return existing
        }
        // Default: fold "## Schedule" on daily notes
        if vault.isViewingDailyNote {
            var initial = Set<Int>()
            for (i, line) in lines.enumerated() {
                if MarkdownLineRegex.matches(MarkdownLineRegex.scheduleHeading, in: line.trimmingCharacters(in: .whitespaces)) {
                    initial.insert(i)
                }
            }
            return initial
        }
        return []
    }

    private func toggleFold(at lineIndex: Int) {
        let key = vault.document.relativePath
        let lines = vault.document.body.components(separatedBy: "\n")
        var set = currentNoteFoldedSet(lines: lines)
        if set.contains(lineIndex) {
            set.remove(lineIndex)
        } else {
            set.insert(lineIndex)
        }
        foldedLinesByNote[key] = set
        ManageMeFoldPersistence.saveFoldedLines(foldedLinesByNote)
    }

    private func setScheduleFolded(_ folded: Bool) {
        let key = vault.document.relativePath
        let lines = vault.document.body.components(separatedBy: "\n")
        var set = currentNoteFoldedSet(lines: lines)
        for (i, line) in lines.enumerated() {
            if MarkdownLineRegex.matches(MarkdownLineRegex.scheduleHeading, in: line.trimmingCharacters(in: .whitespaces)) {
                if folded { set.insert(i) } else { set.remove(i) }
            }
        }
        foldedLinesByNote[key] = set
        ManageMeFoldPersistence.saveFoldedLines(foldedLinesByNote)
    }

    private func visibleMarkdownLines() -> [VisibleMarkdownLine] {
        let lines = vault.document.body.components(separatedBy: "\n")
        let foldedSet = currentNoteFoldedSet(lines: lines)
        var visible: [VisibleMarkdownLine] = []
        var hiddenUntil = -1

        for (idx, line) in lines.enumerated() {
            if idx <= hiddenUntil && idx != editingLineIndex { continue }
            let endIdx = foldEndIndex(in: lines, at: idx)
            let hasChildren = endIdx != nil
            let isFolded = hasChildren && foldedSet.contains(idx)
            if isFolded, let endIdx {
                hiddenUntil = max(hiddenUntil, endIdx)
            }
            let indent = min(48, CGFloat(indentLevel(line)) * 8)
            visible.append(VisibleMarkdownLine(id: idx, text: line, hasChildren: hasChildren, isFolded: isFolded, indentPx: indent))
        }
        return visible
    }

    @ViewBuilder
    private func noteLivePreviewLines() -> some View {
        let items = visibleMarkdownLines()
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                if editingLineIndex == item.id {
                    InlineMarkdownLineEditor(
                        text: $activeLineBuffer,
                        onFlush: { latest in
                            commitActiveLineBuffer(at: item.id, text: latest, saveImmediately: false)
                        },
                        onSubmitNewLine: { latest in
                            commitActiveLineBuffer(at: item.id, text: latest, saveImmediately: false)
                            insertNewLineAfter(item.id)
                        },
                        onEndEditing: { latest in
                            commitActiveLineBuffer(at: item.id, text: latest, saveImmediately: true)
                            if editingLineIndex == item.id {
                                editingLineIndex = nil
                            }
                        }
                    )
                } else {
                    renderedMarkdownRow(item: item)
                }
            }
        }
    }

    @ViewBuilder
    private func renderedMarkdownRow(item: VisibleMarkdownLine) -> some View {
        let line = item.text
        let lineIndex = item.id
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let onTapRow: () -> Void = {
            if item.hasChildren {
                withAnimation(.easeInOut(duration: 0.18)) {
                    toggleFold(at: lineIndex)
                }
            } else {
                startEditingLine(lineIndex)
            }
        }

        if trimmed.isEmpty {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 10)
                .contentShape(Rectangle())
                .onTapGesture { startEditingLine(lineIndex) }
        } else if let heading = parseHeading(line) {
            inlineFormattedLineView(
                heading.text,
                fontSize: heading.fontSize,
                color: heading.color,
                showTrailingFoldArrow: item.isFolded,
                lineIndex: lineIndex,
                onTapText: onTapRow
            )
            .padding(.top, 3)
            .onLongPressGesture(minimumDuration: 0.28) {
                if item.hasChildren { startEditingLine(lineIndex) }
            }
        } else if let task = parseTaskLine(line) {
            HStack(alignment: .top, spacing: 10) {
                // Checkbox circle ONLY toggles [ ] / [x] (filled accent circle + dark checkmark when checked)
                Button {
                    toggleLineCheckbox(at: lineIndex, currentlyDone: task.isDone)
                } label: {
                    ZStack {
                        if task.isDone {
                            Circle()
                                .fill(Color.keisakuAccent)
                                .frame(width: 16, height: 16)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.keisakuCard)
                        } else {
                            Circle()
                                .strokeBorder(Color.keisakuSub.opacity(0.6), lineWidth: 1.2)
                                .frame(width: 16, height: 16)
                        }
                    }
                    .frame(width: 16, height: 16)
                    .padding(.top, 2)
                    .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain)

                inlineFormattedLineView(
                    task.text,
                    fontSize: 14,
                    color: task.isDone ? Color.keisakuSub : Color.keisakuText,
                    strikethrough: task.isDone,
                    showTrailingFoldArrow: item.isFolded,
                    lineIndex: lineIndex,
                    onTapText: onTapRow
                )
                .onLongPressGesture(minimumDuration: 0.28) {
                    if item.hasChildren { startEditingLine(lineIndex) }
                }
            }
            .padding(.leading, item.indentPx)
        } else if trimmed == ">" || trimmed.hasPrefix("> ") {
            let quoteText = trimmed.count > 2 ? String(trimmed.dropFirst(2)) : ""
            HStack(spacing: 10) {
                Rectangle()
                    .fill(Color.keisakuAccent)
                    .frame(width: 1.5)
                inlineFormattedLineView(
                    quoteText,
                    fontSize: 13.5,
                    color: Color.keisakuSub,
                    italic: true,
                    showTrailingFoldArrow: item.isFolded,
                    lineIndex: lineIndex,
                    onTapText: onTapRow
                )
            }
            .padding(.leading, item.indentPx)
            .onLongPressGesture(minimumDuration: 0.28) {
                if item.hasChildren { startEditingLine(lineIndex) }
            }
        } else if trimmed == "-" || trimmed == "*" || trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            let bulletText = trimmed.count > 2 ? String(trimmed.dropFirst(2)) : ""
            HStack(alignment: .top, spacing: 10) {
                // Centered inside exact 16x16 leading column so bullet dot & text align dead-on with checkboxes
                ZStack {
                    Circle()
                        .fill(Color.keisakuSub.opacity(0.85))
                        .frame(width: 4.5, height: 4.5)
                }
                .frame(width: 16, height: 16)
                .padding(.top, 2)

                inlineFormattedLineView(
                    bulletText,
                    fontSize: 14,
                    color: Color.keisakuText,
                    showTrailingFoldArrow: item.isFolded,
                    lineIndex: lineIndex,
                    onTapText: onTapRow
                )
            }
            .padding(.leading, item.indentPx)
            .onLongPressGesture(minimumDuration: 0.28) {
                if item.hasChildren { startEditingLine(lineIndex) }
            }
        } else {
            inlineFormattedLineView(
                line.trimmingCharacters(in: .whitespaces),
                fontSize: 14,
                color: Color.keisakuText,
                showTrailingFoldArrow: item.isFolded,
                lineIndex: lineIndex,
                onTapText: onTapRow
            )
            .padding(.leading, item.indentPx)
            .onLongPressGesture(minimumDuration: 0.28) {
                if item.hasChildren { startEditingLine(lineIndex) }
            }
        }
    }

    /// Renders time badge, [[wikilinks]] (tap to open, long-press to edit line), trailing fold arrow when collapsed, and styled text.
    @ViewBuilder
    private func inlineFormattedLineView(
        _ raw: String,
        fontSize: CGFloat,
        color: Color,
        strikethrough: Bool = false,
        italic: Bool = false,
        showTrailingFoldArrow: Bool = false,
        lineIndex: Int,
        onTapText: @escaping () -> Void
    ) -> some View {
        let (timeToken, remainder) = extractLeadingTimeToken(raw)
        let segments = splitWikilinkSegments(remainder)

        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let timeToken {
                Text(timeToken)
                    .font(.custom("Nunito-Light", size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Color.keisakuAccent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.keisakuAccent.opacity(0.08), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.keisakuAccent.opacity(0.35), lineWidth: KeisakuStyle.strokeWidth))
                    .onTapGesture { onTapText() }
            }

            if segments.count == 1 && !segments[0].isWikilink {
                HStack(alignment: .center, spacing: 6) {
                    Text(segments[0].display)
                        .font(.custom("Nunito-Light", size: fontSize))
                        .italic(italic)
                        .strikethrough(strikethrough, color: Color.keisakuSub)
                        .foregroundStyle(color)
                    if showTrailingFoldArrow {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(Color.keisakuAccent.opacity(0.88))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { onTapText() }
            } else {
                WrappingInlineRow(
                    segments: segments,
                    fontSize: fontSize,
                    color: color,
                    strikethrough: strikethrough,
                    italic: italic,
                    showTrailingFoldArrow: showTrailingFoldArrow
                ) { target in
                    exitNavMode()
                    vault.openWikilink(target)
                    focusBlock(.note)
                } onHoldWikilink: {
                    startEditingLine(lineIndex)
                } onTapPlainText: {
                    onTapText()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 5 Individually Collapsible Bases below Note Content (Inside Daily Note)

    private var basesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(ManageMeBaseKind.allCases) { base in
                let rows = vault.records(for: base)
                let isOpen = baseExpanded[base] ?? base.defaultExpanded

                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        focusBlock(.note)
                        withAnimation(.easeInOut(duration: 0.22)) {
                            baseExpanded[base] = !isOpen
                            ManageMeFoldPersistence.saveBaseExpanded(baseExpanded)
                        }
                    } label: {
                        HStack {
                            HStack(spacing: 6) {
                                Text(base.title)
                                    .font(.custom("Nunito-Light", size: 12.5))
                                    .foregroundStyle(Color.keisakuText)
                                Text("\(rows.count)")
                                    .font(.custom("Nunito-Light", size: 10))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.keisakuSub)
                            }
                            Spacer()
                            HStack(spacing: 7) {
                                Text(base.rightColumnLabel)
                                    .font(.custom("Nunito-Light", size: 10))
                                    .foregroundStyle(Color.keisakuSub.opacity(0.7))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .light))
                                    .foregroundStyle(isOpen ? Color.keisakuAccent : Color.keisakuSub)
                                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isOpen {
                        VStack(spacing: 0) {
                            if rows.isEmpty {
                                Text("No items")
                                    .font(.custom("Nunito-Light", size: 11.5))
                                    .foregroundStyle(Color.keisakuSub.opacity(0.55))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                            } else {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, record in
                                    Button {
                                        exitNavMode()
                                        vault.openNote(relativePath: record.relativePath)
                                        focusBlock(.note)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(record.title)
                                                .font(.custom("Nunito-Light", size: 13))
                                                .foregroundStyle(
                                                    vault.document.relativePath == record.relativePath
                                                        ? Color.keisakuAccent
                                                        : Color.keisakuText
                                                )
                                                .lineLimit(1)
                                            Spacer(minLength: 6)
                                            Text(base.rightColumnValue(for: record))
                                                .font(.custom("Nunito-Light", size: 11))
                                                .monospacedDigit()
                                                .foregroundStyle(base == .overdue ? Color.keisakuAccent : Color.keisakuSub)
                                        }
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 8.5)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if idx < rows.count - 1 {
                                        Rectangle()
                                            .fill(Color.keisakuDivider)
                                            .frame(height: 1)
                                    }
                                }
                            }
                        }
                        .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                        )
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    // MARK: Bottom Obsidian Formatting Toolbar (Uniform 17pt Vector Icons Matching HTML + Right Divider + Keyboard Collapse)

    private var obsidianFormattingToolbar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    toolbarVectorButton(.clock) {
                        let hr = Calendar.current.component(.hour, from: Date())
                        let h1 = String(format: "%02d:00", hr)
                        let h2 = String(format: "%02d:00", (hr + 1) % 24)
                        prefixActiveLine("- [ ] \(h1)-\(h2) ")
                    }
                    toolbarVectorButton(.wikilink) { appendToActiveLine("[[]]") }
                    toolbarVectorButton(.bullet) { prefixActiveLine("- ") }
                    toolbarVectorButton(.checkbox) { prefixActiveLine("- [ ] ") }
                    toolbarVectorButton(.heading) { prefixActiveLine("## ") }
                    toolbarVectorButton(.bold) { appendToActiveLine("****") }
                    toolbarVectorButton(.italic) { appendToActiveLine("**") }
                    toolbarVectorButton(.quote) { prefixActiveLine("> ") }
                }
                .padding(.leading, 12)
                .padding(.trailing, 6)
            }

            Rectangle()
                .fill(Color.keisakuDivider)
                .frame(width: 1, height: 18)
                .padding(.leading, 4)
                .padding(.trailing, 4)

            Button {
                if let idx = editingLineIndex {
                    commitActiveLineBuffer(at: idx, text: activeLineBuffer, saveImmediately: true)
                }
                editingLineIndex = nil
                isTitleFocused = false
                isAddingProperty = false
                isDraftPropKeyFocused = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            } label: {
                ManageMeToolbarVectorIcon(kind: .keyboardDismiss)
                    .frame(width: 17, height: 17)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ManageMeNavIconButtonStyle())
            .padding(.trailing, 8)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.keisakuDivider).frame(height: 1)
        }
    }

    private func toolbarVectorButton(_ kind: ManageMeToolbarIconKind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ManageMeToolbarVectorIcon(kind: kind)
                .frame(width: 17, height: 17)
                .frame(width: 34, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(ManageMeNavIconButtonStyle())
    }

    // MARK: Search Notes & Command Palette Views (Inside Note Area)

    private struct ManageMeCommand: Identifiable {
        let id: String
        let title: String
        let category: String
        let action: () -> Void
    }

    private var allCommands: [ManageMeCommand] {
        [
            ManageMeCommand(id: "undo", title: "Undo", category: "Editor") {
                vault.undoCurrentNote()
                editingLineIndex = nil
            },
            ManageMeCommand(id: "redo", title: "Redo", category: "Editor") {
                vault.redoCurrentNote()
                editingLineIndex = nil
            },
            ManageMeCommand(id: "copy", title: "Copy note / active line", category: "Editor") {
                if let idx = editingLineIndex {
                    let lines = vault.document.body.components(separatedBy: "\n")
                    UIPasteboard.general.string = lines.indices.contains(idx) ? lines[idx] : vault.document.body
                } else {
                    UIPasteboard.general.string = vault.document.body
                }
            },
            ManageMeCommand(id: "cut", title: "Cut active line", category: "Editor") {
                var lines = vault.document.body.components(separatedBy: "\n")
                let targetIdx = editingLineIndex ?? (lines.count - 1)
                guard lines.indices.contains(targetIdx) else { return }
                vault.recordUndoSnapshot()
                UIPasteboard.general.string = lines[targetIdx]
                lines.remove(at: targetIdx)
                vault.document.body = lines.joined(separator: "\n")
                editingLineIndex = nil
                vault.saveCurrentNoteImmediately()
            },
            ManageMeCommand(id: "paste", title: "Paste from clipboard", category: "Editor") {
                guard let clip = UIPasteboard.general.string, !clip.isEmpty else { return }
                vault.recordUndoSnapshot()
                if let idx = editingLineIndex {
                    var lines = vault.document.body.components(separatedBy: "\n")
                    while lines.count <= idx { lines.append("") }
                    lines[idx] += clip
                    vault.document.body = lines.joined(separator: "\n")
                    activeLineBuffer = lines[idx]
                    vault.saveCurrentNoteImmediately()
                } else {
                    appendAndEditLine(clip)
                }
            },
            ManageMeCommand(id: "delete-property", title: "Delete property", category: "Note") {
                let count = vault.document.properties.count
                if count == 1 {
                    deleteProperty(at: 0)
                } else if count > 1 {
                    enterNavMode(.deleteProperty)
                }
            },
            ManageMeCommand(id: "delete-note", title: "Delete current note", category: "Note") {
                guard !vault.isViewingDailyNote else { return }
                editingLineIndex = nil
                vault.deleteCurrentStandaloneNote()
            },
            ManageMeCommand(id: "new-note", title: "Create new note", category: "Note") {
                createPlainNoteAndFocusTitle()
            },
            ManageMeCommand(id: "open-today", title: "Open today's daily note", category: "Daily") {
                vault.jumpToToday()
                snapTrigger += 1
            },
            ManageMeCommand(id: "prev-day", title: "Open previous daily note", category: "Daily") {
                stepPlannerDate(by: -1)
                vault.jumpToCurrentPlannerDailyNote()
            },
            ManageMeCommand(id: "next-day", title: "Open next daily note", category: "Daily") {
                stepPlannerDate(by: 1)
                vault.jumpToCurrentPlannerDailyNote()
            },
            ManageMeCommand(id: "insert-time", title: "Insert time block", category: "Editor") {
                if vault.isViewingDailyNote { setScheduleFolded(false) }
                let hr = Calendar.current.component(.hour, from: Date())
                appendAndEditLine(String(format: "- [ ] %02d:00-%02d:00 ", hr, (hr + 1) % 24))
            },
            ManageMeCommand(id: "insert-task", title: "Insert task checkbox", category: "Editor") {
                appendAndEditLine("- [ ] ")
            },
            ManageMeCommand(id: "insert-heading", title: "Insert heading", category: "Editor") {
                appendAndEditLine("## ")
            },
            ManageMeCommand(id: "insert-wikilink", title: "Insert wikilink [[]]", category: "Editor") {
                appendAndEditLine("[[]]")
            },
            ManageMeCommand(id: "toggle-props", title: "Toggle YAML properties", category: "Note") {
                withAnimation(.easeInOut(duration: 0.22)) { propertiesOpen.toggle() }
            },
            ManageMeCommand(id: "toggle-schedule", title: "Toggle schedule section", category: "Daily") {
                if !vault.isViewingDailyNote { vault.jumpToCurrentPlannerDailyNote() }
                let lines = vault.document.body.components(separatedBy: "\n")
                let set = currentNoteFoldedSet(lines: lines)
                if let schedIdx = lines.firstIndex(where: { MarkdownLineRegex.matches(MarkdownLineRegex.scheduleHeading, in: $0.trimmingCharacters(in: .whitespaces)) }) {
                    setScheduleFolded(!set.contains(schedIdx))
                }
            },
            ManageMeCommand(id: "collapse-bases", title: "Collapse all bases", category: "Bases") {
                for b in ManageMeBaseKind.allCases { baseExpanded[b] = false }
                ManageMeFoldPersistence.saveBaseExpanded(baseExpanded)
            },
            ManageMeCommand(id: "expand-bases", title: "Expand all bases", category: "Bases") {
                for b in ManageMeBaseKind.allCases { baseExpanded[b] = true }
                ManageMeFoldPersistence.saveBaseExpanded(baseExpanded)
            },
            ManageMeCommand(id: "mark-done", title: "Mark current project done (today)", category: "Project") {
                guard !vault.isViewingDailyNote else { return }
                let todayStr = ObsidianDateHelper.formatDMY(Date())
                if let idx = vault.document.properties.firstIndex(where: { $0.key.lowercased() == "project done" }) {
                    vault.document.properties[idx].value = todayStr
                } else {
                    vault.document.properties.append(ObsidianYAMLProperty(key: "project done", value: todayStr))
                }
                vault.saveCurrentNoteImmediately()
            },
            ManageMeCommand(id: "snap-hour", title: "Snap planner to current hour", category: "Planner") {
                snapTrigger += 1
            },
            ManageMeCommand(id: "zoom-in", title: "Zoom in planner timeline", category: "Planner") {
                zoomCommandFactor = 1.25
                zoomCommandTrigger += 1
            },
            ManageMeCommand(id: "zoom-out", title: "Zoom out planner timeline", category: "Planner") {
                zoomCommandFactor = 0.8
                zoomCommandTrigger += 1
            },
            ManageMeCommand(id: "open-menu", title: "Open ManageMe menu & templates", category: "App") {
                showMenuSheet = true
            }
        ]
    }

    private var paletteListView: some View {
        let q = navQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return VStack(spacing: 0) {
            if navMode == .search {
                let matches = vault.baseRecords.filter { rec in
                    if q.isEmpty { return true }
                    if rec.title.lowercased().contains(q) { return true }
                    if rec.body.lowercased().contains(q) { return true }
                    if rec.tags.contains(where: { $0.lowercased().contains(q) }) { return true }
                    if rec.properties.values.contains(where: { $0.lowercased().contains(q) }) { return true }
                    return false
                }

                paletteHeader(title: "SEARCH NOTES", count: matches.count)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        if matches.isEmpty {
                            Text("No matching notes")
                                .font(.custom("Nunito-Light", size: 12.5))
                                .foregroundStyle(Color.keisakuSub)
                                .padding(.top, 24)
                        } else {
                            ForEach(matches) { rec in
                                let badge = ObsidianDateHelper.displayDMY(rec.propertyValue(matching: ["project ends", "end"]))
                                let snippet = rec.body.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                                Button {
                                    exitNavMode()
                                    vault.openNote(relativePath: rec.relativePath)
                                    focusBlock(.note)
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(rec.title)
                                                .font(.custom("Nunito-Light", size: 13.5))
                                                .foregroundStyle(Color.keisakuText)
                                                .lineLimit(1)
                                            if !snippet.isEmpty {
                                                Text(snippet)
                                                    .font(.custom("Nunito-Light", size: 11))
                                                    .foregroundStyle(Color.keisakuSub)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 6)
                                        Text(badge.isEmpty ? (ObsidianDateHelper.isDailyNoteTitle(rec.title) ? "Daily" : "Note") : badge)
                                            .font(.custom("Nunito-Light", size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(Color.keisakuSub)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                                    .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            } else if navMode == .deleteProperty {
                let indexed = Array(vault.document.properties.enumerated()).filter { _, prop in
                    q.isEmpty || prop.key.lowercased().contains(q)
                }

                paletteHeader(title: "DELETE PROPERTY", count: indexed.count)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        if indexed.isEmpty {
                            Text("No matching properties")
                                .font(.custom("Nunito-Light", size: 12.5))
                                .foregroundStyle(Color.keisakuSub)
                                .padding(.top, 24)
                        } else {
                            ForEach(indexed, id: \.element.id) { idx, prop in
                                let pType = ObsidianPropertyType.infer(key: prop.key, isList: prop.isList)
                                let previewVal = prop.isList
                                    ? prop.listItems.joined(separator: ", ")
                                    : (pType == .date ? ObsidianDateHelper.displayDMY(prop.value) : prop.value)
                                Button {
                                    deleteProperty(at: idx)
                                    exitNavMode()
                                } label: {
                                    HStack(spacing: 10) {
                                        propertyTypeIcon(pType)
                                            .font(.system(size: 12, weight: .light))
                                            .foregroundStyle(Color.keisakuSub)
                                            .frame(width: 16)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(prop.key)
                                                .font(.custom("Nunito-Light", size: 13.5))
                                                .foregroundStyle(Color.keisakuText)
                                            if !previewVal.isEmpty {
                                                Text(previewVal)
                                                    .font(.custom("Nunito-Light", size: 11))
                                                    .foregroundStyle(Color.keisakuSub)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 6)
                                        Text("Delete")
                                            .font(.custom("Nunito-Light", size: 10))
                                            .foregroundStyle(Color.keisakuAccent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .overlay(Capsule().strokeBorder(Color.keisakuAccent.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth))
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                                    .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            } else {
                let matches = allCommands.filter {
                    q.isEmpty || $0.title.lowercased().contains(q) || $0.category.lowercased().contains(q)
                }

                paletteHeader(title: "COMMANDS", count: matches.count)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        if matches.isEmpty {
                            Text("No matching commands")
                                .font(.custom("Nunito-Light", size: 12.5))
                                .foregroundStyle(Color.keisakuSub)
                                .padding(.top, 24)
                        } else {
                            ForEach(matches) { cmd in
                                Button {
                                    if cmd.id != "delete-property" {
                                        exitNavMode()
                                    } else if vault.document.properties.count <= 1 {
                                        exitNavMode()
                                    }
                                    cmd.action()
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(cmd.title)
                                            .font(.custom("Nunito-Light", size: 13.5))
                                            .foregroundStyle(Color.keisakuText)
                                            .lineLimit(1)
                                        Spacer(minLength: 6)
                                        Text(cmd.category)
                                            .font(.custom("Nunito-Light", size: 10))
                                            .foregroundStyle(Color.keisakuSub)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                                    .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private func paletteHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.custom("Nunito-Light", size: 11))
                .tracking(1.0)
                .foregroundStyle(Color.keisakuSub)
            Spacer()
            Text("\(count)")
                .font(.custom("Nunito-Light", size: 11))
                .monospacedDigit()
                .foregroundStyle(Color.keisakuAccent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.keisakuDivider).frame(height: 1)
        }
    }

    // MARK: - Obsidian-Style Bottom Navigation Bar (5 Equally Spaced Icons / Morphs into Search or Command Bar)

    private var bottomNavBar: some View {
        HStack(spacing: 0) {
            if navMode == .normal {
                navIconButton(systemName: "chevron.left") { vault.goBack() }
                navIconButton(systemName: "chevron.right") { vault.goForward() }
                navIconButton(systemName: "plus") { createPlainNoteAndFocusTitle() }
                navIconButton(systemName: "magnifyingglass") { enterNavMode(.search) }
                navIconButton(systemName: "command") { enterNavMode(.command) }
            } else {
                HStack(spacing: 9) {
                    Image(systemName: navMode == .search ? "magnifyingglass" : (navMode == .deleteProperty ? "trash" : "command"))
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Color.keisakuAccent)

                    TextField(
                        navMode == .search
                            ? "Search notes…"
                            : (navMode == .deleteProperty ? "Select property to delete…" : "Type a command…"),
                        text: $navQuery
                    )
                        .font(.custom("Nunito-Light", size: 14))
                        .foregroundStyle(Color.keisakuText)
                        .focused($isNavInputFocused)
                        .submitLabel(.go)
                        .onSubmit {
                            runTopPaletteMatch()
                        }

                    Button {
                        exitNavMode()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .light))
                            .foregroundStyle(Color.keisakuSub)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
            }
        }
        .frame(height: 50)
        .background(
            Color.keisakuCard,
            in: Capsule(style: .continuous)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    navMode == .normal ? Color.keisakuDivider : Color.keisakuAccent.opacity(0.45),
                    lineWidth: KeisakuStyle.strokeWidth
                )
        )
    }

    private func navIconButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .light))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(ManageMeNavIconButtonStyle())
    }

    // MARK: - Helpers & Actions

    private func focusBlock(_ target: FocusBlock) {
        if focusedBlock == target { return }
        focusedBlock = target
        if target == .planner {
            if let idx = editingLineIndex {
                commitActiveLineBuffer(at: idx, text: activeLineBuffer, saveImmediately: true)
            }
            editingLineIndex = nil
            isTitleFocused = false
            exitNavMode()
        } else {
            snapTrigger += 1
        }
    }

    private func stepPlannerDate(by days: Int) {
        if let next = Calendar.current.date(byAdding: .day, value: days, to: vault.currentDate) {
            if let idx = editingLineIndex {
                commitActiveLineBuffer(at: idx, text: activeLineBuffer, saveImmediately: true)
            }
            editingLineIndex = nil
            vault.loadPlannerDate(next, alsoFocusDailyNote: false)
        }
    }

    private func createPlainNoteAndFocusTitle() {
        exitNavMode()
        vault.createNewPlainNote()
        draftNoteTitle = ""
        editingLineIndex = nil
        focusBlock(.note)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            isTitleFocused = true
        }
    }

    private func enterNavMode(_ mode: NavPaletteMode) {
        editingLineIndex = nil
        isTitleFocused = false
        navMode = mode
        navQuery = ""
        focusBlock(.note)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            isNavInputFocused = true
        }
    }

    private func exitNavMode() {
        guard navMode != .normal else { return }
        navMode = .normal
        navQuery = ""
        isNavInputFocused = false
    }

    private func runTopPaletteMatch() {
        let q = navQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if navMode == .command {
            if let top = allCommands.first(where: { q.isEmpty || $0.title.lowercased().contains(q) || $0.category.lowercased().contains(q) }) {
                if top.id != "delete-property" || vault.document.properties.count <= 1 {
                    exitNavMode()
                }
                top.action()
            }
        } else if navMode == .deleteProperty {
            if let match = vault.document.properties.enumerated().first(where: { q.isEmpty || $0.element.key.lowercased().contains(q) }) {
                deleteProperty(at: match.offset)
                exitNavMode()
            }
        } else if navMode == .search {
            if let top = vault.baseRecords.first(where: { q.isEmpty || $0.title.lowercased().contains(q) || $0.body.lowercased().contains(q) }) {
                exitNavMode()
                vault.openNote(relativePath: top.relativePath)
                focusBlock(.note)
            }
        }
    }

    private func startEditingLine(_ idx: Int) {
        if let prevIdx = editingLineIndex, prevIdx != idx {
            commitActiveLineBuffer(at: prevIdx, text: activeLineBuffer, saveImmediately: false)
        }
        focusBlock(.note)
        let lines = vault.document.body.components(separatedBy: "\n")
        let clamped = max(0, min(max(0, lines.count - 1), idx))
        activeLineBuffer = lines.indices.contains(clamped) ? lines[clamped] : ""
        editingLineIndex = clamped
    }

    private func appendAndEditLine(_ initialText: String) {
        if let prevIdx = editingLineIndex {
            commitActiveLineBuffer(at: prevIdx, text: activeLineBuffer, saveImmediately: false)
        }
        var lines = vault.document.body.isEmpty ? [] : vault.document.body.components(separatedBy: "\n")
        lines.append(initialText)
        vault.document.body = lines.joined(separator: "\n")
        vault.scheduleSave()
        focusBlock(.note)
        activeLineBuffer = initialText
        editingLineIndex = lines.count - 1
    }

    private func commitActiveLineBuffer(at idx: Int, text: String, saveImmediately: Bool) {
        var lines = vault.document.body.components(separatedBy: "\n")
        while lines.count <= idx { lines.append("") }
        guard lines[idx] != text else { return }
        vault.recordUndoSnapshot()
        lines[idx] = text
        vault.document.body = lines.joined(separator: "\n")
        if saveImmediately {
            vault.saveCurrentNoteImmediately()
        } else {
            vault.scheduleSave()
        }
    }

    private func insertNewLineAfter(_ idx: Int) {
        var lines = vault.document.body.components(separatedBy: "\n")
        guard lines.indices.contains(idx) else { return }
        let current = lines[idx]
        var nextPrefix = ""
        if MarkdownLineRegex.matches(MarkdownLineRegex.emptyCheckbox, in: current) {
            lines[idx] = ""
            vault.document.body = lines.joined(separator: "\n")
            vault.scheduleSave()
            activeLineBuffer = ""
            return
        } else if MarkdownLineRegex.matches(MarkdownLineRegex.checkboxPrefix, in: current) {
            nextPrefix = "- [ ] "
        } else if MarkdownLineRegex.matches(MarkdownLineRegex.bulletPrefix, in: current) {
            nextPrefix = "- "
        }
        lines.insert(nextPrefix, at: idx + 1)
        vault.document.body = lines.joined(separator: "\n")
        vault.scheduleSave()
        activeLineBuffer = nextPrefix
        editingLineIndex = idx + 1
    }

    private func toggleLineCheckbox(at idx: Int, currentlyDone: Bool) {
        var lines = vault.document.body.components(separatedBy: "\n")
        guard lines.indices.contains(idx) else { return }
        if currentlyDone {
            lines[idx] = lines[idx].replacingOccurrences(of: "[x]", with: "[ ]", options: .caseInsensitive)
        } else {
            lines[idx] = lines[idx].replacingOccurrences(of: "[ ]", with: "[x]")
        }
        vault.document.body = lines.joined(separator: "\n")
        vault.saveCurrentNoteImmediately()
    }

    private func prefixActiveLine(_ prefix: String) {
        guard let idx = editingLineIndex else {
            appendAndEditLine(prefix)
            return
        }
        activeLineBuffer = prefix + activeLineBuffer
        commitActiveLineBuffer(at: idx, text: activeLineBuffer, saveImmediately: false)
    }

    private func appendToActiveLine(_ suffix: String) {
        guard let idx = editingLineIndex else {
            appendAndEditLine(suffix)
            return
        }
        activeLineBuffer += suffix
        commitActiveLineBuffer(at: idx, text: activeLineBuffer, saveImmediately: false)
    }

    private func scheduleDebouncedAlarmSync() {
        alarmSyncTask?.cancel()
        let blocks = vault.cachedScheduledBlocks
        let date = vault.currentDate
        alarmSyncTask = Task { @MainActor [weak plannerAlarms] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let plannerAlarms else { return }
            await plannerAlarms.syncAlarms(for: blocks, on: date)
        }
    }

    // MARK: Markdown Line Parsing Helpers (Precompiled Regexes)

    private func parseHeading(_ line: String) -> (text: String, fontSize: CGFloat, color: Color)? {
        if line.hasPrefix("### ") { return (String(line.dropFirst(4)), 14.5, Color.keisakuText) }
        if line.hasPrefix("## ") { return (String(line.dropFirst(3)), 16, Color(red: 0.85, green: 0.85, blue: 0.87)) }
        if line.hasPrefix("# ") { return (String(line.dropFirst(2)), 18.5, Color(red: 0.90, green: 0.90, blue: 0.92)) }
        return nil
    }

    private func parseTaskLine(_ line: String) -> (isDone: Bool, text: String)? {
        guard let regex = MarkdownLineRegex.taskLine,
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)),
              let r1 = Range(match.range(at: 1), in: line),
              let r2 = Range(match.range(at: 2), in: line) else {
            return nil
        }
        return (line[r1].lowercased() == "x", String(line[r2]))
    }

    private func extractLeadingTimeToken(_ raw: String) -> (String?, String) {
        guard let regex = MarkdownLineRegex.leadingTime,
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
              let fullRange = Range(match.range(at: 0), in: raw),
              let tokenRange = Range(match.range(at: 1), in: raw) else {
            return (nil, raw)
        }
        let rawToken = String(raw[tokenRange])
        let cleaned: String
        if let dashRe = MarkdownLineRegex.dashSpaces {
            cleaned = dashRe.stringByReplacingMatches(in: rawToken, range: NSRange(rawToken.startIndex..<rawToken.endIndex, in: rawToken), withTemplate: "-")
        } else {
            cleaned = rawToken
        }
        let rest = String(raw[fullRange.upperBound...])
        return (cleaned, rest)
    }

    fileprivate struct InlineSegment: Identifiable {
        let id: Int
        let display: String
        let target: String?
        var isWikilink: Bool { target != nil }
    }

    private func splitWikilinkSegments(_ raw: String) -> [InlineSegment] {
        guard let regex = MarkdownLineRegex.wikilink else {
            return [InlineSegment(id: 0, display: raw, target: nil)]
        }
        let nsRange = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        let matches = regex.matches(in: raw, range: nsRange)
        if matches.isEmpty {
            return [InlineSegment(id: 0, display: raw, target: nil)]
        }
        var segments: [InlineSegment] = []
        var cursor = raw.startIndex
        var nextID = 0
        for m in matches {
            guard let fullR = Range(m.range(at: 0), in: raw),
                  let innerR = Range(m.range(at: 1), in: raw) else { continue }
            if cursor < fullR.lowerBound {
                segments.append(InlineSegment(id: nextID, display: String(raw[cursor..<fullR.lowerBound]), target: nil))
                nextID += 1
            }
            let inner = String(raw[innerR])
            let parts = inner.split(separator: "|", maxSplits: 1).map(String.init)
            let target = parts[0].trimmingCharacters(in: .whitespaces)
            let label = (parts.count > 1 ? parts[1] : parts[0]).trimmingCharacters(in: .whitespaces)
            segments.append(InlineSegment(id: nextID, display: label, target: target))
            nextID += 1
            cursor = fullR.upperBound
        }
        if cursor < raw.endIndex {
            segments.append(InlineSegment(id: nextID, display: String(raw[cursor..<raw.endIndex]), target: nil))
        }
        return segments
    }
}

// MARK: - Isolated 24h Day Planner Card (Pinch-Zoom & Clock Ticks Never Redraw Note/Bases)

private struct ManageMePlannerCardView: View {
    let blocks: [DayPlannerBlock]
    let isPlannerFocused: Bool
    let isCollapsed: Bool
    let snapTrigger: Int
    let zoomCommandFactor: CGFloat
    let zoomCommandTrigger: Int
    let onFocusPlanner: () -> Void
    let onDoubleTapOpenSource: (String) -> Void
    let onToggleComplete: (DayPlannerBlock) -> Void
    let onCommitTimeChange: (DayPlannerBlock, Int, Int) -> Void

    @State private var hourHeight: CGFloat = 54
    @State private var pinchBaseHourHeight: CGFloat = 54
    @State private var selectedBlockID: String? = nil
    @State private var activeBlockInteraction: Bool = false
    @State private var plannerIdleTask: Task<Void, Never>? = nil
    @State private var resizeSnapTask: Task<Void, Never>? = nil
    @State private var localSnapTrigger: Int = 0
    @State private var nowDate: Date = Date()
    @State private var lastTrackedHour: Int = Calendar.current.component(.hour, from: Date())

    private let clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    private func currentMinutesOfDay(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func scheduleAutoSnap() {
        plannerIdleTask?.cancel()
        guard !activeBlockInteraction else { return }
        plannerIdleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, !activeBlockInteraction else { return }
            localSnapTrigger += 1
        }
    }

    /// Snaps immediately AND once more after the 0.30s elastic height animation settles.
    private func snapAfterResize() {
        resizeSnapTask?.cancel()
        localSnapTrigger += 1
        resizeSnapTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 340_000_000)
            guard !Task.isCancelled, !isCollapsed, !activeBlockInteraction else { return }
            localSnapTrigger += 1
        }
    }

    var body: some View {
        ZStack {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        // Hour grid: 00:00 .. 23:00 + closing 00:00 (symmetric 28pt top & bottom gap)
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hr in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(String(format: "%02d:00", hr))
                                        .font(.custom("Nunito-Light", size: 10.5))
                                        .monospacedDigit()
                                        .foregroundStyle(Color.keisakuSub.opacity(0.72))
                                        .frame(width: 36, alignment: .leading)
                                        .offset(y: -6)

                                    Rectangle()
                                        .fill(Color.keisakuDivider)
                                        .frame(height: 1)
                                }
                                .frame(height: hourHeight, alignment: .top)
                                .id("hour-\(hr)")
                            }

                            HStack(alignment: .top, spacing: 10) {
                                Text("00:00")
                                    .font(.custom("Nunito-Light", size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.keisakuSub.opacity(0.72))
                                    .frame(width: 36, alignment: .leading)
                                    .offset(y: -6)

                                Rectangle()
                                    .fill(Color.keisakuDivider)
                                    .frame(height: 1)
                            }
                            .frame(height: 1, alignment: .top)
                            .id("hour-24")
                        }

                        // Current-time yellow indicator bar
                        let nowMinutes = currentMinutesOfDay(nowDate)
                        let nowY = (CGFloat(nowMinutes) / 60.0) * hourHeight
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.keisakuAccent)
                                .frame(width: 6, height: 6)
                            Rectangle()
                                .fill(Color.keisakuAccent.opacity(0.78))
                                .frame(height: 1)
                        }
                        .padding(.leading, 40)
                        .offset(y: nowY - 3)
                        .allowsHitTesting(false)

                        // Interactive Schedule Blocks (with side-by-side overlap layout)
                        GeometryReader { trackGeo in
                            let trackLeft: CGFloat = 46
                            let trackWidth = max(40, trackGeo.size.width - trackLeft - 2)
                            let pxPerMin = hourHeight / 60.0

                            ForEach(blocks) { block in
                                let colCount = max(1, block.colCount)
                                let colGap: CGFloat = 4
                                let colWidth = (trackWidth - CGFloat(colCount - 1) * colGap) / CGFloat(colCount)
                                let colX = trackLeft + CGFloat(block.colIndex) * (colWidth + colGap)

                                PlannerBlockCardView(
                                    block: block,
                                    pxPerMin: pxPerMin,
                                    width: colWidth,
                                    xOffset: colX,
                                    isSelected: selectedBlockID == block.id,
                                    onTapSelect: {
                                        if !isPlannerFocused {
                                            onFocusPlanner()
                                        } else {
                                            selectedBlockID = (selectedBlockID == block.id) ? nil : block.id
                                        }
                                        scheduleAutoSnap()
                                    },
                                    onDoubleTapOpenSource: {
                                        if block.isExternal {
                                            onDoubleTapOpenSource(block.sourceRelativePath)
                                        }
                                    },
                                    onToggleComplete: {
                                        onToggleComplete(block)
                                        scheduleAutoSnap()
                                    },
                                    onInteractionChanged: { active in
                                        activeBlockInteraction = active
                                        if active {
                                            plannerIdleTask?.cancel()
                                            selectedBlockID = block.id
                                        } else {
                                            scheduleAutoSnap()
                                        }
                                    },
                                    onCommitTimeChange: { newStart, newEnd in
                                        onCommitTimeChange(block, newStart, newEnd)
                                    }
                                )
                            }
                        }
                    }
                    .frame(height: 24 * hourHeight + 1)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !isPlannerFocused {
                            onFocusPlanner()
                        } else if selectedBlockID != nil {
                            selectedBlockID = nil
                        }
                        scheduleAutoSnap()
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    Color.clear.frame(height: 28)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: 28)
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            hourHeight = min(130, max(28, pinchBaseHourHeight * scale))
                        }
                        .onEnded { _ in
                            pinchBaseHourHeight = hourHeight
                            scheduleAutoSnap()
                        }
                )
                .onChange(of: isPlannerFocused) { _, _ in
                    if !isCollapsed {
                        snapAfterResize()
                    }
                }
                .onChange(of: isCollapsed) { _, collapsed in
                    if !collapsed {
                        snapAfterResize()
                    }
                }
                .onChange(of: snapTrigger) { _, _ in
                    plannerIdleTask?.cancel()
                    let hr = Calendar.current.component(.hour, from: Date())
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo("hour-\(hr)", anchor: .top)
                    }
                }
                .onChange(of: localSnapTrigger) { _, _ in
                    let hr = Calendar.current.component(.hour, from: Date())
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo("hour-\(hr)", anchor: .top)
                    }
                }
                .onChange(of: zoomCommandTrigger) { _, _ in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        hourHeight = min(130, max(28, hourHeight * zoomCommandFactor))
                        pinchBaseHourHeight = hourHeight
                    }
                }
                .onAppear {
                    let hr = Calendar.current.component(.hour, from: Date())
                    DispatchQueue.main.async {
                        proxy.scrollTo("hour-\(hr)", anchor: .top)
                    }
                }
            }

            // Symmetric 28pt top & bottom fade to card background
            VStack {
                LinearGradient(
                    colors: [Color.keisakuCard, Color.keisakuCard.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 28)
                .allowsHitTesting(false)

                Spacer()

                LinearGradient(
                    colors: [Color.keisakuCard.opacity(0), Color.keisakuCard],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 28)
                .allowsHitTesting(false)
            }
        }
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous))
        .overlay {
            if !isPlannerFocused {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onFocusPlanner()
                    }
            }
        }
        .onReceive(clockTimer) { tick in
            nowDate = tick
            let hr = Calendar.current.component(.hour, from: tick)
            if hr != lastTrackedHour {
                lastTrackedHour = hr
                if !activeBlockInteraction {
                    localSnapTrigger += 1
                }
            }
        }
    }
}

// MARK: - Nav Icon Button Style (No Circle Background, Yellow on Press)

private struct ManageMeNavIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Color.keisakuAccent : Color.keisakuText)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Apple Calendar-Style Interactive Planner Block (Resize Handles + Long-Press Drag + 5m Snap)

private struct PlannerBlockCardView: View {
    let block: DayPlannerBlock
    let pxPerMin: CGFloat
    let width: CGFloat
    let xOffset: CGFloat
    let isSelected: Bool
    let onTapSelect: () -> Void
    let onDoubleTapOpenSource: () -> Void
    let onToggleComplete: () -> Void
    let onInteractionChanged: (Bool) -> Void
    let onCommitTimeChange: (Int, Int) -> Void

    @State private var liveStart: Int? = nil
    @State private var liveEnd: Int? = nil
    @State private var isMoving: Bool = false
    @State private var isResizing: Bool = false

    private var effectiveStart: Int { liveStart ?? block.startMinutes }
    private var effectiveEnd: Int { max(effectiveStart + 10, liveEnd ?? block.endMinutes) }

    private func snap5(_ mins: CGFloat) -> Int {
        Int((mins / 5.0).rounded()) * 5
    }

    var body: some View {
        let topY = CGFloat(effectiveStart) * pxPerMin + 1
        let blockH = max(24, CGFloat(effectiveEnd - effectiveStart) * pxPerMin - 2)
        let isCompactRow = blockH < 42
        let timeLabel = "\(DayPlannerBlock.formatMinutes(effectiveStart))-\(DayPlannerBlock.formatMinutes(effectiveEnd))"
        let showSourceSuffix = block.isExternal && !block.sourceTitle.isEmpty && block.title != block.sourceTitle

        ZStack {
            // Card body (top-aligned text & checkbox)
            HStack(alignment: .top, spacing: 6) {
                if isCompactRow {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if !block.title.isEmpty {
                            Text(block.title)
                                .font(.custom("Nunito-Light", size: 12.5))
                                .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuText)
                                .strikethrough(block.isCompleted, color: Color.keisakuSub)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Text(timeLabel)
                            .font(.custom("Nunito-Light", size: 10))
                            .monospacedDigit()
                            .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuAccent)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        if !block.title.isEmpty {
                            HStack(spacing: 4) {
                                Text(block.title)
                                    .font(.custom("Nunito-Light", size: 12.5))
                                    .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuText)
                                    .strikethrough(block.isCompleted, color: Color.keisakuSub)
                                    .lineLimit(1)
                                if showSourceSuffix {
                                    Text("· \(block.sourceTitle)")
                                        .font(.custom("Nunito-Light", size: 9.5))
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))
                                        .lineLimit(1)
                                }
                            }
                        }
                        Text(timeLabel)
                            .font(.custom("Nunito-Light", size: 10))
                            .monospacedDigit()
                            .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuAccent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Top-aligned checkbox circle (filled accent circle + dark checkmark when checked)
                Button(action: onToggleComplete) {
                    ZStack {
                        if block.isCompleted {
                            Circle()
                                .fill(Color.keisakuAccent)
                                .frame(width: 16, height: 16)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.keisakuCard)
                        } else {
                            Circle()
                                .strokeBorder(Color.keisakuSub.opacity(0.6), lineWidth: 1.2)
                                .frame(width: 16, height: 16)
                        }
                    }
                    .contentShape(Rectangle().inset(by: -5))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, block.colCount > 1 ? 7 : 10)
            .padding(.vertical, isCompactRow ? 4 : 7)
            .frame(width: width, height: blockH, alignment: .top)
            .background(
                isMoving
                    ? Color(red: 24/255, green: 24/255, blue: 28/255).opacity(0.98)
                    : (block.isExternal ? Color.keisakuAccent.opacity(0.05) : Color.keisakuCardOff.opacity(0.96)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        block.isCompleted
                            ? Color.keisakuDivider
                            : ((isSelected || isMoving || isResizing) ? Color.keisakuAccent : Color.keisakuAccent.opacity(block.isExternal ? 0.42 : 0.55)),
                        lineWidth: KeisakuStyle.strokeWidth
                    )
            )
            .opacity(block.isCompleted ? 0.58 : 1.0)
            .scaleEffect(isMoving ? 1.02 : 1.0)
            .shadow(color: isMoving ? Color.black.opacity(0.55) : .clear, radius: 14, y: 8)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture(count: 2) {
                onDoubleTapOpenSource()
            }
            .onTapGesture(count: 1) {
                onTapSelect()
            }
            .gesture(
                LongPressGesture(minimumDuration: 0.26)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        switch value {
                        case .second(true, let drag):
                            if !isMoving {
                                isMoving = true
                                onInteractionChanged(true)
                            }
                            if let dy = drag?.translation.height {
                                let dur = max(10, block.endMinutes - block.startMinutes)
                                let delta = snap5(dy / pxPerMin)
                                let ns = max(0, min(1440 - dur, block.startMinutes + delta))
                                liveStart = ns
                                liveEnd = ns + dur
                            }
                        default:
                            break
                        }
                    }
                    .onEnded { _ in
                        if isMoving {
                            let finalStart = effectiveStart
                            let finalEnd = effectiveEnd
                            isMoving = false
                            liveStart = nil
                            liveEnd = nil
                            onInteractionChanged(false)
                            if finalStart != block.startMinutes || finalEnd != block.endMinutes {
                                onCommitTimeChange(finalStart, finalEnd)
                            }
                        }
                    }
            )

            // Apple Calendar-style top & bottom resize handles when selected
            if isSelected || isResizing {
                resizeHandle(isTop: true)
                    .offset(y: -blockH / 2)
                resizeHandle(isTop: false)
                    .offset(y: blockH / 2)
            }
        }
        .offset(x: xOffset, y: topY)
        .zIndex(isMoving || isResizing ? 20 : (isSelected ? 12 : 5))
    }

    private func resizeHandle(isTop: Bool) -> some View {
        ZStack {
            Color.clear.frame(width: 34, height: 26)
            Circle()
                .fill(isResizing ? Color.keisakuAccent : Color.keisakuCard)
                .frame(width: 9, height: 9)
                .overlay(Circle().strokeBorder(Color.keisakuAccent, lineWidth: 1.5))
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if !isResizing {
                        isResizing = true
                        onInteractionChanged(true)
                    }
                    let delta = snap5(value.translation.height / pxPerMin)
                    if isTop {
                        liveStart = max(0, min(block.endMinutes - 10, block.startMinutes + delta))
                        liveEnd = block.endMinutes
                    } else {
                        liveStart = block.startMinutes
                        liveEnd = min(1440, max(block.startMinutes + 10, block.endMinutes + delta))
                    }
                }
                .onEnded { _ in
                    let finalStart = effectiveStart
                    let finalEnd = effectiveEnd
                    isResizing = false
                    liveStart = nil
                    liveEnd = nil
                    onInteractionChanged(false)
                    if finalStart != block.startMinutes || finalEnd != block.endMinutes {
                        onCommitTimeChange(finalStart, finalEnd)
                    }
                }
        )
    }
}

// MARK: - Seamless Inline Markdown Line Editor (Local Buffer for 120fps Typing, No Highlight Box, No Placeholder)

private struct InlineMarkdownLineEditor: View {
    @Binding var text: String
    let onFlush: (String) -> Void
    let onSubmitNewLine: (String) -> Void
    let onEndEditing: (String) -> Void

    @State private var flushTask: Task<Void, Never>? = nil
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .font(.custom("Nunito-Light", size: 14))
            .foregroundStyle(Color.keisakuText)
            .tint(Color.keisakuAccent)
            .focused($isFocused)
            .submitLabel(.return)
            .onChange(of: text) { _, newValue in
                flushTask?.cancel()
                flushTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard !Task.isCancelled else { return }
                    onFlush(newValue)
                }
            }
            .onSubmit {
                flushTask?.cancel()
                onSubmitNewLine(text)
            }
            .onAppear {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    flushTask?.cancel()
                    onEndEditing(text)
                }
            }
    }
}

// MARK: - Persistent Fold State (UserDefaults for Per-Note Folded Lines & Base Open States)

private enum ManageMeFoldPersistence {
    private static let foldedLinesKey = "manageme.foldedLines.v1"
    private static let baseExpandedKey = "manageme.baseOpenState.v1"

    static func loadFoldedLines() -> [String: Set<Int>] {
        guard let raw = UserDefaults.standard.dictionary(forKey: foldedLinesKey) as? [String: [Int]] else {
            return [:]
        }
        var out: [String: Set<Int>] = [:]
        for (k, arr) in raw { out[k] = Set(arr) }
        return out
    }

    static func saveFoldedLines(_ map: [String: Set<Int>]) {
        var encoded: [String: [Int]] = [:]
        for (k, set) in map { encoded[k] = Array(set) }
        UserDefaults.standard.set(encoded, forKey: foldedLinesKey)
    }

    static func loadBaseExpanded() -> [ManageMeBaseKind: Bool] {
        var result: [ManageMeBaseKind: Bool] = [:]
        for b in ManageMeBaseKind.allCases { result[b] = b.defaultExpanded }
        if let raw = UserDefaults.standard.dictionary(forKey: baseExpandedKey) as? [String: Bool] {
            for (k, v) in raw {
                if let kind = ManageMeBaseKind(rawValue: k) {
                    result[kind] = v
                }
            }
        }
        return result
    }

    static func saveBaseExpanded(_ map: [ManageMeBaseKind: Bool]) {
        var encoded: [String: Bool] = [:]
        for (k, v) in map { encoded[k.rawValue] = v }
        UserDefaults.standard.set(encoded, forKey: baseExpandedKey)
    }
}

// MARK: - Uniform 17pt Vector Formatting Toolbar Icons (1:1 Match with HTML SVGs)

private enum ManageMeToolbarIconKind {
    case clock
    case wikilink
    case bullet
    case checkbox
    case heading
    case bold
    case italic
    case quote
    case keyboardDismiss
}

private struct ManageMeToolbarVectorIcon: View {
    let kind: ManageMeToolbarIconKind

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 24.0
            let sy = size.height / 24.0
            let style = StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round)

            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }

            var p = Path()
            switch kind {
            case .clock:
                p.addEllipse(in: CGRect(x: 3.5 * sx, y: 3.5 * sy, width: 17 * sx, height: 17 * sy))
                p.move(to: pt(12, 7.5))
                p.addLine(to: pt(12, 12))
                p.addLine(to: pt(15.2, 13.8))
                ctx.stroke(p, with: .foreground, style: style)

            case .wikilink:
                p.move(to: pt(6, 5)); p.addLine(to: pt(3.5, 5)); p.addLine(to: pt(3.5, 19)); p.addLine(to: pt(6, 19))
                p.move(to: pt(10, 5)); p.addLine(to: pt(7.5, 5)); p.addLine(to: pt(7.5, 19)); p.addLine(to: pt(10, 19))
                p.move(to: pt(14, 5)); p.addLine(to: pt(16.5, 5)); p.addLine(to: pt(16.5, 19)); p.addLine(to: pt(14, 19))
                p.move(to: pt(18, 5)); p.addLine(to: pt(20.5, 5)); p.addLine(to: pt(20.5, 19)); p.addLine(to: pt(18, 19))
                ctx.stroke(p, with: .foreground, style: style)

            case .bullet:
                p.move(to: pt(9, 6.5)); p.addLine(to: pt(20, 6.5))
                p.move(to: pt(9, 12)); p.addLine(to: pt(20, 12))
                p.move(to: pt(9, 17.5)); p.addLine(to: pt(20, 17.5))
                ctx.stroke(p, with: .foreground, style: style)
                for cy in [6.5, 12.0, 17.5] as [CGFloat] {
                    let dot = Path(ellipseIn: CGRect(x: 3.5 * sx, y: (cy - 1.0) * sy, width: 2.0 * sx, height: 2.0 * sy))
                    ctx.fill(dot, with: .foreground)
                }

            case .checkbox:
                p.addRoundedRect(in: CGRect(x: 4 * sx, y: 4 * sy, width: 16 * sx, height: 16 * sy), cornerSize: CGSize(width: 3.5 * sx, height: 3.5 * sy))
                p.move(to: pt(8.5, 12.2))
                p.addLine(to: pt(11, 14.7))
                p.addLine(to: pt(15.8, 9.6))
                ctx.stroke(p, with: .foreground, style: style)

            case .heading:
                p.move(to: pt(6, 5)); p.addLine(to: pt(6, 19))
                p.move(to: pt(18, 5)); p.addLine(to: pt(18, 19))
                p.move(to: pt(6, 12)); p.addLine(to: pt(18, 12))
                ctx.stroke(p, with: .foreground, style: style)

            case .bold:
                p.move(to: pt(7, 5))
                p.addLine(to: pt(13, 5))
                p.addArc(center: pt(13, 8.5), radius: 3.5 * sx, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.addLine(to: pt(7, 12))
                p.closeSubpath()
                p.move(to: pt(7, 12))
                p.addLine(to: pt(14, 12))
                p.addArc(center: pt(14, 15.5), radius: 3.5 * sx, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.addLine(to: pt(7, 19))
                p.closeSubpath()
                ctx.stroke(p, with: .foreground, style: style)

            case .italic:
                p.move(to: pt(10, 5)); p.addLine(to: pt(18, 5))
                p.move(to: pt(6, 19)); p.addLine(to: pt(14, 19))
                p.move(to: pt(14, 5)); p.addLine(to: pt(10, 19))
                ctx.stroke(p, with: .foreground, style: style)

            case .quote:
                p.move(to: pt(5, 5.5)); p.addLine(to: pt(5, 18.5))
                p.move(to: pt(10, 8.5)); p.addLine(to: pt(19.5, 8.5))
                p.move(to: pt(10, 12.5)); p.addLine(to: pt(18, 12.5))
                p.move(to: pt(10, 16.5)); p.addLine(to: pt(15, 16.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .keyboardDismiss:
                p.addRoundedRect(in: CGRect(x: 2.5 * sx, y: 4.5 * sy, width: 19 * sx, height: 11.5 * sy), cornerSize: CGSize(width: 2 * sx, height: 2 * sy))
                p.move(to: pt(8.5, 12)); p.addLine(to: pt(15.5, 12))
                p.move(to: pt(9.2, 19)); p.addLine(to: pt(12, 21.6)); p.addLine(to: pt(14.8, 19))
                ctx.stroke(p, with: .foreground, style: style)
                for cx in [6.5, 10.2, 13.8, 17.5] as [CGFloat] {
                    let dot = Path(ellipseIn: CGRect(x: (cx - 0.7) * sx, y: 7.8 * sy, width: 1.4 * sx, height: 1.4 * sy))
                    ctx.fill(dot, with: .foreground)
                }
            }
        }
    }
}

// MARK: - Inline Wikilink Segment Row (Tap to Open, Long-Press to Edit Line)

private struct WrappingInlineRow: View {
    let segments: [ManageMeAppView.InlineSegment]
    let fontSize: CGFloat
    let color: Color
    let strikethrough: Bool
    let italic: Bool
    let showTrailingFoldArrow: Bool
    let onTapWikilink: (String) -> Void
    let onHoldWikilink: () -> Void
    let onTapPlainText: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            ForEach(segments) { seg in
                if let target = seg.target {
                    Text(seg.display)
                        .font(.custom("Nunito-Light", size: fontSize))
                        .foregroundStyle(Color.keisakuAccent)
                        .underline(true, color: Color.keisakuAccent.opacity(0.45))
                        .onTapGesture {
                            onTapWikilink(target)
                        }
                        .onLongPressGesture(minimumDuration: 0.28) {
                            onHoldWikilink()
                        }
                } else {
                    Text(seg.display)
                        .font(.custom("Nunito-Light", size: fontSize))
                        .italic(italic)
                        .strikethrough(strikethrough, color: Color.keisakuSub)
                        .foregroundStyle(color)
                        .onTapGesture {
                            onTapPlainText()
                        }
                }
            }
            if showTrailingFoldArrow {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(Color.keisakuAccent.opacity(0.88))
                    .padding(.leading, 4)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Inline Property Value & List Editors (Obsidian [[Wikilink]] Support)

private func parseWikilinkValue(_ raw: String) -> (target: String, label: String)? {
    let cleaned = raw
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    guard cleaned.hasPrefix("[["), cleaned.hasSuffix("]]"), cleaned.count > 4 else { return nil }
    let inner = String(cleaned.dropFirst(2).dropLast(2))
    let parts = inner.split(separator: "|", maxSplits: 1).map(String.init)
    let target = parts[0].trimmingCharacters(in: .whitespaces)
    let label = (parts.count > 1 ? parts[1] : parts[0]).trimmingCharacters(in: .whitespaces)
    guard !target.isEmpty else { return nil }
    return (target, label)
}

private struct InlinePropertyValueField: View {
    let placeholder: String
    @Binding var text: String
    let autoFocus: Bool
    let onTapWikilink: (String) -> Void
    let onChange: () -> Void

    @State private var isEditingRaw: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if !isEditingRaw, let link = parseWikilinkValue(text) {
            HStack(spacing: 4) {
                Text(link.label)
                    .font(.custom("Nunito-Light", size: 11.5))
                    .foregroundStyle(Color.keisakuAccent)
                    .underline(true, color: Color.keisakuAccent.opacity(0.45))
                    .lineLimit(1)
                    .onTapGesture {
                        onTapWikilink(link.target)
                    }
                    .onLongPressGesture(minimumDuration: 0.28) {
                        isEditingRaw = true
                        DispatchQueue.main.async { isFocused = true }
                    }
                Spacer(minLength: 0)
            }
        } else {
            TextField(placeholder, text: $text)
                .font(.custom("Nunito-Light", size: 12))
                .foregroundStyle(Color.keisakuText)
                .tint(Color.keisakuAccent)
                .focused($isFocused)
                .onChange(of: text) { _, _ in onChange() }
                .onChange(of: isFocused) { _, focused in
                    if !focused { isEditingRaw = false }
                }
                .onAppear {
                    if autoFocus {
                        isEditingRaw = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            isFocused = true
                        }
                    }
                }
        }
    }
}

private struct InlinePropertyListEditor: View {
    let placeholder: String
    @Binding var items: [String]
    let autoFocus: Bool
    let onTapWikilink: (String) -> Void
    let onChange: () -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    let link = parseWikilinkValue(item)
                    HStack(spacing: 4) {
                        if let link {
                            Text(link.label)
                                .font(.custom("Nunito-Light", size: 10.5))
                                .foregroundStyle(Color.keisakuAccent)
                                .underline(true, color: Color.keisakuAccent.opacity(0.45))
                                .onTapGesture {
                                    onTapWikilink(link.target)
                                }
                        } else {
                            Text(item)
                                .font(.custom("Nunito-Light", size: 10.5))
                                .foregroundStyle(Color.keisakuText)
                        }
                        Button {
                            items.remove(at: idx)
                            onChange()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .light))
                                .foregroundStyle(Color.keisakuSub)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(
                        link != nil ? Color.keisakuAccent.opacity(0.08) : Color.keisakuCardOff,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            link != nil ? Color.keisakuAccent.opacity(0.35) : Color.keisakuDivider,
                            lineWidth: KeisakuStyle.strokeWidth
                        )
                    )
                }

                TextField(placeholder, text: $draft)
                    .font(.custom("Nunito-Light", size: 11.5))
                    .foregroundStyle(Color.keisakuText)
                    .tint(Color.keisakuAccent)
                    .frame(minWidth: 72)
                    .focused($isFocused)
                    .onSubmit {
                        let clean = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            items.append(clean)
                            draft = ""
                            onChange()
                        }
                    }
            }
        }
        .onAppear {
            if autoFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isFocused = true
                }
            }
        }
    }
}

// MARK: - Top-Right ManageMe Menu Sheet (Keisaku Unified Sheet Style)

private struct ManageMeMenuSheet: View {
    @ObservedObject var vault: ObsidianVaultStore
    @ObservedObject var plannerAlarms: DayPlannerAlarmManager
    let onPickVaultFolder: () -> Void
    let onReturnToLauncher: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSearchingTemplate: Bool = false
    @State private var templateSearchQuery: String = ""
    @FocusState private var isTemplateSearchFocused: Bool

    private var filteredTemplateMatches: [String] {
        let q = templateSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = vault.templateCandidates
        if q.isEmpty { return Array(all.prefix(12)) }
        return all.filter { $0.lowercased().contains(q) }
    }

    var body: some View {
        KeisakuSheetContainer(title: "ManageMe Menu", onDone: { dismiss() }) {
            // Section 1: Obsidian iCloud Vault
            KeisakuSheetSectionLabel("OBSIDIAN VAULT")
            KeisakuSheetCard {
                Button(action: onPickVaultFolder) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vault.vaultDisplayName)
                                .font(.custom("Nunito-Light", size: 15))
                                .foregroundStyle(Color.keisakuText)
                            Text(vault.isConnectedToExternalVault ? "Connected via iCloud Drive" : "Tap to select iCloud Drive Vault")
                                .font(.custom("Nunito-Light", size: 11.5))
                                .foregroundStyle(Color.keisakuSub)
                        }
                        Spacer()
                        Text(vault.isConnectedToExternalVault ? "iCloud" : "Connect")
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(Color.keisakuAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if vault.isConnectedToExternalVault {
                    Rectangle().fill(Color.keisakuDivider).frame(height: 1)
                    Button {
                        vault.refreshVaultIndex()
                    } label: {
                        HStack {
                            Text("Re-index Vault & Properties")
                                .font(.custom("Nunito-Light", size: 14))
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            Text("\(vault.baseRecords.count) notes")
                                .font(.custom("Nunito-Light", size: 12))
                                .foregroundStyle(Color.keisakuSub)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Section 2: Search-Oriented Daily Notes Template Picker
            KeisakuSheetSectionLabel("DAILY NOTES TEMPLATE")
            KeisakuSheetCard {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vault.templateRelativePath.isEmpty
                             ? "Default Minimal Template"
                             : (vault.templateRelativePath as NSString).lastPathComponent)
                            .font(.custom("Nunito-Light", size: 14.5))
                            .foregroundStyle(Color.keisakuText)
                            .lineLimit(1)
                        Text(vault.templateRelativePath.isEmpty ? "No vault note selected" : vault.templateRelativePath)
                            .font(.custom("Nunito-Light", size: 11))
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isSearchingTemplate.toggle()
                        }
                        if isSearchingTemplate {
                            templateSearchQuery = ""
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                isTemplateSearchFocused = true
                            }
                        } else {
                            isTemplateSearchFocused = false
                        }
                    } label: {
                        Text(isSearchingTemplate ? "Cancel" : (vault.templateRelativePath.isEmpty ? "Select" : "Change"))
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(Color.keisakuAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if isSearchingTemplate {
                    Rectangle().fill(Color.keisakuDivider).frame(height: 1)

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .light))
                            .foregroundStyle(Color.keisakuAccent)
                        TextField("Search template note…", text: $templateSearchQuery)
                            .font(.custom("Nunito-Light", size: 13.5))
                            .foregroundStyle(Color.keisakuText)
                            .tint(Color.keisakuAccent)
                            .focused($isTemplateSearchFocused)
                        if !templateSearchQuery.isEmpty {
                            Button {
                                templateSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .light))
                                    .foregroundStyle(Color.keisakuSub)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.keisakuCardOff)

                    Rectangle().fill(Color.keisakuDivider).frame(height: 1)

                    let matches = filteredTemplateMatches
                    if matches.isEmpty {
                        Text("No matching notes in vault")
                            .font(.custom("Nunito-Light", size: 12.5))
                            .foregroundStyle(Color.keisakuSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 0) {
                                ForEach(Array(matches.enumerated()), id: \.element) { idx, path in
                                    let isSelected = vault.templateRelativePath == path
                                    Button {
                                        vault.templateRelativePath = path
                                        vault.applySelectedTemplateToCurrentNote()
                                        isSearchingTemplate = false
                                        isTemplateSearchFocused = false
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text((path as NSString).lastPathComponent)
                                                    .font(.custom("Nunito-Light", size: 13.5))
                                                    .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuText)
                                                Text(path)
                                                    .font(.custom("Nunito-Light", size: 10.5))
                                                    .foregroundStyle(Color.keisakuSub)
                                            }
                                            Spacer()
                                            KeisakuSheetCheckmark(isSelected: isSelected)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if idx < matches.count - 1 {
                                        Rectangle().fill(Color.keisakuDivider).frame(height: 1)
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                    }
                }
            }

            // Section 3: Day Planner Alarms (AlarmKit)
            KeisakuSheetSectionLabel("DAY PLANNER ALARMS (ALARMKIT)")
            KeisakuSheetCard {
                Button {
                    plannerAlarms.isAlarmsEnabled.toggle()
                    Task {
                        await plannerAlarms.syncAlarms(for: vault.scheduledBlocksForPlannerDate, on: vault.currentDate)
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Block Alarms")
                                .font(.custom("Nunito-Light", size: 14.5))
                                .foregroundStyle(Color.keisakuText)
                            Text("Stop & Snooze on Lock Screen")
                                .font(.custom("Nunito-Light", size: 11.5))
                                .foregroundStyle(Color.keisakuSub)
                        }
                        Spacer()
                        Text(plannerAlarms.isAlarmsEnabled ? "ON" : "OFF")
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(plannerAlarms.isAlarmsEnabled ? Color.keisakuAccent : Color.keisakuSub)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .overlay(
                                Capsule().strokeBorder(
                                    plannerAlarms.isAlarmsEnabled ? Color.keisakuAccent : Color.keisakuDivider,
                                    lineWidth: KeisakuStyle.strokeWidth
                                )
                            )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle().fill(Color.keisakuDivider).frame(height: 1)

                Button {
                    let opts = [5, 10, 15]
                    let nextIdx = ((opts.firstIndex(of: plannerAlarms.snoozeMinutes) ?? 0) + 1) % opts.count
                    plannerAlarms.snoozeMinutes = opts[nextIdx]
                    Task {
                        await plannerAlarms.syncAlarms(for: vault.scheduledBlocksForPlannerDate, on: vault.currentDate)
                    }
                } label: {
                    HStack {
                        Text("Snooze Duration")
                            .font(.custom("Nunito-Light", size: 14.5))
                            .foregroundStyle(Color.keisakuText)
                        Spacer()
                        Text("\(plannerAlarms.snoozeMinutes)m")
                            .font(.custom("Nunito-Light", size: 12))
                            .monospacedDigit()
                            .foregroundStyle(Color.keisakuSub)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            // Section 4: Switch App (Test App Launcher)
            KeisakuSheetCard {
                Button(action: onReturnToLauncher) {
                    HStack {
                        Text("← Test App Launcher")
                            .font(.custom("Nunito-Light", size: 14.5))
                            .foregroundStyle(Color.keisakuSub)
                        Spacer()
                        Text("Switch to Keisaku")
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(Color.keisakuSub.opacity(0.75))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
