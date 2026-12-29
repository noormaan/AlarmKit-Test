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
    var isUnifiedEmbedded: Bool = false
    var isPracticeRunning: Bool = false
    var isPracticeStartDisabled: Bool = false
    var onTogglePractice: (() -> Void)? = nil
    var onOpenMenu: (() -> Void)? = nil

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
    @StateObject private var editorController = ObsidianLiveEditorController()
    @State private var isBodyEditing: Bool = false
    @State private var focusedPropertyIDs: Set<UUID> = []
    @State private var isWritingLayoutActive: Bool = false
    @State private var writingExitDebounceTask: Task<Void, Never>? = nil
    @State private var propertiesOpen: Bool = false
    @State private var baseExpanded: [ManageMeBaseKind: Bool] = ManageMeFoldPersistence.loadBaseExpanded()
    @State private var foldedLinesByNote: [String: Set<Int>] = ManageMeFoldPersistence.loadFoldedLines()
    @State private var draftNoteTitle: String = ""
    @FocusState private var isTitleFocused: Bool

    // Logseq Outliner UI state (Inline Slash/Wikilink/Tag Triggers, Block Zoom & Backlinks)
    @State private var activeInlineTrigger: LogseqInlineTrigger? = nil
    @State private var zoomedBlock: LogseqBlockZoomTarget? = nil
    @State private var zoomedBodyDraft: String = ""
    @State private var linkedRefsExpanded: Bool = true
    @State private var unlinkedRefsExpanded: Bool = false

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
    @State private var showBackForwardStack: Bool = false

    // Top-right ManageMe Menu Sheet & iCloud Folder Picker
    @State private var showMenuSheet: Bool = false
    @State private var showFolderPicker: Bool = false
    @State private var showDatePickerPopover: Bool = false
    @State private var calendarDisplayMonth: Date = Date()

    private var isViewingTodayDate: Bool {
        ObsidianDateHelper.dateKey(for: vault.currentDate) == ObsidianDateHelper.dateKey(for: Date())
    }

    /// True whenever the user is typing inside the note card itself (body, title, or properties — excluding nav bar Search/Command)
    private var isWritingInNoteArea: Bool {
        isBodyEditing || isTitleFocused || isAddingProperty || isDraftPropKeyFocused || !focusedPropertyIDs.isEmpty
    }

    private var isActivelyEditingNote: Bool {
        isWritingLayoutActive || navMode != .normal
    }

    private var hideBottomNavForWriting: Bool {
        focusedBlock == .note && isWritingLayoutActive && navMode == .normal
    }

    private func syncWritingLayoutState(_ nowWriting: Bool) {
        writingExitDebounceTask?.cancel()
        writingExitDebounceTask = nil
        if nowWriting {
            if !isWritingLayoutActive {
                isWritingLayoutActive = true
            }
        } else {
            // Brief 140ms debounce prevents nav bar / timeline flicker when focus jumps from note body -> property field
            writingExitDebounceTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled else { return }
                if !isWritingInNoteArea {
                    isWritingLayoutActive = false
                }
            }
        }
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
                            todayItems: vault.cachedBaseRecordsByKind[.today] ?? [],
                            dateKey: ObsidianDateHelper.dateKey(for: vault.currentDate),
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
                            },
                            onCommitBatchTimeChanges: { updates in
                                vault.updateBlocksTimeBatch(updates)
                            },
                            onCreateBlockAboveSchedule: { startMins, endMins in
                                vault.recordUndoSnapshot()
                                vault.insertTimeBlockAboveSchedule(startMinutes: startMins, endMinutes: endMins)
                            },
                            onDropTodayItemAboveSchedule: { title, startMins, endMins in
                                vault.recordUndoSnapshot()
                                vault.insertTimeBlockAboveSchedule(startMinutes: startMins, endMinutes: endMins, titleSuffix: "[[\(title)]]")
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

                if !hideBottomNavForWriting {
                    bottomNavBar
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hideBottomNavForWriting ? 8 : 30)
            .ignoresSafeArea(.container, edges: .bottom)
            .animation(.easeInOut(duration: 0.24), value: hideBottomNavForWriting)

            // Floating 3-Button Vertical Stacked Nav Popup above Slot 1 (Menu Top / Forward Mid / Back Bottom)
            if isUnifiedEmbedded && showBackForwardStack && !hideBottomNavForWriting && navMode == .normal {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.16)) {
                            showBackForwardStack = false
                        }
                    }
                    .zIndex(70)

                VStack {
                    Spacer()
                    HStack {
                        UnifiedBackForwardStackPopup { action in
                            withAnimation(.easeOut(duration: 0.16)) {
                                showBackForwardStack = false
                            }
                            switch action {
                            case .menu:
                                editorController.dismissKeyboard()
                                exitNavMode()
                                (onOpenMenu ?? onReturnToLauncher)()
                            case .forward:
                                vault.goForward()
                            case .back:
                                if vault.canGoBack {
                                    vault.goBack()
                                } else {
                                    editorController.dismissKeyboard()
                                    exitNavMode()
                                    (onOpenMenu ?? onReturnToLauncher)()
                                }
                            }
                        }
                        Spacer()
                    }
                    .padding(.leading, 26)
                    .padding(.bottom, 30 + KeisakuStyle.dockHeight + 10)
                }
                .ignoresSafeArea(.container, edges: .bottom)
                .zIndex(75)
            }

            // Floating Keisaku Calendar Date Picker Popup (left-aligned flush with containers)
            if showDatePickerPopover {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.16)) {
                            showDatePickerPopover = false
                        }
                    }

                VStack(alignment: .leading, spacing: 0) {
                    ManageMeDatePickerPopover(
                        selectedDate: vault.currentDate,
                        displayMonth: $calendarDisplayMonth,
                        existingDailyDateKeys: vault.existingDailyDateKeys,
                        onSelectDate: { chosenDate in
                            withAnimation(.easeOut(duration: 0.16)) {
                                showDatePickerPopover = false
                            }
                            exitNavMode()
                            editorController.dismissKeyboard()
                            vault.loadPlannerDate(chosenDate, alsoFocusDailyNote: true)
                            snapTrigger += 1
                        }
                    )
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .topLeading)).combined(with: .modifier(active: VerticalSlideModifier(y: -8), identity: VerticalSlideModifier(y: 0))),
                            removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .topLeading)).combined(with: .modifier(active: VerticalSlideModifier(y: -8), identity: VerticalSlideModifier(y: 0)))
                        )
                    )
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 16)
                .padding(.top, 48)
                .zIndex(80)
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: isWritingInNoteArea) { _, writing in
            syncWritingLayoutState(writing)
        }
        .onDisappear {
            alarmSyncTask?.cancel()
            alarmSyncTask = nil
            writingExitDebounceTask?.cancel()
            writingExitDebounceTask = nil
        }
        .sheet(isPresented: $showMenuSheet) {
            ManageMeMenuSheet(
                vault: vault,
                plannerAlarms: plannerAlarms,
                isUnifiedEmbedded: isUnifiedEmbedded,
                onPickVaultFolder: {
                    showMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showFolderPicker = true
                    }
                },
                onReturnToLauncher: {
                    showMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        (onOpenMenu ?? onReturnToLauncher)()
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
            isBodyEditing = false
            focusedPropertyIDs.removeAll()
            isAddingProperty = false
            activeInlineTrigger = nil
            zoomedBlock = nil
            zoomedBodyDraft = ""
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
                    if showDatePickerPopover {
                        withAnimation(.easeOut(duration: 0.16)) {
                            showDatePickerPopover = false
                        }
                    }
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
                    if !showDatePickerPopover {
                        calendarDisplayMonth = vault.currentDate
                    }
                    withAnimation(.easeOut(duration: 0.18)) {
                        showDatePickerPopover.toggle()
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .light))
                        .foregroundStyle(showDatePickerPopover ? Color.keisakuAccent : Color.keisakuSub)
                        .rotationEffect(.degrees(showDatePickerPopover ? 180 : 0))
                        .animation(.easeOut(duration: 0.18), value: showDatePickerPopover)
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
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
                    .allowsHitTesting(focusedBlock == .note)

                if propertiesOpen {
                    propertiesDrawer
                        .allowsHitTesting(focusedBlock == .note)
                }

                // Always-visible divider aligned with note title (left) and Properties toggle (right)
                Rectangle()
                    .fill(Color.keisakuDivider)
                    .frame(height: 1)
                    .padding(.horizontal, 14)

                if let activeZoom = zoomedBlock {
                    blockZoomBreadcrumbBar(target: activeZoom)
                        .allowsHitTesting(focusedBlock == .note)
                }

                ZStack(alignment: .top) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            let activeNoteKey = vault.document.relativePath
                            let editorNoteKey = zoomedBlock.map { "\(activeNoteKey)#zoom:\($0.rootLineIndex)" } ?? activeNoteKey
                            let editorBinding: Binding<String> = zoomedBlock != nil
                                ? Binding(
                                    get: { zoomedBodyDraft },
                                    set: { newVal in
                                        zoomedBodyDraft = newVal
                                    }
                                )
                                : $vault.document.body

                            ObsidianLivePreviewEditor(
                                text: editorBinding,
                                noteKey: editorNoteKey,
                                foldedLines: zoomedBlock == nil ? (foldedLinesByNote[activeNoteKey] ?? []) : [],
                                controller: editorController,
                                onEditingChanged: { editing in
                                    isBodyEditing = editing
                                    if editing {
                                        focusBlock(.note)
                                    } else {
                                        activeInlineTrigger = nil
                                    }
                                },
                                onTapWikilink: { target in
                                    exitNavMode()
                                    exitBlockZoom()
                                    editorController.dismissKeyboard()
                                    vault.openWikilink(target)
                                    focusBlock(.note)
                                },
                                onTapTag: { tag in
                                    editorController.dismissKeyboard()
                                    isBodyEditing = false
                                    isTitleFocused = false
                                    navMode = .search
                                    navQuery = "#\(tag)"
                                    focusBlock(.note)
                                },
                                onTapExternalURL: { url in
                                    UIApplication.shared.open(url)
                                },
                                onTriggerChanged: { trigger in
                                    if activeInlineTrigger != trigger {
                                        withAnimation(.easeOut(duration: 0.14)) {
                                            activeInlineTrigger = trigger
                                        }
                                    }
                                },
                                onZoomIntoBlock: { lineIdx in
                                    enterBlockZoom(atLine: lineIdx)
                                },
                                onFoldedLinesChanged: { updatedSet in
                                    guard zoomedBlock == nil else { return }
                                    foldedLinesByNote[activeNoteKey] = updatedSet
                                    ManageMeFoldPersistence.saveFoldedLines(foldedLinesByNote)
                                },
                                onContentCommitted: { committedText, immediate in
                                    if zoomedBlock != nil {
                                        commitZoomedSubtree(committedText, immediate: immediate)
                                    } else if immediate {
                                        vault.saveCurrentNoteImmediately()
                                    } else {
                                        vault.scheduleSave()
                                    }
                                }
                            )
                            .allowsHitTesting(focusedBlock == .note)

                            if zoomedBlock == nil {
                                if vault.isViewingDailyNote {
                                    basesSection
                                        .allowsHitTesting(focusedBlock == .note)
                                }

                                referencesSection
                                    .allowsHitTesting(focusedBlock == .note)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                        .padding(.bottom, isWritingLayoutActive ? 220 : 24)
                    }
                    .overlay(alignment: .top) {
                        LinearGradient(
                            colors: [Color.keisakuCard, Color.keisakuCard.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 16)
                        .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottom) {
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
                .overlay(alignment: .bottom) {
                    if focusedBlock == .note && isWritingLayoutActive && navMode == .normal,
                       let trigger = activeInlineTrigger {
                        inlineTriggerPopup(for: trigger)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 6)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                            .zIndex(40)
                    }
                }

                if focusedBlock == .note && isWritingLayoutActive && navMode == .normal {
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
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded {
                if focusedBlock != .note {
                    focusBlock(.note)
                }
            }
        )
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
                        // Transfer first responder synchronously before renaming so the keyboard stays up seamlessly
                        editorController.textView?.becomeFirstResponder()
                        let trimmed = draftNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed != vault.document.displayTitle {
                            vault.renameCurrentStandaloneNote(to: draftNoteTitle)
                        }
                    }
                    .onChange(of: isTitleFocused) { _, focused in
                        if focused {
                            focusBlock(.note)
                        } else {
                            let trimmed = draftNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed != vault.document.displayTitle {
                                vault.renameCurrentStandaloneNote(to: draftNoteTitle)
                            }
                        }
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
        .padding(.vertical, 10)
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
                            onFocusChanged: { focused in
                                if focused {
                                    focusedPropertyIDs.insert(prop.id)
                                    focusBlock(.note)
                                } else {
                                    focusedPropertyIDs.remove(prop.id)
                                }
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
                            onFocusChanged: { focused in
                                if focused {
                                    focusedPropertyIDs.insert(prop.id)
                                    focusBlock(.note)
                                } else {
                                    focusedPropertyIDs.remove(prop.id)
                                }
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
                focusBlock(.note)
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

    // MARK: Logseq Block Zoom Breadcrumb Bar & Subtree Splice Helpers

    private func blockZoomBreadcrumbBar(target: LogseqBlockZoomTarget) -> some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    Button {
                        exitBlockZoom()
                    } label: {
                        Text(vault.document.displayTitle)
                            .font(.custom("Nunito-Light", size: 11.5))
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)

                    ForEach(Array(target.breadcrumbs.enumerated()), id: \.element.id) { idx, crumb in
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .light))
                            .foregroundStyle(Color.keisakuSub.opacity(0.55))

                        let isLast = (idx == target.breadcrumbs.count - 1)
                        Button {
                            if !isLast {
                                enterBlockZoom(atLine: crumb.lineIndex)
                            }
                        } label: {
                            Text(crumb.title)
                                .font(.custom(isLast ? "Nunito-Regular" : "Nunito-Light", size: 11.5))
                                .foregroundStyle(isLast ? Color.keisakuAccent : Color.keisakuSub)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                exitBlockZoom()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .light))
                    .foregroundStyle(Color.keisakuSub)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.keisakuCardOff.opacity(0.75))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.keisakuDivider)
                .frame(height: 1)
                .padding(.horizontal, 14)
        }
    }

    private func enterBlockZoom(atLine lineIndex: Int) {
        if let existing = zoomedBlock {
            commitZoomedSubtree(zoomedBodyDraft, immediate: true)
            // When clicking an ancestor breadcrumb, lineIndex is already absolute; when zooming deeper from inside zoom, map relative -> absolute
            let isAncestorCrumb = existing.breadcrumbs.contains(where: { $0.lineIndex == lineIndex })
            let targetLine = isAncestorCrumb ? lineIndex : (existing.rootLineIndex + lineIndex)
            if let computed = LogseqOutliner.computeBlockZoom(in: vault.document.body, atLine: targetLine) {
                activeInlineTrigger = nil
                zoomedBlock = computed
                zoomedBodyDraft = computed.subtreeText
                focusBlock(.note)
            }
            return
        }

        if let computed = LogseqOutliner.computeBlockZoom(in: vault.document.body, atLine: lineIndex) {
            activeInlineTrigger = nil
            zoomedBlock = computed
            zoomedBodyDraft = computed.subtreeText
            focusBlock(.note)
        }
    }

    private func commitZoomedSubtree(_ editedSubtree: String, immediate: Bool) {
        guard let currentTarget = zoomedBlock else { return }
        let spliced = LogseqOutliner.spliceZoomedSubtree(
            originalBody: vault.document.body,
            target: currentTarget,
            editedSubtree: editedSubtree
        )
        vault.document.body = spliced.body
        zoomedBlock = spliced.updatedTarget
        if immediate {
            vault.saveCurrentNoteImmediately()
        } else {
            vault.scheduleSave()
        }
    }

    private func exitBlockZoom() {
        guard zoomedBlock != nil else { return }
        commitZoomedSubtree(zoomedBodyDraft, immediate: true)
        activeInlineTrigger = nil
        zoomedBlock = nil
        zoomedBodyDraft = ""
    }

    // MARK: Logseq Linked & Unlinked References (Backlinks with 1-Tap Link)

    private var referencesSection: some View {
        let linked = vault.cachedLinkedReferences
        let unlinked = vault.cachedUnlinkedReferences
        let linkedCount = linked.reduce(0) { $0 + $1.lines.count }
        let unlinkedCount = unlinked.reduce(0) { $0 + $1.lines.count }
        let showLinked = linkedCount > 0 || !vault.isViewingDailyNote
        let showUnlinked = unlinkedCount > 0

        return Group {
            if showLinked || showUnlinked {
                VStack(alignment: .leading, spacing: 12) {
                    if showLinked {
                        VStack(alignment: .leading, spacing: 4) {
                            Button {
                                focusBlock(.note)
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    linkedRefsExpanded.toggle()
                                }
                            } label: {
                                HStack {
                                    HStack(spacing: 6) {
                                        Text("Linked References")
                                            .font(.custom("Nunito-Light", size: 12.5))
                                            .foregroundStyle(Color.keisakuText)
                                        Text("\(linkedCount)")
                                            .font(.custom("Nunito-Light", size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(linkedCount > 0 ? Color.keisakuAccent : Color.keisakuSub)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9.5, weight: .light))
                                        .foregroundStyle(linkedRefsExpanded ? Color.keisakuAccent : Color.keisakuSub)
                                        .rotationEffect(.degrees(linkedRefsExpanded ? 180 : 0))
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if linkedRefsExpanded {
                                VStack(spacing: 0) {
                                    if linked.isEmpty {
                                        Text("No linked references yet")
                                            .font(.custom("Nunito-Light", size: 11.5))
                                            .foregroundStyle(Color.keisakuSub.opacity(0.55))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 8)
                                    } else {
                                        ForEach(Array(linked.enumerated()), id: \.element.id) { gIdx, group in
                                            VStack(alignment: .leading, spacing: 5) {
                                                Button {
                                                    exitNavMode()
                                                    vault.openNote(relativePath: group.sourceRelativePath)
                                                    focusBlock(.note)
                                                } label: {
                                                    HStack(spacing: 6) {
                                                        Text(group.sourceTitle)
                                                            .font(.custom("Nunito-Regular", size: 12.5))
                                                            .foregroundStyle(Color.keisakuAccent)
                                                            .lineLimit(1)
                                                        Spacer(minLength: 4)
                                                        Text("\(group.lines.count)")
                                                            .font(.custom("Nunito-Light", size: 10))
                                                            .monospacedDigit()
                                                            .foregroundStyle(Color.keisakuSub)
                                                    }
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)

                                                ForEach(group.lines) { refLine in
                                                    Button {
                                                        exitNavMode()
                                                        vault.openNote(relativePath: group.sourceRelativePath)
                                                        focusBlock(.note)
                                                    } label: {
                                                        HStack(alignment: .top, spacing: 6) {
                                                            Circle()
                                                                .fill(Color.keisakuSub.opacity(0.6))
                                                                .frame(width: 3.5, height: 3.5)
                                                                .padding(.top, 6.5)
                                                            Text(refLine.text)
                                                                .font(.custom("Nunito-Light", size: 12))
                                                                .foregroundStyle(Color.keisakuText.opacity(0.9))
                                                                .multilineTextAlignment(.leading)
                                                                .lineLimit(3)
                                                            Spacer(minLength: 0)
                                                        }
                                                        .contentShape(Rectangle())
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 9)

                                            if gIdx < linked.count - 1 {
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

                    if showUnlinked {
                        VStack(alignment: .leading, spacing: 4) {
                            Button {
                                focusBlock(.note)
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    unlinkedRefsExpanded.toggle()
                                }
                            } label: {
                                HStack {
                                    HStack(spacing: 6) {
                                        Text("Unlinked References")
                                            .font(.custom("Nunito-Light", size: 12.5))
                                            .foregroundStyle(Color.keisakuSub)
                                        Text("\(unlinkedCount)")
                                            .font(.custom("Nunito-Light", size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(Color.keisakuSub)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9.5, weight: .light))
                                        .foregroundStyle(unlinkedRefsExpanded ? Color.keisakuAccent : Color.keisakuSub)
                                        .rotationEffect(.degrees(unlinkedRefsExpanded ? 180 : 0))
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if unlinkedRefsExpanded {
                                VStack(spacing: 0) {
                                    ForEach(Array(unlinked.enumerated()), id: \.element.id) { gIdx, group in
                                        VStack(alignment: .leading, spacing: 6) {
                                            Button {
                                                exitNavMode()
                                                vault.openNote(relativePath: group.sourceRelativePath)
                                                focusBlock(.note)
                                            } label: {
                                                Text(group.sourceTitle)
                                                    .font(.custom("Nunito-Regular", size: 12))
                                                    .foregroundStyle(Color.keisakuText)
                                                    .lineLimit(1)
                                            }
                                            .buttonStyle(.plain)

                                            ForEach(group.lines) { refLine in
                                                HStack(alignment: .center, spacing: 8) {
                                                    Text(refLine.text)
                                                        .font(.custom("Nunito-Light", size: 11.8))
                                                        .foregroundStyle(Color.keisakuSub)
                                                        .lineLimit(2)
                                                    Spacer(minLength: 4)
                                                    Button {
                                                        vault.linkUnlinkedMention(
                                                            in: group.sourceRelativePath,
                                                            lineIndex: refLine.lineIndex,
                                                            matchedTerm: refLine.matchedTerm
                                                        )
                                                    } label: {
                                                        Text("Link")
                                                            .font(.custom("Nunito-Light", size: 10.5))
                                                            .foregroundStyle(Color.keisakuAccent)
                                                            .padding(.horizontal, 9)
                                                            .padding(.vertical, 3)
                                                            .overlay(
                                                                Capsule()
                                                                    .strokeBorder(Color.keisakuAccent.opacity(0.5), lineWidth: KeisakuStyle.strokeWidth)
                                                            )
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                        }
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 9)

                                        if gIdx < unlinked.count - 1 {
                                            Rectangle()
                                                .fill(Color.keisakuDivider)
                                                .frame(height: 1)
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
                .padding(.top, 4)
            }
        }
    }

    // MARK: Logseq Inline Floating Autocomplete Overlay (`/`, `[[`, `#`)

    private struct LogseqSlashItem: Identifiable {
        let id: String
        let title: String
        let category: String
        let keywords: String
        let apply: (NSRange) -> Void
    }

    private func slashItems() -> [LogseqSlashItem] {
        let cal = Calendar.current
        let todayStr = ObsidianDateHelper.formatDMY(Date())
        let tomorrowStr = ObsidianDateHelper.formatDMY(cal.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        let yesterdayStr = ObsidianDateHelper.formatDMY(cal.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        let hr = cal.component(.hour, from: Date())
        let nowBlock = String(format: "%02d:00-%02d:00 ", hr, (hr + 1) % 24)
        let nowClock = ObsidianDateHelper.timeFormatter.string(from: Date())

        return [
            LogseqSlashItem(id: "todo", title: "TODO task", category: "Task", keywords: "todo workflow") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "TODO ")
            },
            LogseqSlashItem(id: "doing", title: "DOING in progress", category: "Task", keywords: "doing active") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "DOING ")
            },
            LogseqSlashItem(id: "later", title: "LATER workflow", category: "Task", keywords: "later defer") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "LATER ")
            },
            LogseqSlashItem(id: "now", title: "NOW current task", category: "Task", keywords: "now active") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "NOW ")
            },
            LogseqSlashItem(id: "waiting", title: "WAITING blocked", category: "Task", keywords: "waiting hold") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "WAITING ")
            },
            LogseqSlashItem(id: "task", title: "Checkbox (- [ ])", category: "Task", keywords: "checkbox check") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "- [ ] ")
            },
            LogseqSlashItem(id: "time", title: "Time block (\(nowBlock.trimmingCharacters(in: .whitespaces)))", category: "Planner", keywords: "schedule block") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: nowBlock)
            },
            LogseqSlashItem(id: "currenttime", title: "Current time (\(nowClock))", category: "Date", keywords: "clock now") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "\(nowClock) ")
            },
            LogseqSlashItem(id: "today", title: "Today ([[\(todayStr)]])", category: "Date", keywords: "date daily") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "[[\(todayStr)]] ")
            },
            LogseqSlashItem(id: "tomorrow", title: "Tomorrow ([[\(tomorrowStr)]])", category: "Date", keywords: "date daily") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "[[\(tomorrowStr)]] ")
            },
            LogseqSlashItem(id: "yesterday", title: "Yesterday ([[\(yesterdayStr)]])", category: "Date", keywords: "date daily") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "[[\(yesterdayStr)]] ")
            },
            LogseqSlashItem(id: "priority", title: "Priority A ([#A])", category: "Task", keywords: "urgent abc") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "[#A] ")
            },
            LogseqSlashItem(id: "h1", title: "Heading 1", category: "Format", keywords: "heading title") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "# ")
            },
            LogseqSlashItem(id: "h2", title: "Heading 2", category: "Format", keywords: "heading section") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "## ")
            },
            LogseqSlashItem(id: "h3", title: "Heading 3", category: "Format", keywords: "heading sub") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "### ")
            },
            LogseqSlashItem(id: "quote", title: "Quote block", category: "Block", keywords: "blockquote") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "> ")
            },
            LogseqSlashItem(id: "callout", title: "Callout note", category: "Block", keywords: "note info") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "> **Note:** ")
            },
            LogseqSlashItem(id: "code", title: "Inline code", category: "Format", keywords: "monospace") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "``", cursorOffsetFromEnd: -1)
            },
            LogseqSlashItem(id: "highlight", title: "Highlight (==)", category: "Format", keywords: "mark yellow") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "====", cursorOffsetFromEnd: -2)
            },
            LogseqSlashItem(id: "divider", title: "Horizontal divider (---)", category: "Block", keywords: "line hr rule") { r in
                vault.recordUndoSnapshot()
                editorController.replaceTriggerRange(r, with: "---\n")
            },
            LogseqSlashItem(id: "template", title: "Insert daily template", category: "Template", keywords: "daily") { r in
                vault.recordUndoSnapshot()
                let tpl = vault.activeDailyTemplateBody(for: vault.currentDate)
                editorController.replaceTriggerRange(r, with: tpl)
            },
            LogseqSlashItem(id: "zoom", title: "Zoom into current block", category: "Outliner", keywords: "focus subtree") { r in
                editorController.replaceTriggerRange(r, with: "")
                if let idx = editorController.currentLineIndex() {
                    enterBlockZoom(atLine: idx)
                }
            }
        ]
    }

    @ViewBuilder
    private func inlineTriggerPopup(for trigger: LogseqInlineTrigger) -> some View {
        VStack(spacing: 0) {
            switch trigger {
            case .slash(let query, let range):
                let q = query.lowercased()
                let matches = slashItems().filter {
                    q.isEmpty || $0.id.contains(q) || $0.title.lowercased().contains(q) || $0.keywords.contains(q)
                }
                if !matches.isEmpty {
                    triggerPopupShell(header: "SLASH COMMANDS") {
                        ForEach(Array(matches.prefix(10).enumerated()), id: \.element.id) { idx, item in
                            Button {
                                item.apply(range)
                                activeInlineTrigger = nil
                            } label: {
                                HStack(spacing: 8) {
                                    Text("/\(item.id)")
                                        .font(.custom("Nunito-Regular", size: 12.5))
                                        .foregroundStyle(Color.keisakuAccent)
                                    Text(item.title)
                                        .font(.custom("Nunito-Light", size: 12.5))
                                        .foregroundStyle(Color.keisakuText)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(item.category)
                                        .font(.custom("Nunito-Light", size: 9.5))
                                        .foregroundStyle(Color.keisakuSub)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7.5)
                                .background(
                                    idx == 0 ? Color.keisakuAccent.opacity(0.09) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

            case .wikilink(let query, let range):
                let q = query.trimmingCharacters(in: .whitespaces).lowercased()
                let matches = vault.baseRecords.filter { rec in
                    q.isEmpty || rec.title.lowercased().contains(q)
                }
                let hasExact = matches.contains(where: { $0.title.lowercased() == q })
                triggerPopupShell(header: "LINK PAGE") {
                    ForEach(Array(matches.prefix(10).enumerated()), id: \.element.id) { idx, rec in
                        Button {
                            vault.recordUndoSnapshot()
                            editorController.replaceTriggerRange(range, with: "[[\(rec.title)]]")
                            activeInlineTrigger = nil
                        } label: {
                            HStack(spacing: 8) {
                                Text(rec.title)
                                    .font(.custom("Nunito-Light", size: 12.5))
                                    .foregroundStyle(idx == 0 ? Color.keisakuAccent : Color.keisakuText)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(ObsidianDateHelper.isDailyNoteTitle(rec.title) ? "Daily" : "Page")
                                    .font(.custom("Nunito-Light", size: 9.5))
                                    .foregroundStyle(Color.keisakuSub)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7.5)
                            .background(
                                idx == 0 ? Color.keisakuAccent.opacity(0.09) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if !q.isEmpty && !hasExact {
                        let cleanNew = query.trimmingCharacters(in: .whitespaces)
                        Button {
                            vault.recordUndoSnapshot()
                            editorController.replaceTriggerRange(range, with: "[[\(cleanNew)]]")
                            activeInlineTrigger = nil
                        } label: {
                            HStack(spacing: 6) {
                                Text("+ Create [[\(cleanNew)]]")
                                    .font(.custom("Nunito-Light", size: 12.5))
                                    .foregroundStyle(Color.keisakuAccent)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

            case .tag(let query, let range):
                let q = query.lowercased()
                let matches = vault.cachedAllTags.filter { q.isEmpty || $0.lowercased().contains(q) }
                let hasExact = matches.contains(where: { $0.lowercased() == q })
                if !matches.isEmpty || !q.isEmpty {
                    triggerPopupShell(header: "TAGS") {
                        ForEach(Array(matches.prefix(10).enumerated()), id: \.element) { idx, tag in
                            Button {
                                vault.recordUndoSnapshot()
                                editorController.replaceTriggerRange(range, with: "#\(tag) ")
                                activeInlineTrigger = nil
                            } label: {
                                HStack(spacing: 6) {
                                    Text("#\(tag)")
                                        .font(.custom("Nunito-Light", size: 12.5))
                                        .foregroundStyle(idx == 0 ? Color.keisakuAccent : Color.keisakuText)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7.5)
                                .background(
                                    idx == 0 ? Color.keisakuAccent.opacity(0.09) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if !q.isEmpty && !hasExact {
                            Button {
                                vault.recordUndoSnapshot()
                                editorController.replaceTriggerRange(range, with: "#\(query) ")
                                activeInlineTrigger = nil
                            } label: {
                                HStack(spacing: 6) {
                                    Text("+ Add #\(query)")
                                        .font(.custom("Nunito-Light", size: 12.5))
                                        .foregroundStyle(Color.keisakuAccent)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7.5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func triggerPopupShell<Content: View>(header: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(header)
                    .font(.custom("Nunito-Light", size: 9.5))
                    .tracking(0.9)
                    .foregroundStyle(Color.keisakuSub)
                Spacer()
                Button {
                    activeInlineTrigger = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .light))
                        .foregroundStyle(Color.keisakuSub)
                        .frame(width: 20, height: 18)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.keisakuDivider).frame(height: 1)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    content()
                }
                .padding(5)
            }
            .frame(maxHeight: 168)
        }
        .background(Color(red: 22/255, green: 22/255, blue: 25/255), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .shadow(color: Color.black.opacity(0.60), radius: 14, y: -4)
    }

    // MARK: Bottom Obsidian + Logseq Outliner Formatting Toolbar (Uniform 17pt Vector Icons + Keyboard Collapse)

    private var obsidianFormattingToolbar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    toolbarVectorButton(.slash) {
                        vault.recordUndoSnapshot()
                        editorController.insertWrapped(open: "/", close: "")
                    }
                    toolbarVectorButton(.indent) {
                        vault.recordUndoSnapshot()
                        editorController.indentCurrentBlock()
                    }
                    toolbarVectorButton(.outdent) {
                        vault.recordUndoSnapshot()
                        editorController.outdentCurrentBlock()
                    }
                    toolbarVectorButton(.moveUp) {
                        vault.recordUndoSnapshot()
                        editorController.moveCurrentBlockUp()
                    }
                    toolbarVectorButton(.moveDown) {
                        vault.recordUndoSnapshot()
                        editorController.moveCurrentBlockDown()
                    }
                    toolbarVectorButton(.cycleTask) {
                        vault.recordUndoSnapshot()
                        editorController.cycleTaskStateOnCurrentLine()
                    }
                    toolbarVectorButton(.clock) {
                        let hr = Calendar.current.component(.hour, from: Date())
                        let h1 = String(format: "%02d:00", hr)
                        let h2 = String(format: "%02d:00", (hr + 1) % 24)
                        vault.recordUndoSnapshot()
                        editorController.insertWrapped(open: "\(h1)-\(h2) ", close: "")
                    }
                    toolbarVectorButton(.wikilink) {
                        vault.recordUndoSnapshot()
                        editorController.insertWrapped(open: "[[", close: "]]")
                    }
                    toolbarVectorButton(.bullet) {
                        vault.recordUndoSnapshot()
                        editorController.prefixCurrentLine("- ")
                    }
                    toolbarVectorButton(.checkbox) {
                        vault.recordUndoSnapshot()
                        editorController.prefixCurrentLine("- [ ] ")
                    }
                    toolbarVectorButton(.heading) {
                        vault.recordUndoSnapshot()
                        editorController.prefixCurrentLine("## ")
                    }
                    toolbarVectorButton(.bold) {
                        vault.recordUndoSnapshot()
                        editorController.insertWrapped(open: "**", close: "**")
                    }
                    toolbarVectorButton(.italic) {
                        vault.recordUndoSnapshot()
                        editorController.insertWrapped(open: "*", close: "*")
                    }
                    toolbarVectorButton(.quote) {
                        vault.recordUndoSnapshot()
                        editorController.prefixCurrentLine("> ")
                    }
                    toolbarVectorButton(.zoomBlock) {
                        if zoomedBlock != nil {
                            exitBlockZoom()
                        } else if let idx = editorController.currentLineIndex() {
                            enterBlockZoom(atLine: idx)
                        }
                    }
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
                activeInlineTrigger = nil
                editorController.dismissKeyboard()
                isBodyEditing = false
                focusedPropertyIDs.removeAll()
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
            },
            ManageMeCommand(id: "redo", title: "Redo", category: "Editor") {
                vault.redoCurrentNote()
            },
            ManageMeCommand(id: "copy", title: "Copy note / selection", category: "Editor") {
                let copied = editorController.copySelectionOrAll()
                UIPasteboard.general.string = copied.isEmpty ? vault.document.body : copied
            },
            ManageMeCommand(id: "cut", title: "Cut selection / line", category: "Editor") {
                vault.recordUndoSnapshot()
                if let cut = editorController.cutSelectionOrCurrentLine() {
                    UIPasteboard.general.string = cut
                }
            },
            ManageMeCommand(id: "paste", title: "Paste from clipboard", category: "Editor") {
                guard let clip = UIPasteboard.general.string, !clip.isEmpty else { return }
                vault.recordUndoSnapshot()
                editorController.pasteAtCursor(clip)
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
                editorController.dismissKeyboard()
                isBodyEditing = false
            focusedPropertyIDs.removeAll()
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
                let hr = Calendar.current.component(.hour, from: Date())
                vault.recordUndoSnapshot()
                editorController.appendLineAndFocus(String(format: "%02d:00-%02d:00 ", hr, (hr + 1) % 24))
            },
            ManageMeCommand(id: "insert-task", title: "Insert task checkbox", category: "Editor") {
                vault.recordUndoSnapshot()
                editorController.appendLineAndFocus("- [ ] ")
            },
            ManageMeCommand(id: "insert-heading", title: "Insert heading", category: "Editor") {
                vault.recordUndoSnapshot()
                editorController.appendLineAndFocus("## ")
            },
            ManageMeCommand(id: "insert-wikilink", title: "Insert wikilink [[]]", category: "Editor") {
                vault.recordUndoSnapshot()
                editorController.insertWrapped(open: "[[", close: "]]")
            },
            ManageMeCommand(id: "zoom-block", title: "Zoom into current block", category: "Outliner") {
                if let idx = editorController.currentLineIndex() {
                    enterBlockZoom(atLine: idx)
                }
            },
            ManageMeCommand(id: "zoom-out", title: "Zoom out to full note", category: "Outliner") {
                exitBlockZoom()
            },
            ManageMeCommand(id: "indent-block", title: "Indent block (subtree)", category: "Outliner") {
                vault.recordUndoSnapshot()
                editorController.indentCurrentBlock()
            },
            ManageMeCommand(id: "outdent-block", title: "Outdent block (subtree)", category: "Outliner") {
                vault.recordUndoSnapshot()
                editorController.outdentCurrentBlock()
            },
            ManageMeCommand(id: "move-block-up", title: "Move block up", category: "Outliner") {
                vault.recordUndoSnapshot()
                editorController.moveCurrentBlockUp()
            },
            ManageMeCommand(id: "move-block-down", title: "Move block down", category: "Outliner") {
                vault.recordUndoSnapshot()
                editorController.moveCurrentBlockDown()
            },
            ManageMeCommand(id: "cycle-task", title: "Cycle task state (TODO/DOING/DONE)", category: "Outliner") {
                vault.recordUndoSnapshot()
                editorController.cycleTaskStateOnCurrentLine()
            },
            ManageMeCommand(id: "cycle-priority", title: "Cycle priority ([#A]/[#B]/[#C])", category: "Outliner") {
                vault.recordUndoSnapshot()
                editorController.cyclePriorityOnCurrentLine()
            },
            ManageMeCommand(id: "collapse-blocks", title: "Collapse all blocks", category: "Outliner") {
                editorController.collapseAllBlocks()
            },
            ManageMeCommand(id: "expand-blocks", title: "Expand all blocks", category: "Outliner") {
                editorController.expandAllBlocks()
            },
            ManageMeCommand(id: "toggle-props", title: "Toggle YAML properties", category: "Note") {
                withAnimation(.easeInOut(duration: 0.22)) { propertiesOpen.toggle() }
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
                let tagStripped = q.hasPrefix("#") ? String(q.dropFirst()) : q
                let matches = vault.baseRecords.filter { rec in
                    if q.isEmpty { return true }
                    if rec.title.lowercased().contains(q) { return true }
                    if rec.body.lowercased().contains(q) { return true }
                    if !tagStripped.isEmpty && rec.tags.contains(where: { $0.lowercased().contains(tagStripped) }) { return true }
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

    // MARK: - Unified Mode B Sub-Screen Nav Bar (4/5 Left Capsule + 1/5 Yellow Start/Stop Circle) / Standalone Fallback

    @ViewBuilder
    private var bottomNavBar: some View {
        if isUnifiedEmbedded {
            HStack(spacing: KeisakuStyle.dockGap) {
                HStack(spacing: 0) {
                    if navMode == .normal {
                        unifiedSubIconButton(.backForward, isActive: showBackForwardStack) {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                showBackForwardStack.toggle()
                            }
                        }
                        unifiedSubIconButton(.plus) {
                            showBackForwardStack = false
                            createPlainNoteAndFocusTitle()
                        }
                        unifiedSubIconButton(.search) {
                            showBackForwardStack = false
                            enterNavMode(.search)
                        }
                        unifiedSubIconButton(.command) {
                            showBackForwardStack = false
                            enterNavMode(.command)
                        }
                    } else {
                        navPaletteInputRow
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: KeisakuStyle.dockHeight)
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

                UnifiedMiniStartButton(
                    isRunning: isPracticeRunning,
                    isDisabled: isPracticeStartDisabled,
                    action: {
                        showBackForwardStack = false
                        onTogglePractice?()
                    }
                )
            }
        } else {
            HStack(spacing: 0) {
                if navMode == .normal {
                    navIconButton(.back) { vault.goBack() }
                    navIconButton(.forward) { vault.goForward() }
                    navIconButton(.newNote) { createPlainNoteAndFocusTitle() }
                    navIconButton(.search) { enterNavMode(.search) }
                    navIconButton(.command) { enterNavMode(.command) }
                } else {
                    navPaletteInputRow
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
    }

    private var navPaletteInputRow: some View {
        HStack(spacing: 9) {
            if navMode == .command {
                ManageMeNavVectorIcon(kind: .command)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(Color.keisakuAccent)
            } else {
                Image(systemName: navMode == .search ? "magnifyingglass" : "trash")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Color.keisakuAccent)
            }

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

    private func unifiedSubIconButton(
        _ kind: UnifiedNavIconKind,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            UnifiedNavVectorIcon(kind: kind, strokeWidth: 1.5)
                .frame(width: 21, height: 21)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(UnifiedNavIconButtonStyle(active: isActive))
    }

    private func navIconButton(_ kind: ManageMeNavIconKind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ManageMeNavVectorIcon(kind: kind)
                .frame(width: 22, height: 22)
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
            editorController.dismissKeyboard()
            isBodyEditing = false
            focusedPropertyIDs.removeAll()
            isTitleFocused = false
            exitNavMode()
        } else {
            snapTrigger += 1
        }
    }

    private func stepPlannerDate(by days: Int) {
        if let next = Calendar.current.date(byAdding: .day, value: days, to: vault.currentDate) {
            editorController.dismissKeyboard()
            isBodyEditing = false
            focusedPropertyIDs.removeAll()
            vault.loadPlannerDate(next, alsoFocusDailyNote: false)
        }
    }

    private func createPlainNoteAndFocusTitle() {
        exitNavMode()
        editorController.dismissKeyboard()
        isBodyEditing = false
        vault.createNewPlainNote()
        draftNoteTitle = ""
        focusBlock(.note)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            isTitleFocused = true
        }
    }

    private func enterNavMode(_ mode: NavPaletteMode) {
        showBackForwardStack = false
        editorController.dismissKeyboard()
        isBodyEditing = false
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
    let todayItems: [ObsidianBaseRecord]
    let dateKey: Int
    let isPlannerFocused: Bool
    let isCollapsed: Bool
    let snapTrigger: Int
    let zoomCommandFactor: CGFloat
    let zoomCommandTrigger: Int
    let onFocusPlanner: () -> Void
    let onDoubleTapOpenSource: (String) -> Void
    let onToggleComplete: (DayPlannerBlock) -> Void
    let onCommitTimeChange: (DayPlannerBlock, Int, Int) -> Void
    let onCommitBatchTimeChanges: ([(DayPlannerBlock, Int, Int)]) -> Void
    let onCreateBlockAboveSchedule: (Int, Int) -> Void
    let onDropTodayItemAboveSchedule: (String, Int, Int) -> Void

    @State private var hourHeight: CGFloat = 54
    @State private var pinchBaseHourHeight: CGFloat = 54
    @State private var selectedBlockID: String? = nil
    @State private var multiSelectedIDs: Set<String> = []
    @State private var isGroupDragging: Bool = false
    @State private var groupDragDeltaMins: Int = 0
    @State private var groupVisualDY: CGFloat = 0
    @State private var singleDragBlockID: String? = nil
    @State private var singleDragDeltaMins: Int = 0
    @State private var singleDragVisualDY: CGFloat = 0
    @State private var singleDragDidMove: Bool = false
    @State private var draftBlockStart: Int? = nil
    @State private var draftBlockVisualY: CGFloat? = nil
    @State private var allDayDrawerOpen: Bool = false
    @State private var draggingTodayTitle: String? = nil
    @State private var draggingTodayStartMins: Int = 540
    @State private var draggingTodayOverlayY: CGFloat = 0
    @State private var scrollMetrics = PlannerScrollMetrics()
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

    private func snap5(_ mins: CGFloat) -> Int {
        Int((mins / 5.0).rounded()) * 5
    }

    private func hitTestBlock(at contentPoint: CGPoint, scrollWidth: CGFloat) -> DayPlannerBlock? {
        let pxPerMin = hourHeight / 60.0
        let outerPad: CGFloat = 14
        let trackLeft: CGFloat = 46
        let trackWidth = max(40, (scrollWidth - outerPad * 2) - trackLeft)
        let localX = contentPoint.x - outerPad

        for block in blocks.reversed() {
            let colCount = max(1, block.colCount)
            let colGap: CGFloat = 4
            let colWidth = (trackWidth - CGFloat(colCount - 1) * colGap) / CGFloat(colCount)
            let colX = trackLeft + CGFloat(block.colIndex) * (colWidth + colGap)
            let topY = CGFloat(block.startMinutes) * pxPerMin + 1
            let blockH = max(28, CGFloat(max(block.startMinutes + 10, block.endMinutes) - block.startMinutes) * pxPerMin - 2)
            let rect = CGRect(x: colX, y: topY, width: colWidth, height: blockH)
            if rect.contains(CGPoint(x: localX, y: contentPoint.y)) {
                return block
            }
        }
        return nil
    }

    private func handleNativeLongPressBegan(at pt: CGPoint, scrollWidth: CGFloat) {
        guard isPlannerFocused else { return }
        let pxPerMin = hourHeight / 60.0
        plannerIdleTask?.cancel()
        activeBlockInteraction = true

        if let hit = hitTestBlock(at: pt, scrollWidth: scrollWidth) {
            if multiSelectedIDs.contains(hit.id) {
                isGroupDragging = true
                groupDragDeltaMins = 0
                groupVisualDY = 0
            } else {
                singleDragBlockID = hit.id
                singleDragDeltaMins = 0
                singleDragVisualDY = 0
                singleDragDidMove = false
                selectedBlockID = hit.id
            }
        } else {
            selectedBlockID = nil
            multiSelectedIDs.removeAll()
            let snapped = max(0, min(1410, snap5(pt.y / max(0.1, pxPerMin))))
            draftBlockStart = snapped
            draftBlockVisualY = max(1, min(1410 * pxPerMin + 1, pt.y))
        }
    }

    private func handleNativeLongPressChanged(at pt: CGPoint, dy: CGFloat) {
        let pxPerMin = hourHeight / 60.0

        if isGroupDragging {
            let selectedBlocks = blocks.filter { multiSelectedIDs.contains($0.id) }
            guard !selectedBlocks.isEmpty else { return }
            let minStart = selectedBlocks.map(\.startMinutes).min() ?? 0
            let maxEnd = selectedBlocks.map { max($0.startMinutes + 10, $0.endMinutes) }.max() ?? 1440
            let rawDelta = snap5(dy / max(0.1, pxPerMin))
            groupDragDeltaMins = max(-minStart, min(1440 - maxEnd, rawDelta))
            let minDY = -CGFloat(minStart) * pxPerMin
            let maxDY = CGFloat(1440 - maxEnd) * pxPerMin
            groupVisualDY = max(minDY, min(maxDY, dy))
        } else if let dragID = singleDragBlockID, let blk = blocks.first(where: { $0.id == dragID }) {
            if abs(dy) >= 4 { singleDragDidMove = true }
            let dur = max(10, blk.endMinutes - blk.startMinutes)
            let minDY = -CGFloat(blk.startMinutes) * pxPerMin
            let maxDY = CGFloat(1440 - dur - blk.startMinutes) * pxPerMin
            singleDragVisualDY = max(minDY, min(maxDY, dy))
            let rawDelta = snap5(dy / max(0.1, pxPerMin))
            singleDragDeltaMins = max(-blk.startMinutes, min(1440 - dur - blk.startMinutes, rawDelta))
        } else if draftBlockStart != nil {
            let clampedY = max(1, min(1410 * pxPerMin + 1, pt.y))
            draftBlockVisualY = clampedY
            draftBlockStart = max(0, min(1410, snap5(clampedY / max(0.1, pxPerMin))))
        }
    }

    private func handleNativeLongPressEnded() {
        activeBlockInteraction = false

        if isGroupDragging {
            let delta = groupDragDeltaMins
            isGroupDragging = false
            groupDragDeltaMins = 0
            groupVisualDY = 0
            if delta != 0 {
                let updates: [(DayPlannerBlock, Int, Int)] = blocks
                    .filter { multiSelectedIDs.contains($0.id) }
                    .map { blk in
                        let dur = max(10, blk.endMinutes - blk.startMinutes)
                        let ns = blk.startMinutes + delta
                        return (blk, ns, ns + dur)
                    }
                onCommitBatchTimeChanges(updates)
            }
        } else if let dragID = singleDragBlockID {
            let delta = singleDragDeltaMins
            let moved = singleDragDidMove
            singleDragBlockID = nil
            singleDragDeltaMins = 0
            singleDragVisualDY = 0
            singleDragDidMove = false
            if let blk = blocks.first(where: { $0.id == dragID }) {
                if !moved && delta == 0 {
                    // Long-pressed & released without moving -> enter dotted multi-select mode
                    selectedBlockID = nil
                    multiSelectedIDs = [blk.id]
                } else if delta != 0 {
                    let dur = max(10, blk.endMinutes - blk.startMinutes)
                    let ns = blk.startMinutes + delta
                    onCommitTimeChange(blk, ns, ns + dur)
                }
            }
        } else if let finalStart = draftBlockStart {
            draftBlockStart = nil
            draftBlockVisualY = nil
            onCreateBlockAboveSchedule(finalStart, finalStart + 30)
        }

        scheduleAutoSnap()
    }

    var body: some View {
        let hasTodayItems = !todayItems.isEmpty
        let plannerTopInset: CGFloat = hasTodayItems ? 42 : 28

        return GeometryReader { cardGeo in
            let _ = { scrollMetrics.globalTopY = cardGeo.frame(in: .global).minY }()
            ZStack(alignment: .top) {
                PlannerZoomScrollView(
                    hourHeight: $hourHeight,
                    minHourHeight: 28,
                    maxHourHeight: 130,
                    topInset: plannerTopInset,
                    bottomInset: 28,
                    snapTrigger: snapTrigger + localSnapTrigger,
                    isInteractionBlocked: activeBlockInteraction || isCollapsed,
                    isLongPressEnabled: isPlannerFocused && !isCollapsed,
                    scrollMetrics: scrollMetrics,
                    onUserInteractionEnded: {
                        scheduleAutoSnap()
                    },
                    onUserInteractionBegan: {
                        plannerIdleTask?.cancel()
                    },
                    onLongPressBegan: { pt, width in
                        handleNativeLongPressBegan(at: pt, scrollWidth: width)
                    },
                    onLongPressChanged: { pt, dy in
                        handleNativeLongPressChanged(at: pt, dy: dy)
                    },
                    onLongPressEnded: { _, _ in
                        handleNativeLongPressEnded()
                    }
                ) {
                ZStack(alignment: .topLeading) {
                    // Hour grid: 00:00 .. 23:00 + closing 00:00 (symmetric 28pt top & bottom inset)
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
                    }

                    // Current-time yellow indicator bar (dot at 36pt, connected directly to bar, right-aligned flush to Today toggle & blocks)
                    let nowMinutes = currentMinutesOfDay(nowDate)
                    let nowY = (CGFloat(nowMinutes) / 60.0) * hourHeight
                    HStack(spacing: 0) {
                        Circle()
                            .fill(Color.keisakuAccent)
                            .frame(width: 6, height: 6)
                        Rectangle()
                            .fill(Color.keisakuAccent.opacity(0.78))
                            .frame(height: 1)
                    }
                    .padding(.leading, 36)
                    .offset(y: nowY - 3)
                    .allowsHitTesting(false)

                    // Interactive Schedule Blocks (with side-by-side overlap layout)
                    GeometryReader { trackGeo in
                        let trackLeft: CGFloat = 46
                        let trackWidth = max(40, trackGeo.size.width - trackLeft)
                        let pxPerMin = hourHeight / 60.0

                        let todayKey = ObsidianDateHelper.dateKey(for: nowDate)
                        ForEach(blocks) { block in
                            let colCount = max(1, block.colCount)
                            let colGap: CGFloat = 4
                            let colWidth = (trackWidth - CGFloat(colCount - 1) * colGap) / CGFloat(colCount)
                            let colX = trackLeft + CGFloat(block.colIndex) * (colWidth + colGap)

                            let isMultiSelected = multiSelectedIDs.contains(block.id)
                            let isSingleDraggingThis = (singleDragBlockID == block.id)
                            let isGroupDraggingThis = (isGroupDragging && isMultiSelected)
                            let activeExternalDelta = isGroupDraggingThis ? groupDragDeltaMins : (isSingleDraggingThis ? singleDragDeltaMins : 0)
                            let activeExternalDY = isGroupDraggingThis ? groupVisualDY : (isSingleDraggingThis ? singleDragVisualDY : 0)
                            let blockEnd = max(block.startMinutes + 10, block.endMinutes)
                            let isPastBlock = !block.isCompleted && (dateKey < todayKey || (dateKey == todayKey && blockEnd <= nowMinutes))

                            PlannerBlockCardView(
                                block: block,
                                pxPerMin: pxPerMin,
                                width: colWidth,
                                xOffset: colX,
                                isSelected: !isMultiSelected && multiSelectedIDs.isEmpty && selectedBlockID == block.id,
                                isMultiSelected: isMultiSelected,
                                isPast: isPastBlock,
                                isExternallyDragging: isGroupDraggingThis || isSingleDraggingThis,
                                externalDeltaMins: activeExternalDelta,
                                externalVisualDY: activeExternalDY,
                                onTapSelect: {
                                    if !isPlannerFocused {
                                        onFocusPlanner()
                                    } else if !multiSelectedIDs.isEmpty {
                                        if multiSelectedIDs.contains(block.id) {
                                            multiSelectedIDs.remove(block.id)
                                        } else {
                                            multiSelectedIDs.insert(block.id)
                                        }
                                        selectedBlockID = nil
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
                                    } else {
                                        scheduleAutoSnap()
                                    }
                                },
                                onCommitTimeChange: { newStart, newEnd in
                                    onCommitTimeChange(block, newStart, newEnd)
                                }
                            )
                        }

                        // Live 30-min draft block while long-pressing & dragging on empty timeline space
                        if let draftStart = draftBlockStart {
                            let draftEnd = draftStart + 30
                            let draftH = max(28, 30 * pxPerMin - 2)
                            let draftTop = draftBlockVisualY ?? (CGFloat(draftStart) * pxPerMin + 1)
                            let draftLabel = "\(DayPlannerBlock.formatMinutes(draftStart))-\(DayPlannerBlock.formatMinutes(draftEnd))"
                            Text(draftLabel)
                                .font(.custom("Nunito-Light", size: 10))
                                .monospacedDigit()
                                .foregroundStyle(Color.keisakuAccent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 10)
                                .padding(.trailing, 7)
                                .padding(.top, 6)
                                .frame(width: trackWidth, height: draftH, alignment: .topLeading)
                                .background(
                                    Color(red: 24/255, green: 24/255, blue: 28/255).opacity(0.86),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                                )
                                .scaleEffect(1.02)
                                .shadow(color: Color.black.opacity(0.55), radius: 14, y: 8)
                                .offset(x: trackLeft, y: draftTop)
                                .zIndex(25)
                                .allowsHitTesting(false)
                        }
                    }
                    .allowsHitTesting(isPlannerFocused)
                }
                .frame(height: 24 * hourHeight + 1)
                .padding(.horizontal, 14)
                .contentShape(Rectangle())
                .onTapGesture {
                    if !isPlannerFocused {
                        onFocusPlanner()
                    } else if selectedBlockID != nil || !multiSelectedIDs.isEmpty {
                        selectedBlockID = nil
                        multiSelectedIDs.removeAll()
                    }
                    scheduleAutoSnap()
                }
            }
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
            .onChange(of: zoomCommandTrigger) { _, _ in
                hourHeight = min(130, max(28, hourHeight * zoomCommandFactor))
                scheduleAutoSnap()
            }
            .onChange(of: dateKey) { _, _ in
                selectedBlockID = nil
                multiSelectedIDs.removeAll()
                isGroupDragging = false
                groupDragDeltaMins = 0
                groupVisualDY = 0
                singleDragBlockID = nil
                singleDragDeltaMins = 0
                singleDragVisualDY = 0
                draftBlockStart = nil
                draftBlockVisualY = nil
            }
            .onDisappear {
                plannerIdleTask?.cancel()
                resizeSnapTask?.cancel()
            }

            // Top & bottom fades (36pt top fade when Today toggle present so hour label stays crisp & content fades behind toggle)
            VStack {
                LinearGradient(
                    colors: [Color.keisakuCard, Color.keisakuCard.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: hasTodayItems ? 36 : 28)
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

            // Pinned Top-Right "Today N ⌄" Toggle (matches Properties toggle) + Floating Horizontal Items Strip
            if hasTodayItems {
                VStack(alignment: .trailing, spacing: 0) {
                    HStack {
                        Spacer()
                        Button {
                            if !isPlannerFocused {
                                onFocusPlanner()
                                return
                            }
                            withAnimation(.easeInOut(duration: 0.22)) {
                                allDayDrawerOpen.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text("Today")
                                    .font(.custom("Nunito-Light", size: 10.5))
                                    .foregroundStyle(Color.white)
                                Text("\(todayItems.count)")
                                    .font(.custom("Nunito-Light", size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.white)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8.5, weight: .light))
                                    .foregroundStyle(Color.keisakuAccent)
                                    .rotationEffect(.degrees(allDayDrawerOpen ? 180 : 0))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.keisakuCardOff, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        allDayDrawerOpen ? Color.keisakuAccent : Color.keisakuAccent.opacity(0.78),
                                        lineWidth: KeisakuStyle.strokeWidth
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 10)
                    .padding(.trailing, 14)

                    if allDayDrawerOpen {
                        let trackWidth = max(120, cardGeo.size.width - 60 - 14)
                        let pillWidth = max(56, (trackWidth - 8) / 3.0)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(todayItems) { item in
                                    let isBeingDragged = draggingTodayTitle == item.title
                                    Text(item.title)
                                        .font(.custom("Nunito-Light", size: 12))
                                        .foregroundStyle(Color.keisakuText)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .padding(.horizontal, 10)
                                        .frame(width: pillWidth, height: 28, alignment: .leading)
                                        .background(
                                            Color(red: 26/255, green: 22/255, blue: 16/255).opacity(0.92),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        )
                                        .overlay {
                                            if isBeingDragged {
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .stroke(Color.keisakuAccent, style: StrokeStyle(lineWidth: 1.2, dash: [2, 3]))
                                            } else {
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(Color.keisakuAccent.opacity(0.78), lineWidth: KeisakuStyle.strokeWidth)
                                            }
                                        }
                                        .opacity(isBeingDragged ? 0.4 : 1.0)
                                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .simultaneousGesture(
                                            LongPressGesture(minimumDuration: 0.20, maximumDistance: 8)
                                                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                                                .onChanged { value in
                                                    guard isPlannerFocused else { return }
                                                    if case .second(true, let drag) = value {
                                                        let globalY = drag?.location.y ?? (cardGeo.frame(in: .global).minY + 60)
                                                        let localCardY = globalY - cardGeo.frame(in: .global).minY
                                                        let contentY = localCardY + scrollMetrics.contentOffsetY
                                                        let pxPerMin = hourHeight / 60.0
                                                        let snapped = max(0, min(1410, snap5(contentY / max(0.1, pxPerMin))))
                                                        if draggingTodayTitle == nil {
                                                            activeBlockInteraction = true
                                                            plannerIdleTask?.cancel()
                                                        }
                                                        draggingTodayTitle = item.title
                                                        draggingTodayStartMins = snapped
                                                        draggingTodayOverlayY = max(28, min(cardGeo.size.height - 32, localCardY))
                                                    }
                                                }
                                                .onEnded { value in
                                                    guard let title = draggingTodayTitle else { return }
                                                    let finalStart = draggingTodayStartMins
                                                    let finalLocalY = draggingTodayOverlayY
                                                    draggingTodayTitle = nil
                                                    activeBlockInteraction = false
                                                    if finalLocalY >= 24 && finalLocalY <= cardGeo.size.height + 16 {
                                                        onDropTodayItemAboveSchedule(title, finalStart, finalStart + 30)
                                                    }
                                                    scheduleAutoSnap()
                                                }
                                        )
                                }
                            }
                        }
                        .padding(.leading, 60)
                        .padding(.trailing, 14)
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .zIndex(30)
            }

            // Live 30-min floating preview block while dragging a Today item onto the timeline
            if let dragTitle = draggingTodayTitle {
                let pxPerMin = hourHeight / 60.0
                let blockH = max(28, 30 * pxPerMin - 2)
                let trackWidth = max(40, cardGeo.size.width - 60 - 14)
                let timeLabel = "\(DayPlannerBlock.formatMinutes(draggingTodayStartMins))-\(DayPlannerBlock.formatMinutes(draggingTodayStartMins + 30))"

                VStack(alignment: .leading, spacing: 2) {
                    Text(dragTitle)
                        .font(.custom("Nunito-Light", size: 12.5))
                        .foregroundStyle(Color.keisakuText)
                        .lineLimit(1)
                    if blockH >= 42 {
                        Text(timeLabel)
                            .font(.custom("Nunito-Light", size: 10))
                            .monospacedDigit()
                            .foregroundStyle(Color.keisakuAccent)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 10)
                .padding(.trailing, 7)
                .padding(.top, 6)
                .frame(width: trackWidth, height: blockH, alignment: .topLeading)
                .background(
                    Color(red: 24/255, green: 24/255, blue: 28/255).opacity(0.92),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                )
                .scaleEffect(1.02)
                .shadow(color: Color.black.opacity(0.6), radius: 14, y: 8)
                .position(x: 60 + trackWidth / 2, y: draggingTodayOverlayY + blockH / 2)
                .zIndex(40)
                .allowsHitTesting(false)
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

private enum ManageMeNavIconKind {
    case back
    case forward
    case newNote
    case search
    case command
}

/// Uniform-height vector nav bar icons (exact 3..21 vertical span in 24×24 space, matching Command icon height 1:1)
private struct ManageMeNavVectorIcon: View {
    let kind: ManageMeNavIconKind

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 24.0
            let ox = (size.width - 24.0 * s) / 2.0
            let oy = (size.height - 24.0 * s) / 2.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }
            let strokeStyle = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

            var path = Path()
            switch kind {
            case .back:
                path.move(to: pt(16, 21))
                path.addLine(to: pt(7, 12))
                path.addLine(to: pt(16, 3))
            case .forward:
                path.move(to: pt(8, 21))
                path.addLine(to: pt(17, 12))
                path.addLine(to: pt(8, 3))
            case .newNote:
                path.move(to: pt(12, 3))
                path.addLine(to: pt(12, 21))
                path.move(to: pt(3, 12))
                path.addLine(to: pt(21, 12))
            case .search:
                path.addEllipse(in: CGRect(x: ox + 3 * s, y: oy + 3 * s, width: 15 * s, height: 15 * s))
                path.move(to: pt(15.8, 15.8))
                path.addLine(to: pt(21, 21))
            case .command:
                // Terminal prompt ( >_ ) matching uniform nav bar height with clean gap
                path.move(to: pt(2.5, 4))
                path.addLine(to: pt(10.5, 12))
                path.addLine(to: pt(2.5, 20))
                path.move(to: pt(14, 20))
                path.addLine(to: pt(22, 20))
            }
            ctx.stroke(path, with: .foreground, style: strokeStyle)
        }
    }
}

// MARK: - Apple Calendar-Style Interactive Planner Block (Resize Handles + Long-Press Drag + 5m Snap)

private struct PlannerBlockCardView: View {
    let block: DayPlannerBlock
    let pxPerMin: CGFloat
    let width: CGFloat
    let xOffset: CGFloat
    let isSelected: Bool
    let isMultiSelected: Bool
    let isPast: Bool
    let isExternallyDragging: Bool
    let externalDeltaMins: Int
    let externalVisualDY: CGFloat
    let onTapSelect: () -> Void
    let onDoubleTapOpenSource: () -> Void
    let onToggleComplete: () -> Void
    let onInteractionChanged: (Bool) -> Void
    let onCommitTimeChange: (Int, Int) -> Void

    @State private var liveStart: Int? = nil
    @State private var liveEnd: Int? = nil
    @State private var isResizing: Bool = false

    private var effectiveStart: Int {
        if isExternallyDragging {
            return block.startMinutes + externalDeltaMins
        }
        return liveStart ?? block.startMinutes
    }
    private var effectiveEnd: Int {
        if isExternallyDragging {
            let dur = max(10, block.endMinutes - block.startMinutes)
            return effectiveStart + dur
        }
        return max(effectiveStart + 10, liveEnd ?? block.endMinutes)
    }

    private func snap5(_ mins: CGFloat) -> Int {
        Int((mins / 5.0).rounded()) * 5
    }

    var body: some View {
        let baseTopY = CGFloat(effectiveStart) * pxPerMin + 1
        let topY: CGFloat = isExternallyDragging
            ? max(1, min(1440 * pxPerMin - 28, CGFloat(block.startMinutes) * pxPerMin + 1 + externalVisualDY))
            : baseTopY
        let blockH = max(28, CGFloat(effectiveEnd - effectiveStart) * pxPerMin - 2)
        let isCompactRow = blockH < 42
        let hideCompactTime = isCompactRow && block.colCount > 1 && !block.title.trimmingCharacters(in: .whitespaces).isEmpty
        let timeLabel = "\(DayPlannerBlock.formatMinutes(effectiveStart))-\(DayPlannerBlock.formatMinutes(effectiveEnd))"
        let showSourceSuffix = block.isExternal && !block.sourceTitle.isEmpty && block.title != block.sourceTitle
        let isVisuallyLifted = isExternallyDragging

        return ZStack {
            // Card body: Row 1 = [Title (+ inline time if compact single-col) | Concentric 14pt Checkbox];
            // Row 2 (tall blocks) = full-width time label so narrow 3-column blocks never clip time behind checkbox!
            VStack(alignment: .leading, spacing: 2) {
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
                            if !hideCompactTime {
                                Text(timeLabel)
                                    .font(.custom("Nunito-Light", size: 10))
                                    .monospacedDigit()
                                    .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuAccent)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipped()
                    } else {
                        HStack(spacing: 4) {
                            if !block.title.isEmpty {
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
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipped()
                    }

                    // Concentric 14pt checkbox circle — only shown when source markdown line has a checkbox (- [ ] / - [x])
                    if block.isCheckbox {
                        Button(action: onToggleComplete) {
                            ZStack {
                                if block.isCompleted {
                                    Circle()
                                        .fill(Color.keisakuAccent)
                                        .frame(width: 14, height: 14)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(Color.keisakuCard)
                                } else {
                                    Circle()
                                        .strokeBorder(Color.keisakuSub.opacity(0.6), lineWidth: 1.2)
                                        .frame(width: 14, height: 14)
                                }
                            }
                            .padding(.top, 1)
                            .contentShape(Rectangle().inset(by: -6))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !isCompactRow {
                    Text(timeLabel)
                        .font(.custom("Nunito-Light", size: 10))
                        .monospacedDigit()
                        .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.leading, block.colCount > 1 ? 7 : 10)
            .padding(.trailing, 7)
            .padding(.top, 6)
            .padding(.bottom, 6)
            .frame(width: width, height: blockH, alignment: .top)
            .background(
                isVisuallyLifted
                    ? Color(red: 24/255, green: 24/255, blue: 28/255).opacity(0.86)
                    : (block.isExternal ? Color(red: 26/255, green: 22/255, blue: 16/255).opacity(0.72) : Color.keisakuCardOff.opacity(0.72)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                if isMultiSelected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            Color.keisakuAccent,
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 3])
                        )
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            block.isCompleted
                                ? Color.keisakuSub.opacity(0.45)
                                : ((isSelected || isVisuallyLifted || isResizing)
                                    ? Color.keisakuAccent
                                    : Color.keisakuAccent.opacity(isPast ? 0.42 : 0.78)),
                            lineWidth: KeisakuStyle.strokeWidth
                        )
                }
            }
            .opacity(block.isCompleted ? 0.58 : (isPast && !isSelected && !isVisuallyLifted && !isMultiSelected ? 0.62 : 1.0))
            .scaleEffect(isVisuallyLifted ? 1.02 : 1.0)
            .shadow(color: isVisuallyLifted ? Color.black.opacity(0.55) : .clear, radius: 14, y: 8)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture(count: 2) {
                onDoubleTapOpenSource()
            }
            .onTapGesture(count: 1) {
                onTapSelect()
            }

            // Apple Calendar-style top & bottom resize handles when single-selected
            if isSelected || isResizing {
                resizeHandle(isTop: true)
                    .offset(y: -blockH / 2)
                resizeHandle(isTop: false)
                    .offset(y: blockH / 2)
            }
        }
        .offset(x: xOffset, y: topY)
        .zIndex(isVisuallyLifted || isResizing ? 20 : (isSelected ? 12 : (isMultiSelected ? 11 : 5)))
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
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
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
    case slash
    case indent
    case outdent
    case moveUp
    case moveDown
    case cycleTask
    case zoomBlock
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
            case .slash:
                p.addRoundedRect(in: CGRect(x: 4 * sx, y: 4 * sy, width: 16 * sx, height: 16 * sy), cornerSize: CGSize(width: 4 * sx, height: 4 * sy))
                p.move(to: pt(14.5, 7.5))
                p.addLine(to: pt(9.5, 16.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .indent:
                p.move(to: pt(4, 6.5)); p.addLine(to: pt(20, 6.5))
                p.move(to: pt(10.5, 12)); p.addLine(to: pt(20, 12))
                p.move(to: pt(10.5, 17.5)); p.addLine(to: pt(20, 17.5))
                p.move(to: pt(4.5, 10.5)); p.addLine(to: pt(7.5, 13.5)); p.addLine(to: pt(4.5, 16.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .outdent:
                p.move(to: pt(4, 6.5)); p.addLine(to: pt(20, 6.5))
                p.move(to: pt(10.5, 12)); p.addLine(to: pt(20, 12))
                p.move(to: pt(10.5, 17.5)); p.addLine(to: pt(20, 17.5))
                p.move(to: pt(7.5, 10.5)); p.addLine(to: pt(4.5, 13.5)); p.addLine(to: pt(7.5, 16.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .moveUp:
                p.move(to: pt(12, 18.5)); p.addLine(to: pt(12, 5.5))
                p.move(to: pt(6.5, 10.8)); p.addLine(to: pt(12, 5.5)); p.addLine(to: pt(17.5, 10.8))
                ctx.stroke(p, with: .foreground, style: style)

            case .moveDown:
                p.move(to: pt(12, 5.5)); p.addLine(to: pt(12, 18.5))
                p.move(to: pt(6.5, 13.2)); p.addLine(to: pt(12, 18.5)); p.addLine(to: pt(17.5, 13.2))
                ctx.stroke(p, with: .foreground, style: style)

            case .cycleTask:
                p.addArc(center: pt(12, 12), radius: 7.5 * sx, startAngle: .degrees(-65), endAngle: .degrees(245), clockwise: false)
                p.move(to: pt(15.5, 4.5)); p.addLine(to: pt(18, 6.8)); p.addLine(to: pt(14.8, 8.2))
                p.move(to: pt(9.2, 12.2)); p.addLine(to: pt(11.3, 14.3)); p.addLine(to: pt(15.2, 10.2))
                ctx.stroke(p, with: .foreground, style: style)

            case .zoomBlock:
                p.addEllipse(in: CGRect(x: 6 * sx, y: 6 * sy, width: 12 * sx, height: 12 * sy))
                p.move(to: pt(12, 3)); p.addLine(to: pt(12, 6))
                p.move(to: pt(12, 18)); p.addLine(to: pt(12, 21))
                p.move(to: pt(3, 12)); p.addLine(to: pt(6, 12))
                p.move(to: pt(18, 12)); p.addLine(to: pt(21, 12))
                ctx.stroke(p, with: .foreground, style: style)
                let centerDot = Path(ellipseIn: CGRect(x: 10.5 * sx, y: 10.5 * sy, width: 3 * sx, height: 3 * sy))
                ctx.fill(centerDot, with: .foreground)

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
    let onFocusChanged: (Bool) -> Void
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
                    onFocusChanged(focused)
                    if !focused { isEditingRaw = false }
                }
                .onDisappear {
                    onFocusChanged(false)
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
    let onFocusChanged: (Bool) -> Void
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
                            if items.indices.contains(idx) {
                                items.remove(at: idx)
                                onChange()
                            }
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
                    .onChange(of: isFocused) { _, focused in
                        onFocusChanged(focused)
                    }
                    .onDisappear {
                        onFocusChanged(false)
                    }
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

// MARK: - Subtle Vertical Slide Modifier for Popover Transitions

private struct VerticalSlideModifier: ViewModifier {
    let y: CGFloat
    func body(content: Content) -> some View {
        content.offset(y: y)
    }
}

// MARK: - Top-Bar Floating Keisaku Calendar Date Picker Popover

private struct ManageMeDatePickerPopover: View {
    let selectedDate: Date
    @Binding var displayMonth: Date
    let existingDailyDateKeys: Set<Int>
    let onSelectDate: (Date) -> Void

    private let weekdays = ["M", "T", "W", "T", "F", "S", "S"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    private func calendarCells() -> [(date: Date, isCurrentMonth: Bool)] {
        let cal = Calendar.current
        guard let monthInterval = cal.dateInterval(of: .month, for: displayMonth),
              let dayRange = cal.range(of: .day, in: .month, for: displayMonth) else {
            return []
        }
        let firstOfMonth = monthInterval.start
        // Monday = 0 .. Sunday = 6
        let weekday = cal.component(.weekday, from: firstOfMonth)
        let leadingOffset = (weekday + 5) % 7
        let totalCount = Int(ceil(Double(leadingOffset + dayRange.count) / 7.0)) * 7

        var cells: [(Date, Bool)] = []
        cells.reserveCapacity(totalCount)
        for i in 0..<totalCount {
            let dayOffset = i - leadingOffset
            if let d = cal.date(byAdding: .day, value: dayOffset, to: firstOfMonth) {
                let inMonth = dayOffset >= 0 && dayOffset < dayRange.count
                cells.append((d, inMonth))
            }
        }
        return cells
    }

    var body: some View {
        let selectedKey = ObsidianDateHelper.dateKey(for: selectedDate)
        let todayKey = ObsidianDateHelper.dateKey(for: Date())
        let cells = calendarCells()

        VStack(spacing: 10) {
            HStack {
                Text(Self.monthFormatter.string(from: displayMonth))
                    .font(.custom("Nunito-Light", size: 13))
                    .foregroundStyle(Color.keisakuText)

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        if let prev = Calendar.current.date(byAdding: .month, value: -1, to: displayMonth) {
                            displayMonth = prev
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .light))
                            .foregroundStyle(Color.keisakuSub)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Color.keisakuSub.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .buttonStyle(.plain)

                    Button {
                        if let next = Calendar.current.date(byAdding: .month, value: 1, to: displayMonth) {
                            displayMonth = next
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .light))
                            .foregroundStyle(Color.keisakuSub)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Color.keisakuSub.opacity(0.45), lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)

            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day)
                        .font(.custom("Nunito-Light", size: 10))
                        .foregroundStyle(Color.keisakuSub)
                        .frame(height: 16)
                }

                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    let key = ObsidianDateHelper.dateKey(for: cell.date)
                    let isSelected = (key == selectedKey)
                    let isToday = (key == todayKey)
                    let hasNote = existingDailyDateKeys.contains(key)
                    let dayNum = Calendar.current.component(.day, from: cell.date)

                    Button {
                        onSelectDate(cell.date)
                    } label: {
                        ZStack {
                            if isSelected {
                                Circle().fill(Color.keisakuAccent)
                            } else if isToday {
                                Circle().strokeBorder(Color.keisakuAccent.opacity(0.55), lineWidth: KeisakuStyle.strokeWidth)
                            }

                            Text("\(dayNum)")
                                .font(.custom(isSelected ? "Nunito-Regular" : "Nunito-Light", size: 12))
                                .monospacedDigit()
                                .foregroundStyle(
                                    isSelected
                                        ? Color.keisakuCard
                                        : (isToday ? Color.keisakuAccent : (cell.isCurrentMonth ? Color.keisakuText : Color.keisakuSub.opacity(0.35)))
                                )

                            if hasNote {
                                Circle()
                                    .fill(isSelected ? Color.keisakuCard : Color.keisakuAccent)
                                    .frame(width: 3, height: 3)
                                    .offset(y: 10)
                            }
                        }
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 268)
        .background(Color(red: 20/255, green: 20/255, blue: 23/255), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: KeisakuStyle.strokeWidth)
        )
        .shadow(color: Color.black.opacity(0.72), radius: 22, y: 12)
    }
}

// MARK: - Top-Right ManageMe Menu Sheet (Keisaku Unified Sheet Style)

private struct ManageMeMenuSheet: View {
    @ObservedObject var vault: ObsidianVaultStore
    @ObservedObject var plannerAlarms: DayPlannerAlarmManager
    var isUnifiedEmbedded: Bool = false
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

            // Section 4: Navigation back to Keisaku Menu (or Launcher in standalone mode)
            KeisakuSheetCard {
                Button(action: onReturnToLauncher) {
                    HStack {
                        Text(isUnifiedEmbedded ? "← Keisaku Menu" : "← Test App Launcher")
                            .font(.custom("Nunito-Light", size: 14.5))
                            .foregroundStyle(Color.keisakuSub)
                        Spacer()
                        Text(isUnifiedEmbedded ? "Zazen · Zen · Learning" : "Switch to Keisaku")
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
