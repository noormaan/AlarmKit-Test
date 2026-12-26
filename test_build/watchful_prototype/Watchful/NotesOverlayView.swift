import SwiftUI
import UIKit

// MARK: - ManageMe v2 Standalone App View (Elastic 2-Block Planner + Obsidian Note + Bottom Nav)

struct ManageMeAppView: View {
    let onReturnToLauncher: () -> Void

    @StateObject private var vault = ObsidianVaultStore.shared
    @StateObject private var plannerAlarms = DayPlannerAlarmManager.shared

    // Elastic 2-block focus
    enum FocusBlock { case planner, note }
    @State private var focusedBlock: FocusBlock = .planner

    // Planner state
    @State private var hourHeight: CGFloat = 54
    @State private var pinchBaseHourHeight: CGFloat = 54
    @State private var selectedBlockID: String? = nil
    @State private var activeBlockInteraction: Bool = false
    @State private var plannerIdleTask: Task<Void, Never>? = nil
    @State private var snapTrigger: Int = 0
    @State private var nowDate: Date = Date()
    @State private var lastTrackedHour: Int = Calendar.current.component(.hour, from: Date())

    // Note & Properties state
    @State private var propertiesOpen: Bool = false
    @State private var scheduleSectionOpen: Bool = false
    @State private var baseExpanded: [ManageMeBaseKind: Bool] = [
        .today: true,
        .overdue: true,
        .active: true,
        .todo: false,
        .scheduled: false
    ]
    @State private var editingLineIndex: Int? = nil
    @State private var draftNoteTitle: String = ""
    @FocusState private var isTitleFocused: Bool

    // Inline "+ Property" draft state
    @State private var isAddingProperty: Bool = false
    @State private var draftPropertyKey: String = ""
    @FocusState private var isDraftPropKeyFocused: Bool
    @State private var newlyAddedPropID: UUID? = nil

    // Bottom Navigation Bar mode (Normal | Search | Command Palette)
    enum NavPaletteMode { case normal, search, command }
    @State private var navMode: NavPaletteMode = .normal
    @State private var navQuery: String = ""
    @FocusState private var isNavInputFocused: Bool

    // Top-right ManageMe Menu Sheet & iCloud Folder Picker
    @State private var showMenuSheet: Bool = false
    @State private var showFolderPicker: Bool = false

    private let clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    private var isViewingTodayDate: Bool {
        ObsidianDateHelper.dateKey(for: vault.currentDate) == ObsidianDateHelper.dateKey(for: Date())
    }

