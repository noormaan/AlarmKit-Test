import SwiftUI
import UIKit

/// Standalone ManageMe App (Obsidian Vault Notes + Day Planner with AlarmKit + Bases).
/// Hosted inside Test App alongside Keisaku, with zero coupling to Keisaku's meditation engine.
/// - Page 0: Daily Note in 2 Bento Cards (Upper: Filename + YAML Properties, Lower: Scrollable Markdown + Formatting Toolbar).
/// - Page 1 (Swipe Left): Day Planner hourly calendar with AlarmKit Stop/Snooze block alarms.
/// - Page 2 (Swipe Left again): Obsidian Bases YAML file database.
struct ManageMeAppView: View {
    @ObservedObject private var store = ObsidianVaultStore.shared
    @ObservedObject private var plannerAlarms = DayPlannerAlarmManager.shared
    var onReturnToLauncher: (() -> Void)? = nil

    @State private var activePage: Int = 0 // 0 = Daily Note, 1 = Day Planner, 2 = Bases
    @State private var showNotesMenu: Bool = false
    @State private var showFolderPicker: Bool = false
    @State private var showTemplatePicker: Bool = false
    @State private var showDailyFolderPicker: Bool = false
    @State private var showVaultFilesSheet: Bool = false
    @State private var showLinkNoteSheet: Bool = false
    @State private var showAddProperty: Bool = false
    @State private var newPropKey: String = ""
    @State private var newPropValue: String = ""

    // Day Planner quick-add state
    @State private var showQuickAddBlock: Bool = false
    @State private var draftBlockTitle: String = ""
    @State private var draftBlockStartHour: Int = 9
    @State private var draftBlockStartMin: Int = 0
    @State private var draftBlockDurationMins: Int = 30

    // Bases (YAML Database) state
    @State private var baseSearch: String = ""
    @State private var baseFilterTag: String = "all"
    @State private var baseViewMode: Int = 0 // 0 = Cards, 1 = Table
    @State private var baseSortMode: Int = 0 // 0 = Modified, 1 = Name

    @FocusState private var isBodyFocused: Bool

    private let bentoGap: CGFloat = 13
    private let bentoPad: CGFloat = 16
    private let headerHeight: CGFloat = 28

    var body: some View {
        VStack(spacing: bentoGap) {
            topHeader
                .padding(.horizontal, KeisakuStyle.sideMargin)

            TabView(selection: $activePage) {
                dailyNotePage
                    .padding(.horizontal, KeisakuStyle.sideMargin)
                    .tag(0)

                dayPlannerPage
                    .padding(.horizontal, KeisakuStyle.sideMargin)
                    .tag(1)

                basesPage
                    .padding(.horizontal, KeisakuStyle.sideMargin)
                    .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)

            // Standalone ManageMe Bottom 3-Tab Dock
            manageMeBottomDock
                .padding(.horizontal, KeisakuStyle.sideMargin)
                .padding(.bottom, 8)
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .padding(.top, KeisakuStyle.topMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.keisakuBackground.ignoresSafeArea())
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            Task {
                await plannerAlarms.syncAlarms(for: store.parsedDayPlannerBlocks, on: store.currentDate)
            }
        }
        .onChange(of: store.document.body) { _, _ in
            Task {
                await plannerAlarms.syncAlarms(for: store.parsedDayPlannerBlocks, on: store.currentDate)
            }
        }
        .onChange(of: store.currentDate) { _, newDate in
            Task {
                await plannerAlarms.syncAlarms(for: store.parsedDayPlannerBlocks, on: newDate)
            }
        }
        .sheet(isPresented: $showNotesMenu) {
            notesMenuSheet
        }
        .sheet(isPresented: $showFolderPicker) {
            ObsidianFolderPicker { url in
                store.connectVaultFolder(url: url)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showTemplatePicker) {
            templatePickerSheet
        }
        .sheet(isPresented: $showDailyFolderPicker) {
            dailyFolderPickerSheet
        }
        .sheet(isPresented: $showVaultFilesSheet) {
            vaultFilesSheet(mode: .open)
        }
        .sheet(isPresented: $showLinkNoteSheet) {
            vaultFilesSheet(mode: .wikilink)
        }
        .sheet(isPresented: $showQuickAddBlock) {
            quickAddBlockSheet
        }
        .onDisappear {
            store.saveCurrentNoteImmediately()
        }
    }

    private var manageMeBottomDock: some View {
        HStack(spacing: 4) {
            ForEach([(0, "Notes"), (1, "Planner"), (2, "Bases")], id: \.0) { idx, title in
                let isSelected = activePage == idx
                Button {
                    isBodyFocused = false
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                        activePage = idx
                    }
                } label: {
                    Text(title)
                        .keisakuFont(13.5, tracking: .text)
                        .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuSub)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            isSelected ? Color.keisakuCard : Color.clear,
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    isSelected ? Color.keisakuAccent : Color.clear,
                                    lineWidth: KeisakuStyle.strokeWidth
                                )
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color(red: 18/255, green: 18/255, blue: 20/255).opacity(0.94), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .shadow(color: .black.opacity(0.45), radius: 12, y: 5)
    }

    // MARK: - Top Header (Back to Test App + ManageMe Title + Top-Right Notes Menu)

    private var topHeader: some View {
        HStack(spacing: 8) {
            if let onReturnToLauncher {
                Button {
                    isBodyFocused = false
                    store.saveCurrentNoteImmediately()
                    onReturnToLauncher()
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                        KeisakuChevron(color: Color.keisakuSub)
                            .rotationEffect(.degrees(90))
                    }
                    .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }

            Text(activePage == 0 ? "ManageMe" : (activePage == 1 ? "Planner" : "Bases"))
                .keisakuFont(20, tracking: .text)
                .foregroundStyle(Color.keisakuText)

            // Subtle 3-page indicator dots (Daily Note | Day Planner | Bases)
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { idx in
                    Circle()
                        .fill(activePage == idx ? Color.keisakuAccent : Color.keisakuStrokeMuted)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.leading, 4)
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.22)) {
                    activePage = (activePage + 1) % 3
                }
            }

            Spacer(minLength: 8)

            // Vault indicator pill (taps to open Notes Menu)
            Button {
                isBodyFocused = false
                store.refreshVaultIndex()
                showNotesMenu = true
            } label: {
                HStack(spacing: 6) {
                    Text(store.vaultDisplayName)
                        .keisakuFont(11, tracking: .text)
                        .foregroundStyle(Color.keisakuSub)
                        .lineLimit(1)

                    ZStack {
                        Circle()
                            .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                        HStack(spacing: 2.5) {
                            Circle().fill(Color.keisakuSub).frame(width: 2.5, height: 2.5)
                            Circle().fill(Color.keisakuSub).frame(width: 2.5, height: 2.5)
                            Circle().fill(Color.keisakuSub).frame(width: 2.5, height: 2.5)
                        }
                    }
                    .frame(width: 28, height: 28)
                }
            }
            .buttonStyle(.plain)
        }
        .frame(height: headerHeight)
        .padding(.horizontal, 4)
    }

    // MARK: - Page 0: Daily Note (2 Bento Containers)

    private var dailyNotePage: some View {
        VStack(spacing: bentoGap) {
            // UPPER BENTO CONTAINER: File Name + YAML Frontmatter Properties
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        isBodyFocused = false
                        store.refreshVaultIndex()
                        showVaultFilesSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(store.document.fileName.replacingOccurrences(of: ".md", with: ""))
                                .keisakuFont(17, tracking: .text)
                                .foregroundStyle(Color.keisakuText)
                                .lineLimit(1)
                            Text(".md")
                                .keisakuFont(11.5, tracking: .number)
                                .foregroundStyle(Color.keisakuSub.opacity(0.7))
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    // Previous / Today / Next day steppers
                    HStack(spacing: 6) {
                        Button {
                            stepDailyNote(byDays: -1)
                        } label: {
                            KeisakuChevron(color: .keisakuSub)
                                .rotationEffect(.degrees(90))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                        }
                        .buttonStyle(.plain)

                        Button {
                            stepDailyNote(byDays: 1)
                        } label: {
                            KeisakuChevron(color: .keisakuSub)
                                .rotationEffect(.degrees(-90))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                        }
                        .buttonStyle(.plain)
                    }
                }

                KeisakuDivider()

                // YAML Properties
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        if store.document.properties.isEmpty && !showAddProperty {
                            Text("No YAML properties")
                                .keisakuFont(11.5)
                                .foregroundStyle(Color.keisakuSub.opacity(0.75))
                        }

                        ForEach($store.document.properties) { $prop in
                            yamlPropertyRow(prop: $prop)
                        }

                        if showAddProperty {
                            HStack(spacing: 8) {
                                TextField(
                                    "",
                                    text: $newPropKey,
                                    prompt: Text("key").foregroundColor(Color.keisakuSub.opacity(0.7))
                                )
                                .keisakuFont(12)
                                .foregroundStyle(Color.keisakuSub)
                                .tint(Color.keisakuAccent)
                                .frame(width: 82)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                                TextField(
                                    "",
                                    text: $newPropValue,
                                    prompt: Text("value").foregroundColor(Color.keisakuSub.opacity(0.7))
                                )
                                .keisakuFont(12)
                                .foregroundStyle(Color.keisakuText)
                                .tint(Color.keisakuAccent)
                                .onSubmit { commitNewProperty() }

                                Button("Add") {
                                    commitNewProperty()
                                }
                                .keisakuFont(11.5)
                                .foregroundStyle(Color.keisakuAccent)
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 2)
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showAddProperty.toggle()
                            }
                        } label: {
                            Text(showAddProperty ? "Cancel" : "+ Property")
                                .keisakuFont(11, tracking: .text)
                                .foregroundStyle(Color.keisakuSub)
                                .padding(.top, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxHeight: 118)
            }
            .padding(bentoPad)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )

            // LOWER BENTO CONTAINER: Scrollable Markdown Content + Bottom Obsidian Toolbar
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if store.document.body.isEmpty {
                        Text("Write your note…\nTip: add `- [ ] 09:00 - 09:30 Task` to appear in Day Planner.")
                            .keisakuFont(14, tracking: .text)
                            .foregroundStyle(Color.keisakuSub.opacity(0.55))
                            .lineSpacing(5)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $store.document.body)
                        .keisakuFont(14.5, tracking: .text)
                        .foregroundStyle(Color.keisakuText)
                        .tint(Color.keisakuAccent)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                        .focused($isBodyFocused)
                        .onChange(of: store.document.body) { _, _ in
                            store.scheduleSave()
                        }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, bentoPad - 4)
                .padding(.top, bentoPad - 4)
                .padding(.bottom, 8)

                KeisakuDivider()
                    .padding(.horizontal, bentoPad)

                // Bottom Obsidian-inspired Formatting Icon Bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        toolbarButton(label: "[[ ]]", title: "Link") {
                            store.refreshVaultIndex()
                            if store.markdownFiles.isEmpty {
                                insertMarkdown("[[]]")
                            } else {
                                showLinkNoteSheet = true
                            }
                        }
                        toolbarButton(systemName: "list.bullet", title: "Bullet") {
                            insertLinePrefix("- ")
                        }
                        toolbarButton(systemName: "checkmark.square", title: "Task") {
                            insertLinePrefix("- [ ] ")
                        }
                        toolbarButton(label: "H", title: "Heading") {
                            insertLinePrefix("## ")
                        }
                        toolbarButton(label: "B", title: "Bold") {
                            insertMarkdown("****")
                        }
                        toolbarButton(label: "I", title: "Italic") {
                            insertMarkdown("**")
                        }
                        toolbarButton(label: "”", title: "Quote") {
                            insertLinePrefix("> ")
                        }
                        toolbarButton(systemName: "clock", title: "Time Block", isAccent: true) {
                            let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
                            let startMins = (now.hour ?? 9) * 60 + ((now.minute ?? 0) / 15) * 15
                            let endMins = min(1439, startMins + 30)
                            insertLinePrefix("- [ ] \(DayPlannerBlock.formatMinutes(startMins)) - \(DayPlannerBlock.formatMinutes(endMins)) ")
                        }
                        if isBodyFocused {
                            toolbarButton(systemName: "keyboard.chevron.compact.down", title: "Hide Keyboard") {
                                isBodyFocused = false
                            }
                        }
                    }
                    .padding(.horizontal, bentoPad)
                    .padding(.vertical, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
    }

    private func yamlPropertyRow(prop: Binding<ObsidianYAMLProperty>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(prop.wrappedValue.key)
                .keisakuFont(11.5, tracking: .text)
                .foregroundStyle(Color.keisakuSub)
                .frame(minWidth: 68, alignment: .leading)
                .lineLimit(1)

            if prop.wrappedValue.isList {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(prop.wrappedValue.listItems, id: \.self) { item in
                            Text(item)
                                .keisakuFont(11, tracking: .text)
                                .foregroundStyle(Color.keisakuText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(Color.keisakuCardOff, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                )
                        }
                    }
                }
            } else {
                TextField("", text: prop.value)
                    .keisakuFont(12, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                    .tint(Color.keisakuAccent)
                    .onChange(of: prop.wrappedValue.value) { _, _ in
                        store.scheduleSave()
                    }
            }
        }
    }

    private func toolbarButton(
        label: String? = nil,
        systemName: String? = nil,
        title: String,
        isAccent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if let systemName {
                    Image(systemName: systemName)
                        .font(.system(size: 13, weight: .light))
                } else if let label {
                    Text(label)
                        .keisakuFont(12.5, tracking: .number)
                }
            }
            .foregroundStyle(isAccent ? Color.keisakuAccent : Color.keisakuText)
            .frame(minWidth: 34, minHeight: 30)
            .padding(.horizontal, 8)
            .background(Color.keisakuCardOff, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        isAccent ? Color.keisakuAccent.opacity(0.7) : Color.keisakuDivider,
                        lineWidth: KeisakuStyle.strokeWidth
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: - Page 1 (Swipe Left): Day Planner Hourly Calendar + AlarmKit Block Alarms

    private var dayPlannerPage: some View {
        let blocks = store.parsedDayPlannerBlocks
        let startHour = 6
        let endHour = 23
        let hourHeight: CGFloat = 54

        let nowComps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMinutes = (nowComps.hour ?? 9) * 60 + (nowComps.minute ?? 0)

        return VStack(spacing: bentoGap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Day Planner")
                            .keisakuFont(17, tracking: .text)
                            .foregroundStyle(Color.keisakuText)
                        HStack(spacing: 6) {
                            Text(store.document.fileName.replacingOccurrences(of: ".md", with: ""))
                                .keisakuFont(11, tracking: .number)
                                .foregroundStyle(Color.keisakuSub)
                            if plannerAlarms.isAlarmsEnabled {
                                Text("· \(plannerAlarms.scheduledCount) alarm\(plannerAlarms.scheduledCount == 1 ? "" : "s")")
                                    .keisakuFont(10.5, tracking: .number)
                                    .foregroundStyle(Color.keisakuAccent)
                            }
                        }
                    }

                    Spacer()

                    Button {
                        draftBlockTitle = ""
                        showQuickAddBlock = true
                    } label: {
                        Text("+ Block")
                            .keisakuFont(12, tracking: .text)
                            .foregroundStyle(Color.keisakuAccent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.keisakuCardOff, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                            )
                    }
                    .buttonStyle(.plain)
                }

                KeisakuDivider()

                // Hourly Calendar Grid with Positioned Time-Block Cards
                ScrollView(.vertical, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        // Hour grid rows
                        VStack(spacing: 0) {
                            ForEach(startHour...endHour, id: \.self) { hr in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(String(format: "%02d:00", hr))
                                        .keisakuFont(10.5, tracking: .number)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.72))
                                        .monospacedDigit()
                                        .frame(width: 38, alignment: .leading)
                                        .offset(y: -5)

                                    VStack(spacing: 0) {
                                        Rectangle()
                                            .fill(Color.keisakuDivider)
                                            .frame(height: KeisakuStyle.strokeWidth)
                                        Spacer()
                                    }
                                }
                                .frame(height: hourHeight)
                            }
                        }

                        // Current time yellow indicator line
                        if nowMinutes >= startHour * 60 && nowMinutes <= (endHour + 1) * 60 {
                            let yNow = CGFloat(nowMinutes - startHour * 60) / 60.0 * hourHeight
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Color.keisakuAccent)
                                    .frame(width: 6, height: 6)
                                Rectangle()
                                    .fill(Color.keisakuAccent.opacity(0.75))
                                    .frame(height: KeisakuStyle.strokeWidth)
                            }
                            .padding(.leading, 42)
                            .offset(y: yNow - 3)
                            .allowsHitTesting(false)
                        }

                        // Positioned Day Planner Blocks
                        ForEach(blocks) { block in
                            let clampedStart = max(startHour * 60, block.startMinutes)
                            let clampedEnd = min((endHour + 1) * 60, max(clampedStart + 25, block.endMinutes))
                            let topY = CGFloat(clampedStart - startHour * 60) / 60.0 * hourHeight
                            let cardH = max(36, CGFloat(clampedEnd - clampedStart) / 60.0 * hourHeight - 3)

                            Button {
                                store.togglePlannerBlock(block)
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(block.title)
                                            .keisakuFont(13, tracking: .text)
                                            .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuText)
                                            .strikethrough(block.isCompleted, color: Color.keisakuSub)
                                            .lineLimit(1)
                                        HStack(spacing: 5) {
                                            Text(block.formattedTimeRange)
                                                .keisakuFont(10, tracking: .number)
                                                .foregroundStyle(block.isCompleted ? Color.keisakuSub : Color.keisakuAccent)
                                                .monospacedDigit()
                                            if plannerAlarms.isAlarmsEnabled && !block.isCompleted && block.startMinutes > nowMinutes {
                                                Image(systemName: "alarm")
                                                    .font(.system(size: 9, weight: .light))
                                                    .foregroundStyle(Color.keisakuAccent.opacity(0.85))
                                            }
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    KeisakuSheetCheckmark(isSelected: block.isCompleted)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: cardH, maxHeight: cardH, alignment: .leading)
                                .background(
                                    Color.keisakuCardOff.opacity(0.96),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(
                                            block.isCompleted ? Color.keisakuDivider : Color.keisakuAccent.opacity(0.55),
                                            lineWidth: KeisakuStyle.strokeWidth
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 48)
                            .offset(y: topY + 1.5)
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 12)
                }

                if let err = plannerAlarms.errorNotice {
                    Text(err)
                        .keisakuFont(10.5)
                        .foregroundStyle(Color.keisakuAccent)
                }
            }
            .padding(bentoPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
    }

    // MARK: - Page 2 (Swipe Left Again): Obsidian Bases (YAML Vault File Database)

    private var filteredBaseRecords: [ObsidianBaseRecord] {
        let q = baseSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.baseRecords.filter { rec in
            if baseFilterTag != "all" && !rec.tags.contains(baseFilterTag) {
                return false
            }
            if q.isEmpty { return true }
            if rec.title.lowercased().contains(q) || rec.folder.lowercased().contains(q) { return true }
            if rec.tags.contains(where: { $0.lowercased().contains(q) }) { return true }
            if rec.properties.values.contains(where: { $0.lowercased().contains(q) }) { return true }
            return false
        }
        if baseSortMode == 1 {
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return filtered.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    private var basesPage: some View {
        let records = filteredBaseRecords

        return VStack(spacing: bentoGap) {
            VStack(alignment: .leading, spacing: 10) {
                // Header + Cards/Table toggle
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bases")
                            .keisakuFont(17, tracking: .text)
                            .foregroundStyle(Color.keisakuText)
                        Text("\(records.count) files · YAML database")
                            .keisakuFont(11, tracking: .number)
                            .foregroundStyle(Color.keisakuSub)
                    }

                    Spacer()

                    HStack(spacing: 2) {
                        ForEach([(0, "Cards"), (1, "Table")], id: \.0) { idx, lbl in
                            let sel = baseViewMode == idx
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) { baseViewMode = idx }
                            } label: {
                                Text(lbl)
                                    .keisakuFont(11)
                                    .foregroundStyle(sel ? Color.keisakuAccent : Color.keisakuSub)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(sel ? Color.keisakuCard : Color.clear, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(sel ? Color.keisakuAccent : Color.clear, lineWidth: KeisakuStyle.strokeWidth)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Color.keisakuCardOff, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                }

                KeisakuDivider()

                // Search + Sort bar
                HStack(spacing: 8) {
                    TextField(
                        "",
                        text: $baseSearch,
                        prompt: Text("Filter files, tags, properties…").foregroundColor(Color.keisakuSub.opacity(0.7))
                    )
                    .keisakuFont(13)
                    .foregroundStyle(Color.keisakuText)
                    .tint(Color.keisakuAccent)

                    Button {
                        baseSortMode = (baseSortMode + 1) % 2
                    } label: {
                        Text(baseSortMode == 0 ? "Recent" : "A–Z")
                            .keisakuFont(10.5, tracking: .number)
                            .foregroundStyle(Color.keisakuSub)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .buttonStyle(.plain)
                }

                // Tag filter pills
                if !store.allBaseTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(["all"] + store.allBaseTags, id: \.self) { tg in
                                let active = baseFilterTag == tg
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { baseFilterTag = tg }
                                } label: {
                                    Text("#\(tg)")
                                        .keisakuFont(10.5, tracking: .number)
                                        .foregroundStyle(active ? Color.keisakuAccent : Color.keisakuSub)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(active ? Color.keisakuAccent.opacity(0.06) : Color.clear, in: Capsule())
                                        .overlay(
                                            Capsule().strokeBorder(
                                                active ? Color.keisakuAccent : Color.keisakuDivider,
                                                lineWidth: KeisakuStyle.strokeWidth
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                KeisakuDivider()

                // Records list (Cards or Table)
                if records.isEmpty {
                    VStack(spacing: 6) {
                        Spacer(minLength: 24)
                        Text("No matching files")
                            .keisakuFont(14.5)
                            .foregroundStyle(Color.keisakuText)
                        Text("Connect your iCloud Obsidian Vault in the top-right menu to query all .md files and YAML properties.")
                            .keisakuFont(11.5)
                            .foregroundStyle(Color.keisakuSub)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: baseViewMode == 0 ? 9 : 0) {
                            ForEach(Array(records.enumerated()), id: \.element.id) { idx, rec in
                                if baseViewMode == 1 && idx > 0 {
                                    KeisakuDivider()
                                }
                                Button {
                                    store.saveCurrentNoteImmediately()
                                    store.openNote(relativePath: rec.relativePath)
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        activePage = 0
                                    }
                                } label: {
                                    if baseViewMode == 0 {
                                        // Bento Card row
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(rec.title)
                                                    .keisakuFont(14, tracking: .text)
                                                    .foregroundStyle(Color.keisakuText)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(rec.folder.isEmpty ? "/" : rec.folder)
                                                    .keisakuFont(10, tracking: .number)
                                                    .foregroundStyle(Color.keisakuSub)
                                                    .lineLimit(1)
                                            }
                                            if !rec.properties.isEmpty {
                                                let pairs = Array(rec.properties.sorted { $0.key < $1.key }.prefix(3))
                                                HStack(spacing: 10) {
                                                    ForEach(pairs, id: \.key) { k, v in
                                                        Text("\(k): \(v)")
                                                            .keisakuFont(10.5)
                                                            .foregroundStyle(Color.keisakuSub)
                                                            .lineLimit(1)
                                                    }
                                                }
                                            }
                                            if !rec.tags.isEmpty {
                                                HStack(spacing: 5) {
                                                    ForEach(rec.tags.prefix(4), id: \.self) { tg in
                                                        Text("#\(tg)")
                                                            .keisakuFont(10, tracking: .number)
                                                            .foregroundStyle(Color.keisakuAccent.opacity(0.85))
                                                    }
                                                }
                                            }
                                        }
                                        .padding(12)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                        )
                                    } else {
                                        // Compact Table row
                                        HStack(spacing: 10) {
                                            Text(rec.title)
                                                .keisakuFont(13)
                                                .foregroundStyle(Color.keisakuText)
                                                .lineLimit(1)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Text(rec.properties["date"] ?? rec.properties.values.first ?? "—")
                                                .keisakuFont(11, tracking: .number)
                                                .foregroundStyle(Color.keisakuSub)
                                                .lineLimit(1)
                                            Text(rec.tags.first.map { "#\($0)" } ?? "")
                                                .keisakuFont(10.5, tracking: .number)
                                                .foregroundStyle(Color.keisakuAccent.opacity(0.85))
                                                .lineLimit(1)
                                        }
                                        .padding(.vertical, 10)
                                        .contentShape(Rectangle())
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(bentoPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
    }

    // MARK: - Top-Right Notes Menu Sheet (Vault, Daily Notes Folder, Template Picker)

    private var notesMenuSheet: some View {
        KeisakuSheetContainer(
            title: "Notes Menu",
            onDone: { showNotesMenu = false }
        ) {
            // Section 1: Obsidian Vault (iCloud Drive)
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Obsidian Vault")

                KeisakuSheetCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.vaultDisplayName)
                                .keisakuFont(15)
                                .foregroundStyle(Color.keisakuText)
                            Text(store.isConnectedToExternalVault ? "Connected via iCloud / Files" : "Using local Keisaku Vault")
                                .keisakuFont(11)
                                .foregroundStyle(Color.keisakuSub)
                        }
                        Spacer()
                        Button {
                            showNotesMenu = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                showFolderPicker = true
                            }
                        } label: {
                            Text(store.isConnectedToExternalVault ? "Change" : "Connect")
                                .keisakuFont(12.5)
                                .foregroundStyle(Color.keisakuAccent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.keisakuCardOff, in: Capsule())
                                .overlay(
                                    Capsule().strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }

                KeisakuSheetFooterNote("Pick your Obsidian Vault folder inside iCloud Drive to read and edit your real .md notes in place.")
            }

            // Section 2: Daily Notes & Template Picker
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Daily Notes")

                KeisakuSheetCard {
                    // Daily Notes Template picker row
                    Button {
                        store.refreshVaultIndex()
                        showNotesMenu = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showTemplatePicker = true
                        }
                    } label: {
                        HStack {
                            Text("Template")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            HStack(spacing: 6) {
                                Text(store.templateRelativePath.isEmpty ? "Default" : (store.templateRelativePath as NSString).lastPathComponent)
                                    .keisakuFont(13)
                                    .foregroundStyle(Color.keisakuSub)
                                    .lineLimit(1)
                                KeisakuChevron(color: .keisakuSub)
                                    .rotationEffect(.degrees(-90))
                            }
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    KeisakuDivider()
                        .padding(.vertical, 10)

                    // Daily Notes Folder picker row
                    Button {
                        store.refreshVaultIndex()
                        showNotesMenu = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showDailyFolderPicker = true
                        }
                    } label: {
                        HStack {
                            Text("Daily Folder")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            HStack(spacing: 6) {
                                Text(store.dailyNotesFolder.isEmpty ? "Vault Root" : store.dailyNotesFolder)
                                    .keisakuFont(13)
                                    .foregroundStyle(Color.keisakuSub)
                                    .lineLimit(1)
                                KeisakuChevron(color: .keisakuSub)
                                    .rotationEffect(.degrees(-90))
                            }
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    KeisakuDivider()
                        .padding(.vertical, 10)

                    // Apply Template to current note
                    Button {
                        store.applySelectedTemplateToCurrentNote()
                        showNotesMenu = false
                    } label: {
                        HStack {
                            Text("Apply Template to Current Note")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuAccent)
                            Spacer()
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Section 3: Day Planner Alarms (AlarmKit — Stop & Snooze)
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Day Planner Alarms")

                KeisakuSheetCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Block Alarms")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Text("AlarmKit alerts with Stop & Snooze")
                                .keisakuFont(11)
                                .foregroundStyle(Color.keisakuSub)
                        }
                        Spacer()
                        KeisakuToggle(isOn: $plannerAlarms.isAlarmsEnabled, isDisabled: false, isCompact: true)
                    }
                    .padding(.vertical, 2)
                    .onChange(of: plannerAlarms.isAlarmsEnabled) { _, _ in
                        Task { await plannerAlarms.syncAlarms(for: store.parsedDayPlannerBlocks, on: store.currentDate) }
                    }

                    KeisakuDivider()
                        .padding(.vertical, 10)

                    HStack {
                        Text("Snooze")
                            .keisakuFont(14.5)
                            .foregroundStyle(Color.keisakuText)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach([5, 10, 15], id: \.self) { mins in
                                let sel = plannerAlarms.snoozeMinutes == mins
                                Button {
                                    plannerAlarms.snoozeMinutes = mins
                                    Task { await plannerAlarms.syncAlarms(for: store.parsedDayPlannerBlocks, on: store.currentDate) }
                                } label: {
                                    Text("\(mins)m")
                                        .keisakuFont(12, tracking: .number)
                                        .foregroundStyle(sel ? Color.keisakuAccent : Color.keisakuSub)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(sel ? Color.keisakuCardOff : Color.clear, in: Capsule())
                                        .overlay(
                                            Capsule().strokeBorder(
                                                sel ? Color.keisakuAccent : Color.keisakuDivider,
                                                lineWidth: KeisakuStyle.strokeWidth
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 2)

                    KeisakuDivider()
                        .padding(.vertical, 10)

                    HStack {
                        Text("Alert Sound")
                            .keisakuFont(14.5)
                            .foregroundStyle(Color.keisakuText)
                        Spacer()
                        HStack(spacing: 2) {
                            ForEach([(true, "Bell"), (false, "Haptic")], id: \.0) { isBell, lbl in
                                let sel = plannerAlarms.useBellSound == isBell
                                Button {
                                    plannerAlarms.useBellSound = isBell
                                    Task { await plannerAlarms.syncAlarms(for: store.parsedDayPlannerBlocks, on: store.currentDate) }
                                } label: {
                                    Text(lbl)
                                        .keisakuFont(11.5)
                                        .foregroundStyle(sel ? Color.keisakuAccent : Color.keisakuSub)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(sel ? Color.keisakuCard : Color.clear, in: Capsule())
                                        .overlay(
                                            Capsule().strokeBorder(sel ? Color.keisakuAccent : Color.clear, lineWidth: KeisakuStyle.strokeWidth)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(Color.keisakuCardOff, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                    }
                    .padding(.vertical, 2)
                }
            }

            // Section 4: Quick Actions (Browse Vault / Today)
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Navigation")

                KeisakuSheetCard {
                    Button {
                        store.loadDailyNote(for: Date())
                        showNotesMenu = false
                    } label: {
                        HStack {
                            Text("Open Today's Daily Note")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            KeisakuChevron(color: .keisakuSub)
                                .rotationEffect(.degrees(-90))
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    KeisakuDivider()
                        .padding(.vertical, 10)

                    Button {
                        store.refreshVaultIndex()
                        showNotesMenu = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showVaultFilesSheet = true
                        }
                    } label: {
                        HStack {
                            Text("Browse Vault Notes (\(store.markdownFiles.count))")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            KeisakuChevron(color: .keisakuSub)
                                .rotationEffect(.degrees(-90))
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Daily Note Template Picker Sheet

    private var templatePickerSheet: some View {
        KeisakuSheetContainer(
            title: "Daily Note Template",
            onDone: { showTemplatePicker = false }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Choose .md Template from Vault")

                KeisakuSheetCard {
                    Button {
                        store.templateRelativePath = ""
                        showTemplatePicker = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Default Keisaku Template")
                                    .keisakuFont(14.5)
                                    .foregroundStyle(store.templateRelativePath.isEmpty ? Color.keisakuAccent : Color.keisakuText)
                                Text("Minimal YAML date + tags")
                                    .keisakuFont(11)
                                    .foregroundStyle(Color.keisakuSub)
                            }
                            Spacer()
                            KeisakuSheetCheckmark(isSelected: store.templateRelativePath.isEmpty)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    ForEach(store.templateCandidates, id: \.self) { path in
                        KeisakuDivider()
                            .padding(.vertical, 10)
                        let isSelected = store.templateRelativePath == path
                        Button {
                            store.templateRelativePath = path
                            showTemplatePicker = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((path as NSString).lastPathComponent)
                                        .keisakuFont(14.5)
                                        .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuText)
                                    Text(path)
                                        .keisakuFont(10.5)
                                        .foregroundStyle(Color.keisakuSub)
                                        .lineLimit(1)
                                }
                                Spacer()
                                KeisakuSheetCheckmark(isSelected: isSelected)
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Daily Notes Folder Picker Sheet

    private var dailyFolderPickerSheet: some View {
        KeisakuSheetContainer(
            title: "Daily Notes Folder",
            onDone: { showDailyFolderPicker = false }
        ) {
            KeisakuSheetCard {
                ForEach(Array(store.vaultFolders.enumerated()), id: \.element) { idx, folder in
                    if idx > 0 {
                        KeisakuDivider()
                            .padding(.vertical, 10)
                    }
                    let isSelected = store.dailyNotesFolder == folder
                    Button {
                        store.dailyNotesFolder = folder
                        store.loadDailyNote(for: store.currentDate)
                        showDailyFolderPicker = false
                    } label: {
                        HStack {
                            Text(folder.isEmpty ? "Vault Root (/)" : folder)
                                .keisakuFont(14.5)
                                .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuText)
                            Spacer()
                            KeisakuSheetCheckmark(isSelected: isSelected)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Vault Files Sheet (Open Note OR Insert [[Wikilink]])

    private enum VaultFilesMode {
        case open
        case wikilink
    }

    private func vaultFilesSheet(mode: VaultFilesMode) -> some View {
        KeisakuSheetContainer(
            title: mode == .open ? "Vault Notes" : "Link Note",
            onDone: {
                showVaultFilesSheet = false
                showLinkNoteSheet = false
            }
        ) {
            if store.markdownFiles.isEmpty {
                KeisakuSheetCard {
                    Text("No .md files found in \(store.vaultDisplayName).")
                        .keisakuFont(14)
                        .foregroundStyle(Color.keisakuSub)
                }
            } else {
                KeisakuSheetCard {
                    ForEach(Array(store.markdownFiles.enumerated()), id: \.element) { idx, path in
                        if idx > 0 {
                            KeisakuDivider()
                                .padding(.vertical, 10)
                        }
                        let noteTitle = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                        let isCurrent = store.document.relativePath == path
                        Button {
                            if mode == .open {
                                store.saveCurrentNoteImmediately()
                                store.openNote(relativePath: path)
                                showVaultFilesSheet = false
                            } else {
                                insertMarkdown("[[\(noteTitle)]]")
                                showLinkNoteSheet = false
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(noteTitle)
                                        .keisakuFont(14.5)
                                        .foregroundStyle(isCurrent && mode == .open ? Color.keisakuAccent : Color.keisakuText)
                                    Text(path)
                                        .keisakuFont(10.5)
                                        .foregroundStyle(Color.keisakuSub)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if mode == .open {
                                    KeisakuSheetCheckmark(isSelected: isCurrent)
                                } else {
                                    Text("[[ ]]")
                                        .keisakuFont(11, tracking: .number)
                                        .foregroundStyle(Color.keisakuAccent)
                                }
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Quick Add Day Planner Block Sheet

    private var quickAddBlockSheet: some View {
        KeisakuSheetContainer(
            title: "Add Time Block",
            onDone: { showQuickAddBlock = false }
        ) {
            KeisakuSheetCard(borderColor: Color.keisakuAccent.opacity(0.55)) {
                TextField(
                    "",
                    text: $draftBlockTitle,
                    prompt: Text("Block title (e.g. Deep Work, Zazen)").foregroundColor(Color.keisakuSub)
                )
                .keisakuFont(15)
                .foregroundStyle(Color.keisakuText)
                .tint(Color.keisakuAccent)
            }

            KeisakuSheetCard {
                HStack {
                    Text("Start")
                        .keisakuFont(14.5)
                        .foregroundStyle(Color.keisakuText)
                    Spacer()
                    HStack(spacing: 8) {
                        Button("-") {
                            draftBlockStartHour = (draftBlockStartHour + 23) % 24
                        }
                        .keisakuFont(15)
                        .foregroundStyle(Color.keisakuSub)
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                        .buttonStyle(.plain)

                        Text(String(format: "%02d:%02d", draftBlockStartHour, draftBlockStartMin))
                            .keisakuFont(16, tracking: .number)
                            .foregroundStyle(Color.keisakuAccent)
                            .monospacedDigit()
                            .frame(width: 56)

                        Button("+") {
                            draftBlockStartHour = (draftBlockStartHour + 1) % 24
                        }
                        .keisakuFont(15)
                        .foregroundStyle(Color.keisakuSub)
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth))
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)

                KeisakuDivider()
                    .padding(.vertical, 10)

                HStack {
                    Text("Duration")
                        .keisakuFont(14.5)
                        .foregroundStyle(Color.keisakuText)
                    Spacer()
                    HStack(spacing: 6) {
                        ForEach([15, 30, 60, 90], id: \.self) { mins in
                            let isSel = draftBlockDurationMins == mins
                            Button {
                                draftBlockDurationMins = mins
                            } label: {
                                Text("\(mins)m")
                                    .keisakuFont(12, tracking: .number)
                                    .foregroundStyle(isSel ? Color.keisakuAccent : Color.keisakuSub)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(isSel ? Color.keisakuCardOff : Color.clear, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(
                                            isSel ? Color.keisakuAccent : Color.keisakuDivider,
                                            lineWidth: KeisakuStyle.strokeWidth
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Button {
                let start = draftBlockStartHour * 60 + draftBlockStartMin
                let end = min(1439, start + draftBlockDurationMins)
                store.appendTimeBlock(startMinutes: start, endMinutes: end, title: draftBlockTitle)
                showQuickAddBlock = false
            } label: {
                Text("Add to Daily Note")
                    .keisakuFont(16, weight: .medium)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.keisakuAccent, in: Capsule())
            }
            .buttonStyle(.plain)
            .opacity(draftBlockTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1.0)
            .disabled(draftBlockTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .presentationDetents([.medium])
    }

    // MARK: - Helpers

    private func stepDailyNote(byDays delta: Int) {
        store.saveCurrentNoteImmediately()
        if let next = Calendar.current.date(byAdding: .day, value: delta, to: store.currentDate) {
            store.loadDailyNote(for: next)
        }
    }

    private func commitNewProperty() {
        let k = newPropKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        let v = newPropValue.trimmingCharacters(in: .whitespacesAndNewlines)
        store.document.properties.append(ObsidianYAMLProperty(key: k, value: v))
        newPropKey = ""
        newPropValue = ""
        showAddProperty = false
        store.saveCurrentNoteImmediately()
    }

    private func insertMarkdown(_ snippet: String) {
        store.document.body += snippet
        store.scheduleSave()
    }

    private func insertLinePrefix(_ prefix: String) {
        if store.document.body.isEmpty || store.document.body.hasSuffix("\n") {
            store.document.body += prefix
        } else {
            store.document.body += "\n\(prefix)"
        }
        store.scheduleSave()
    }
}