    var body: some View {
        ZStack {
            Color.keisakuBackground.ignoresSafeArea()

            VStack(spacing: KeisakuStyle.cardGap) {
                topBar

                GeometryReader { geo in
                    let gap = KeisakuStyle.cardGap
                    let availH = max(240, geo.size.height - gap)
                    let plannerH = focusedBlock == .planner ? availH * 0.72 : availH * 0.28
                    let noteH = availH - plannerH

                    VStack(spacing: gap) {
                        plannerCard
                            .frame(height: plannerH)

                        noteCard
                            .frame(height: noteH)
                    }
                    .animation(.easeInOut(duration: 0.34), value: focusedBlock)
                }

                bottomNavBar
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)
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
            syncPlannerAlarms()
        }
        .onChange(of: vault.document.relativePath) { _, _ in
            draftNoteTitle = vault.document.displayTitle
            editingLineIndex = nil
            isAddingProperty = false
        }
        .onChange(of: vault.document.body) { _, _ in
            syncPlannerAlarms()
        }
        .onChange(of: vault.currentDate) { _, _ in
            syncPlannerAlarms()
        }
        .onReceive(clockTimer) { tick in
            nowDate = tick
            let hr = Calendar.current.component(.hour, from: tick)
            if hr != lastTrackedHour {
                lastTrackedHour = hr
                if !activeBlockInteraction {
                    snapTrigger += 1
                }
            }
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
                        .overlay(Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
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
                        .overlay(Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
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

    // MARK: - Top Block: 24h Interactive Day Planner (00:00 -> 00:00, 28pt Edge Fade, Pinch-Zoom, Drag/Resize)

    private var plannerCard: some View {
        let blocks = vault.scheduledBlocksForPlannerDate

        return ZStack {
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

                            // Closing 00:00 midnight line (1pt height so bottom gap == top 28pt gap)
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
                                        if focusedBlock != .planner {
                                            focusBlock(.planner)
                                        } else {
                                            selectedBlockID = (selectedBlockID == block.id) ? nil : block.id
                                        }
                                        schedulePlannerAutoSnap()
                                    },
                                    onDoubleTapOpenSource: {
                                        if block.isExternal {
                                            exitNavMode()
                                            vault.openNote(relativePath: block.sourceRelativePath)
                                            focusBlock(.note)
                                        }
                                    },
                                    onToggleComplete: {
                                        vault.togglePlannerBlock(block)
                                        schedulePlannerAutoSnap()
                                    },
                                    onInteractionChanged: { active in
                                        activeBlockInteraction = active
                                        if active {
                                            plannerIdleTask?.cancel()
                                            selectedBlockID = block.id
                                        } else {
                                            schedulePlannerAutoSnap()
                                        }
                                    },
                                    onCommitTimeChange: { newStart, newEnd in
                                        vault.updateBlockTime(block, newStartMinutes: newStart, newEndMinutes: newEnd)
                                        syncPlannerAlarms()
                                    }
                                )
                            }
                        }
                    }
                    .frame(height: 24 * hourHeight + 1)
                    .padding(.vertical, 28)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if focusedBlock != .planner {
                            focusBlock(.planner)
                        } else if selectedBlockID != nil {
                            selectedBlockID = nil
                        }
                        schedulePlannerAutoSnap()
                    }
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            let clamped = min(130, max(28, pinchBaseHourHeight * scale))
                            hourHeight = clamped
                            schedulePlannerAutoSnap()
                        }
                        .onEnded { _ in
                            pinchBaseHourHeight = hourHeight
                            schedulePlannerAutoSnap()
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { _ in
                            schedulePlannerAutoSnap()
                        }
                )
                .onChange(of: snapTrigger) { _, _ in
                    let hr = Calendar.current.component(.hour, from: Date())
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo("hour-\(hr)", anchor: .top)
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

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        noteLivePreviewLines(forSchedule: false)

                        if vault.isViewingDailyNote {
                            collapsibleScheduleSection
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
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    TapGesture().onEnded {
                        if focusedBlock != .note {
                            focusBlock(.note)
                        }
                    }
                )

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
                .foregroundStyle(propertiesOpen ? Color.keisakuAccent : Color.keisakuSub)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.keisakuCardOff, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            propertiesOpen ? Color.keisakuAccent : Color.keisakuDivider,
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
                            placeholder: "Add \(prop.key)…",
                            items: $prop.listItems,
                            autoFocus: newlyAddedPropID == prop.id,
                            onChange: {
                                vault.scheduleSave()
                            }
                        )
                    } else {
                        InlinePropertyValueField(
                            placeholder: pType == .date ? "DD-MM-YYYY" : "value…",
                            text: $prop.value,
                            autoFocus: newlyAddedPropID == prop.id,
                            onChange: {
                                vault.scheduleSave()
                            }
                        )
                    }
                }
            }

            if isAddingProperty {
                inlineNewPropertyPicker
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
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.keisakuDivider).frame(height: 1)
        }
    }

    private var inlineNewPropertyPicker: some View {
        let q = draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let available = vault.knownProperties(excluding: vault.document.properties)
        let filtered = available.filter { q.isEmpty || $0.key.lowercased().contains(q) }

        return HStack(alignment: .top, spacing: 10) {
            TextField("property…", text: $draftPropertyKey)
                .font(.custom("Nunito-Light", size: 11.5))
                .foregroundStyle(Color.keisakuText)
                .focused($isDraftPropKeyFocused)
                .frame(width: 102, alignment: .leading)
                .padding(.vertical, 3)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.keisakuAccent.opacity(0.6)).frame(height: 1)
                }
                .onSubmit {
                    let chosen = filtered.first?.key ?? draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    commitNewProperty(key: chosen)
                }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    if filtered.isEmpty && !q.isEmpty {
                        let customKey = draftPropertyKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        let inferred = ObsidianPropertyType.infer(key: customKey)
                        Button {
                            commitNewProperty(key: customKey)
                        } label: {
                            HStack(spacing: 8) {
                                propertyTypeIcon(inferred)
                                    .font(.system(size: 11, weight: .light))
                                    .foregroundStyle(Color.keisakuAccent)
                                    .frame(width: 14)
                                Text("+ \"\(customKey)\"")
                                    .font(.custom("Nunito-Light", size: 12))
                                    .foregroundStyle(Color.keisakuAccent)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.keisakuAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    } else {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, entry in
                            Button {
                                commitNewProperty(key: entry.key)
                            } label: {
                                HStack(spacing: 8) {
                                    propertyTypeIcon(entry.type)
                                        .font(.system(size: 11, weight: .light))
                                        .foregroundStyle(idx == 0 ? Color.keisakuAccent : Color.keisakuSub)
                                        .frame(width: 14)
                                    Text(entry.key)
                                        .font(.custom("Nunito-Light", size: 12))
                                        .foregroundStyle(idx == 0 ? Color.keisakuAccent : Color.keisakuText)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    idx == 0 ? Color.keisakuAccent.opacity(0.09) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(4)
            }
            .frame(maxHeight: 148)
            .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
    }

    private func commitNewProperty(key: String) {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        isAddingProperty = false
        draftPropertyKey = ""
        guard !clean.isEmpty else { return }
        let lower = clean.lowercased()
        let isList = (lower == "tags" || lower == "aliases" || lower == "cssclasses")
        let prop = ObsidianYAMLProperty(key: clean, value: "", isList: isList, listItems: [])
        vault.document.properties.append(prop)
        newlyAddedPropID = prop.id
        vault.scheduleSave()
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

    // MARK: Per-Line Live Preview Markdown (Only Clicked Line Shows Raw Markdown)

    private struct RoutedLine: Identifiable {
        let id: Int
        let text: String
        let isScheduleBucket: Bool
    }

    private func routedLines() -> [RoutedLine] {
        let rawLines = vault.document.body.components(separatedBy: "\n")
        let isDaily = vault.isViewingDailyNote
        var result: [RoutedLine] = []
        var inScheduleSection = false

        for (idx, line) in rawLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if isDaily {
                if trimmed.range(of: #"^#{1,3}\s+schedule\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    inScheduleSection = true
                    continue // Replaced by collapsible "Schedule ⌄" header
                }
                if trimmed.range(of: #"^#{1,3}\s+"#, options: .regularExpression) != nil {
                    inScheduleSection = false
                }
                let isSched = inScheduleSection || DayPlannerBlock.isScheduleTimestampLine(line)
                result.append(RoutedLine(id: idx, text: line, isScheduleBucket: isSched))
            } else {
                result.append(RoutedLine(id: idx, text: line, isScheduleBucket: false))
            }
        }
        return result
    }

    @ViewBuilder
    private func noteLivePreviewLines(forSchedule: Bool) -> some View {
        let items = routedLines().filter { $0.isScheduleBucket == forSchedule }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                if editingLineIndex == item.id {
                    InlineMarkdownLineEditor(
                        text: lineBinding(at: item.id),
                        onSubmitNewLine: {
                            insertNewLineAfter(item.id)
                        },
                        onEndEditing: {
                            if editingLineIndex == item.id {
                                editingLineIndex = nil
                            }
                        }
                    )
                } else {
                    renderedMarkdownRow(line: item.text, lineIndex: item.id)
                }
            }
        }
    }

    @ViewBuilder
    private func renderedMarkdownRow(line: String, lineIndex: Int) -> some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 10)
                .contentShape(Rectangle())
                .onTapGesture { startEditingLine(lineIndex) }
        } else if let heading = parseHeading(line) {
            inlineFormattedLineView(heading.text, fontSize: heading.fontSize, color: heading.color, lineIndex: lineIndex)
                .padding(.top, 3)
        } else if let task = parseTaskLine(line) {
            HStack(alignment: .top, spacing: 9) {
                // Checkbox circle ONLY toggles [ ] / [x]
                Button {
                    toggleLineCheckbox(at: lineIndex, currentlyDone: task.isDone)
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(
                                task.isDone ? Color.keisakuAccent : Color.keisakuSub.opacity(0.55),
                                lineWidth: KeisakuStyle.strokeWidth
                            )
                            .frame(width: 15, height: 15)
                        if task.isDone {
                            Circle()
                                .fill(Color.keisakuAccent)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .padding(.top, 3)
                    .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain)

                inlineFormattedLineView(
                    task.text,
                    fontSize: 14,
                    color: task.isDone ? Color.keisakuSub : Color.keisakuText,
                    strikethrough: task.isDone,
                    lineIndex: lineIndex
                )
            }
        } else if trimmed.hasPrefix("> ") {
            HStack(spacing: 10) {
                Rectangle()
                    .fill(Color.keisakuAccent)
                    .frame(width: 1.5)
                inlineFormattedLineView(String(trimmed.dropFirst(2)), fontSize: 13.5, color: Color.keisakuSub, italic: true, lineIndex: lineIndex)
            }
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(Color.keisakuSub)
                    .frame(width: 4, height: 4)
                    .padding(.top, 8)
                inlineFormattedLineView(String(trimmed.dropFirst(2)), fontSize: 14, color: Color.keisakuText, lineIndex: lineIndex)
            }
        } else {
            inlineFormattedLineView(line, fontSize: 14, color: Color.keisakuText, lineIndex: lineIndex)
        }
    }

    /// Renders time badge, [[wikilinks]] (tap to open, long-press to edit line), and styled text.
    @ViewBuilder
    private func inlineFormattedLineView(
        _ raw: String,
        fontSize: CGFloat,
        color: Color,
        strikethrough: Bool = false,
        italic: Bool = false,
        lineIndex: Int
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
                    .onTapGesture { startEditingLine(lineIndex) }
            }

            if segments.count == 1 && !segments[0].isWikilink {
                Text(segments[0].display)
                    .font(.custom("Nunito-Light", size: fontSize))
                    .italic(italic)
                    .strikethrough(strikethrough, color: Color.keisakuSub)
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { startEditingLine(lineIndex) }
            } else {
                // Render inline wikilink pills alongside text (tap link = open note; hold link = edit line)
                WrappingInlineRow(segments: segments, fontSize: fontSize, color: color, strikethrough: strikethrough, italic: italic) { target in
                    exitNavMode()
                    vault.openWikilink(target)
                    focusBlock(.note)
                } onHoldWikilink: {
                    startEditingLine(lineIndex)
                } onTapPlainText: {
                    startEditingLine(lineIndex)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Collapsible Schedule Section inside Daily Note (Closed by Default)

    private var collapsibleScheduleSection: some View {
        let blockCount = vault.scheduledBlocksForPlannerDate.count

        return VStack(alignment: .leading, spacing: 6) {
            Rectangle()
                .fill(Color.keisakuDivider)
                .frame(height: 1)

            Button {
                focusBlock(.note)
                withAnimation(.easeInOut(duration: 0.24)) {
                    scheduleSectionOpen.toggle()
                }
            } label: {
                HStack {
                    HStack(spacing: 7) {
                        Text("Schedule")
                            .font(.custom("Nunito-Light", size: 13.5))
                            .foregroundStyle(Color.keisakuText)
                        Text("\(blockCount)")
                            .font(.custom("Nunito-Light", size: 10))
                            .monospacedDigit()
                            .foregroundStyle(Color.keisakuAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1)
                            .background(Color.keisakuAccent.opacity(0.1), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.keisakuAccent.opacity(0.32), lineWidth: KeisakuStyle.strokeWidth))
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .light))
                        .foregroundStyle(scheduleSectionOpen ? Color.keisakuAccent : Color.keisakuSub)
                        .rotationEffect(.degrees(scheduleSectionOpen ? 180 : 0))
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if scheduleSectionOpen {
                noteLivePreviewLines(forSchedule: true)
                    .padding(.top, 2)
            }
        }
    }

    // MARK: 5 Individually Collapsible Bases below Schedule (Inside Daily Note)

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

    // MARK: Bottom Obsidian Formatting Toolbar (Clock Icon First, Same Styling)

    private var obsidianFormattingToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                toolbarIconButton(systemName: "clock") {
                    let hr = Calendar.current.component(.hour, from: Date())
                    let h1 = String(format: "%02d:00", hr)
                    let h2 = String(format: "%02d:00", (hr + 1) % 24)
                    prefixActiveLine("- [ ] \(h1)-\(h2) ")
                }
                toolbarTextButton("[[ ]]") { appendToActiveLine("[[]]") }
                toolbarTextButton("•") { prefixActiveLine("- ") }
                toolbarTextButton("☑") { prefixActiveLine("- [ ] ") }
                toolbarTextButton("H") { prefixActiveLine("## ") }
                toolbarTextButton("B") { appendToActiveLine("****") }
                toolbarTextButton("I") { appendToActiveLine("**") }
                toolbarTextButton("”") { prefixActiveLine("> ") }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color.keisakuDivider).frame(height: 1)
        }
    }

    private func toolbarTextButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.custom("Nunito-Light", size: 12))
                .foregroundStyle(Color.keisakuText)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 9)
                .background(Color.keisakuCardOff, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
        }
        .buttonStyle(.plain)
    }

    private func toolbarIconButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Color.keisakuText)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 9)
                .background(Color.keisakuCardOff, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
        }
        .buttonStyle(.plain)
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
                if vault.isViewingDailyNote { scheduleSectionOpen = true }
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
                withAnimation(.easeInOut(duration: 0.22)) { scheduleSectionOpen.toggle() }
            },
            ManageMeCommand(id: "collapse-bases", title: "Collapse all bases", category: "Bases") {
                for b in ManageMeBaseKind.allCases { baseExpanded[b] = false }
            },
            ManageMeCommand(id: "expand-bases", title: "Expand all bases", category: "Bases") {
                for b in ManageMeBaseKind.allCases { baseExpanded[b] = true }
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
                hourHeight = min(130, hourHeight * 1.25)
                pinchBaseHourHeight = hourHeight
            },
            ManageMeCommand(id: "zoom-out", title: "Zoom out planner timeline", category: "Planner") {
                hourHeight = max(28, hourHeight * 0.8)
                pinchBaseHourHeight = hourHeight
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
                                let badge = rec.propertyValue(matching: ["project ends", "end"])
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
                                    exitNavMode()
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
                navIconButton(systemName: "chevron.forward.to.line") { enterNavMode(.command) }
            } else {
                HStack(spacing: 9) {
                    Image(systemName: navMode == .search ? "magnifyingglass" : "terminal")
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Color.keisakuAccent)

                    TextField(navMode == .search ? "Search notes…" : "Type a command…", text: $navQuery)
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
        .frame(height: 48)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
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
            editingLineIndex = nil
            isTitleFocused = false
            exitNavMode()
        } else {
            plannerIdleTask?.cancel()
            snapTrigger += 1
        }
    }

    private func stepPlannerDate(by days: Int) {
        if let next = Calendar.current.date(byAdding: .day, value: days, to: vault.currentDate) {
            editingLineIndex = nil
            vault.loadPlannerDate(next, alsoFocusDailyNote: false)
        }
    }

    private func schedulePlannerAutoSnap() {
        plannerIdleTask?.cancel()
        guard !activeBlockInteraction else { return }
        plannerIdleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, !activeBlockInteraction else { return }
            snapTrigger += 1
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
                exitNavMode()
                top.action()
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
        focusBlock(.note)
        let lines = vault.document.body.components(separatedBy: "\n")
        editingLineIndex = max(0, min(max(0, lines.count - 1), idx))
    }

    private func appendAndEditLine(_ initialText: String) {
        var lines = vault.document.body.isEmpty ? [] : vault.document.body.components(separatedBy: "\n")
        lines.append(initialText)
        vault.document.body = lines.joined(separator: "\n")
        vault.scheduleSave()
        focusBlock(.note)
        editingLineIndex = lines.count - 1
    }

    private func insertNewLineAfter(_ idx: Int) {
        var lines = vault.document.body.components(separatedBy: "\n")
        guard lines.indices.contains(idx) else { return }
        let current = lines[idx]
        var nextPrefix = ""
        if current.range(of: #"^\s*[-*]\s+\[[ xX]\]\s+$"#, options: .regularExpression) != nil {
            lines[idx] = ""
            vault.document.body = lines.joined(separator: "\n")
            vault.scheduleSave()
            return
        } else if current.range(of: #"^\s*[-*]\s+\[[ xX]\]\s+"#, options: .regularExpression) != nil {
            nextPrefix = "- [ ] "
        } else if current.range(of: #"^\s*[-*]\s+"#, options: .regularExpression) != nil {
            nextPrefix = "- "
        }
        lines.insert(nextPrefix, at: idx + 1)
        vault.document.body = lines.joined(separator: "\n")
        vault.scheduleSave()
        editingLineIndex = idx + 1
    }

    private func lineBinding(at idx: Int) -> Binding<String> {
        Binding(
            get: {
                let lines = vault.document.body.components(separatedBy: "\n")
                return lines.indices.contains(idx) ? lines[idx] : ""
            },
            set: { newVal in
                var lines = vault.document.body.components(separatedBy: "\n")
                while lines.count <= idx { lines.append("") }
                lines[idx] = newVal
                vault.document.body = lines.joined(separator: "\n")
                vault.scheduleSave()
            }
        )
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
        var lines = vault.document.body.components(separatedBy: "\n")
        guard lines.indices.contains(idx) else { return }
        lines[idx] = prefix + lines[idx]
        vault.document.body = lines.joined(separator: "\n")
        vault.scheduleSave()
    }

    private func appendToActiveLine(_ suffix: String) {
        guard let idx = editingLineIndex else {
            appendAndEditLine(suffix)
            return
        }
        var lines = vault.document.body.components(separatedBy: "\n")
        guard lines.indices.contains(idx) else { return }
        lines[idx] += suffix
        vault.document.body = lines.joined(separator: "\n")
        vault.scheduleSave()
    }

    private func currentMinutesOfDay(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func syncPlannerAlarms() {
        let blocks = vault.scheduledBlocksForPlannerDate
        let date = vault.currentDate
        Task {
            await plannerAlarms.syncAlarms(for: blocks, on: date)
        }
    }

    // MARK: Markdown Line Parsing Helpers

    private func parseHeading(_ line: String) -> (text: String, fontSize: CGFloat, color: Color)? {
        if line.hasPrefix("### ") { return (String(line.dropFirst(4)), 14.5, Color.keisakuText) }
        if line.hasPrefix("## ") { return (String(line.dropFirst(3)), 16, Color(red: 0.85, green: 0.85, blue: 0.87)) }
        if line.hasPrefix("# ") { return (String(line.dropFirst(2)), 18.5, Color(red: 0.90, green: 0.90, blue: 0.92)) }
        return nil
    }

    private func parseTaskLine(_ line: String) -> (isDone: Bool, text: String)? {
        let pattern = #"^\s*[-*]\s+\[([ xX])\]\s*(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)),
              let r1 = Range(match.range(at: 1), in: line),
              let r2 = Range(match.range(at: 2), in: line) else {
            return nil
        }
        return (line[r1].lowercased() == "x", String(line[r2]))
    }

    private func extractLeadingTimeToken(_ raw: String) -> (String?, String) {
        let pattern = #"^((?:\d{1,2}-\d{1,2}-\d{4}\s+)?\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?)(?:\s+|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
              let fullRange = Range(match.range(at: 0), in: raw),
              let tokenRange = Range(match.range(at: 1), in: raw) else {
            return (nil, raw)
        }
        let cleaned = String(raw[tokenRange]).replacingOccurrences(of: #"\s*[-–]\s*"#, with: "-", options: .regularExpression)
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
        let pattern = #"\[\[([^\]]+)\]\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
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

                // Top-aligned checkbox circle
                Button(action: onToggleComplete) {
                    ZStack {
                        Circle()
                            .strokeBorder(
                                block.isCompleted ? Color.keisakuAccent : Color.keisakuSub.opacity(0.55),
                                lineWidth: KeisakuStyle.strokeWidth
                            )
                            .frame(width: 16, height: 16)
                        if block.isCompleted {
                            Circle()
                                .fill(Color.keisakuAccent)
                                .frame(width: 7, height: 7)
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

// MARK: - Seamless Inline Markdown Line Editor (No Highlight Box, No Placeholder)

private struct InlineMarkdownLineEditor: View {
    @Binding var text: String
    let onSubmitNewLine: () -> Void
    let onEndEditing: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .font(.custom("Nunito-Light", size: 14))
            .foregroundStyle(Color.keisakuText)
            .tint(Color.keisakuAccent)
            .focused($isFocused)
            .submitLabel(.return)
            .onSubmit {
                onSubmitNewLine()
            }
            .onAppear {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    onEndEditing()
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
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Inline Property Value & List Editors

private struct InlinePropertyValueField: View {
    let placeholder: String
    @Binding var text: String
    let autoFocus: Bool
    let onChange: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .font(.custom("Nunito-Light", size: 12))
            .foregroundStyle(Color.keisakuText)
            .tint(Color.keisakuAccent)
            .focused($isFocused)
            .onChange(of: text) { _, _ in onChange() }
            .onAppear {
                if autoFocus {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isFocused = true
                    }
                }
            }
    }
}

private struct InlinePropertyListEditor: View {
    let placeholder: String
    @Binding var items: [String]
    let autoFocus: Bool
    let onChange: () -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(spacing: 4) {
                        Text(item)
                            .font(.custom("Nunito-Light", size: 10.5))
                            .foregroundStyle(Color.keisakuText)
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
                    .background(Color.keisakuCardOff, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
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

            // Section 2: Daily Notes Template Picker
            KeisakuSheetSectionLabel("DAILY NOTES TEMPLATE")
            KeisakuSheetCard {
                let candidates = vault.templateCandidates.prefix(6)
                if candidates.isEmpty {
                    Text("No template .md files found yet")
                        .font(.custom("Nunito-Light", size: 13))
                        .foregroundStyle(Color.keisakuSub)
                        .padding(16)
                } else {
                    ForEach(Array(candidates.enumerated()), id: \.element) { idx, path in
                        let isSelected = vault.templateRelativePath == path
                        Button {
                            vault.templateRelativePath = path
                            vault.applySelectedTemplateToCurrentNote()
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((path as NSString).lastPathComponent)
                                        .font(.custom("Nunito-Light", size: 14))
                                        .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuText)
                                    Text(path)
                                        .font(.custom("Nunito-Light", size: 11))
                                        .foregroundStyle(Color.keisakuSub)
                                }
                                Spacer()
                                KeisakuSheetCheckmark(isSelected: isSelected)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < candidates.count - 1 {
                            Rectangle().fill(Color.keisakuDivider).frame(height: 1)
                        }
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
