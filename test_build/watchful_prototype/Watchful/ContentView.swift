import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var engine = SessionEngine()
    @StateObject private var intervalStore = ObjectPatternStore.makeIntervalStore()
    @StateObject private var objectStore = ObjectPatternStore.makeObjectStore()
    @ObservedObject private var zen = ZenManager.shared

    // Zazen Strikes & Object defaults on every app launch
    @State private var intervalEnabled: Bool = true
    @State private var objectEnabled: Bool = true
    @State private var hours = 0
    @State private var minutes = 1
    @State private var seconds = 0

    private enum AppTab {
        case zazen
        case zen
    }

    // Navigation & layout tracking
    @State private var selectedTab: AppTab = .zazen
    @State private var intervalSectionHeight: CGFloat = 0
    @State private var strikeEditorExpanded: Bool = false
    @State private var objectEditorExpanded: Bool = false

    // Sheets
    @State private var showWhyNote = false
    @State private var showZenQuickControls = false
    @State private var showZenTitles = false
    @State private var showIntervalPatterns = false
    @State private var showObjectPatterns = false
    @State private var draftZenTitle: String = ""
    @State private var zenTitlesEditMode: EditMode = .inactive

    private var interval: TimeInterval {
        TimeInterval(hours * 3600 + minutes * 60 + seconds)
    }

    private var canStartZazen: Bool {
        if !intervalEnabled && !objectEnabled { return false }
        if intervalEnabled && !objectEnabled && interval == 0 { return false }
        if intervalEnabled && objectEnabled && interval < 60 { return false }
        return true
    }

    private func enforceMinimumPairedInterval() {
        if intervalEnabled && objectEnabled && interval < 60 {
            hours = 0
            minutes = 1
            seconds = 0
        }
    }

    /// Derived locally from the engine's next scheduled strike date, so no engine publishes per tick.
    private func secondsUntilNextCue(at now: Date) -> Int {
        guard let target = engine.nextStrikeDate else { return 0 }
        let remaining = max(0, target.timeIntervalSince(now))
        return Int(remaining.rounded(.up))
    }

    private var anySheetPresented: Bool {
        showWhyNote || showZenQuickControls || showZenTitles || showIntervalPatterns || showObjectPatterns
    }

    private var intervalPlayStart: Date? {
        engine.intervalPlayheadStart
    }

    private var intervalPlayDuration: TimeInterval {
        engine.intervalPlayheadDuration > 0 ? engine.intervalPlayheadDuration : intervalStore.totalBurstDuration
    }

    var body: some View {
        ZStack {
            if engine.isDimmed {
                BlackoutView { engine.noteInteraction() }
                    .transition(.opacity)
            } else {
                tabRoot
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: engine.isDimmed)
        .statusBarHidden(engine.isDimmed)
        .persistentSystemOverlays(engine.isDimmed ? .hidden : .automatic)
        .sheet(isPresented: $showWhyNote) {
            whySheet
        }
        .sheet(isPresented: $showZenQuickControls) {
            zenQuickControlSheet
        }
        .sheet(isPresented: $showZenTitles) {
            zenTitlesSheet
        }
        .sheet(isPresented: $showIntervalPatterns) {
            ObjectPatternsSheet(store: intervalStore, isPresented: $showIntervalPatterns)
        }
        .sheet(isPresented: $showObjectPatterns) {
            ObjectPatternsSheet(store: objectStore, isPresented: $showObjectPatterns)
        }
        .onChange(of: anySheetPresented) { _, isShowing in
            if isShowing {
                engine.noteInteraction()
                engine.setBlackoutPaused(true)
            } else {
                engine.setBlackoutPaused(false)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await zen.refreshOnForeground() }
            }
        }
        .onChange(of: objectEnabled) { _, _ in
            enforceMinimumPairedInterval()
        }
        .onChange(of: intervalEnabled) { _, _ in
            enforceMinimumPairedInterval()
        }
        .onChange(of: interval) { _, _ in
            enforceMinimumPairedInterval()
        }
    }

    // MARK: - Custom Bottom Dock Navigation (Circular Zazen | Start/Stop Pill | Circular Zen)

    private var tabRoot: some View {
        ZStack {
            if selectedTab == .zazen {
                zazenTab
            } else {
                zenTab
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            customBottomDock
        }
    }

    private let dockButtonSize: CGFloat = 58

    private var customBottomDock: some View {
        HStack(spacing: 10) {
            dockTabCircle(tab: .zazen, title: "Zazen", systemImage: "circle.inset.filled")

            Group {
                if selectedTab == .zazen {
                    zazenPrimaryActionButton
                } else {
                    zenPrimaryActionButton
                }
            }
            .frame(maxWidth: .infinity, minHeight: dockButtonSize, maxHeight: dockButtonSize)

            dockTabCircle(tab: .zen, title: "Zen", systemImage: "bell.and.waves.left.and.right")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private func dockTabCircle(tab: AppTab, title: String, systemImage: String) -> some View {
        let isActive = selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(isActive ? Color.keisakuAccent : Color.white.opacity(0.65))
            .frame(width: dockButtonSize, height: dockButtonSize)
            .background(
                isActive
                    ? Color(red: 44/255, green: 40/255, blue: 32/255).opacity(0.90)
                    : Color(red: 34/255, green: 34/255, blue: 38/255).opacity(0.84),
                in: Circle()
            )
            .overlay(
                Circle()
                    .strokeBorder(
                        isActive ? Color.keisakuAccent.opacity(0.45) : Color.white.opacity(0.14),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
    }

    // MARK: - Tab 1: Zazen (Strikes + Object)

    private var zazenTab: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    // Section 1: Unsupported notice (if any) + Strikes Card (always open, grayscale when off)
                    VStack(spacing: 16) {
                        if !engine.isSupported {
                            zazenCard {
                                Label("This device does not support haptics.", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(Color.keisakuAccent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        // Strikes Card (separate gray container, always open)
                        zazenCard(isOff: !intervalEnabled) {
                            VStack(spacing: 14) {
                                Toggle(isOn: $intervalEnabled) {
                                    Text("Strikes")
                                        .font(.headline)
                                        .foregroundStyle(intervalEnabled ? .primary : Color(red: 124/255, green: 124/255, blue: 128/255))
                                }
                                .disabled(engine.state != .idle)

                                if (engine.state == .running || engine.state == .paused) && engine.isIntervalActive {
                                    Divider()
                                    zazenRunningStatsRows
                                }

                                VStack(spacing: 14) {
                                    Divider()

                                    DurationSelector(hours: $hours, minutes: $minutes, seconds: $seconds)
                                        .disabled(engine.state != .idle || !intervalEnabled)

                                    Divider()

                                    HapticEditorView(
                                        store: intervalStore,
                                        isDisabled: engine.state != .idle || !intervalEnabled,
                                        isPlaying: intervalPlayStart != nil,
                                        playStart: intervalPlayStart,
                                        playDuration: intervalPlayDuration,
                                        isLooping: false,
                                        summaryTitle: "Total Duration",
                                        summaryDuration: intervalStore.totalBurstDuration,
                                        collapseMode: .entireEditor,
                                        isExpanded: $strikeEditorExpanded,
                                        onOpenPatterns: { showIntervalPatterns = true }
                                    )

                                    if strikeEditorExpanded && engine.state == .idle {
                                        Button {
                                            engine.previewIntervalPattern(
                                                cues: intervalStore.cues,
                                                duration: intervalStore.duration,
                                                gap: intervalStore.gap,
                                                sharpness: Cue.defaultSharpness
                                            )
                                        } label: {
                                            Label("Test Haptic", systemImage: "waveform")
                                                .font(.subheadline.weight(.medium))
                                                .frame(maxWidth: .infinity)
                                        }
                                        .buttonStyle(.borderless)
                                        .padding(.top, 2)
                                    }
                                }
                                .saturation(intervalEnabled ? 1.0 : 0.0)
                                .brightness(intervalEnabled ? 0.0 : -0.12)
                                .disabled(!intervalEnabled)
                            }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        intervalSectionHeight = newHeight
                    }

                    // Section 2: Object Card (always open, grayscale when off, snaps cleanly to top) + Footer
                    VStack(alignment: .leading, spacing: 12) {
                        zazenCard(isOff: !objectEnabled) {
                            VStack(spacing: 14) {
                                Toggle(isOn: $objectEnabled) {
                                    HStack(spacing: 8) {
                                        Text("Object")
                                            .font(.headline)
                                            .foregroundStyle(objectEnabled ? .primary : Color(red: 124/255, green: 124/255, blue: 128/255))

                                        if intervalEnabled && objectEnabled {
                                            Text("Object stops for Strikes")
                                                .font(.caption2.weight(.medium))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                                .foregroundStyle(Color.keisakuAccent)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Color.keisakuAccent.opacity(0.14), in: Capsule())
                                        }
                                    }
                                }
                                .disabled(engine.state != .idle)

                                VStack(spacing: 14) {
                                    Divider()
                                    objectControlsView
                                }
                                .saturation(objectEnabled ? 1.0 : 0.0)
                                .brightness(objectEnabled ? 0.0 : -0.12)
                                .disabled(!objectEnabled)
                            }
                        }

                        Button {
                            showWhyNote = true
                        } label: {
                            Label("Why keep the screen on?", systemImage: "info.circle")
                                .font(.footnote)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                    }
                    .frame(
                        minHeight: max(0, proxy.size.height - (topCardMargin + zazenBottomMargin)),
                        alignment: .top
                    )
                }
                .padding(.horizontal, 16)
            }
            .contentMargins(.top, topCardMargin, for: .scrollContent)
            .contentMargins(.bottom, zazenBottomMargin, for: .scrollContent)
            .scrollTargetBehavior(
                ObjectTopSnapBehavior(
                    snapOffset: intervalSectionHeight + 16,
                    isEnabled: true
                )
            )
            .overlay(alignment: .top) {
                topStatusBarGradient(topInset: proxy.safeAreaInsets.top)
            }
        }
    }

    private let topCardMargin: CGFloat = 22
    private let zazenBottomMargin: CGFloat = 56

    private var zazenRunningStatsRows: some View {
        VStack(spacing: 10) {
            LabeledContent("Status", value: engine.state == .paused ? "Paused" : "Running")
            Divider()
            LabeledContent("Strikes played", value: "\(engine.cueCount)")
            if engine.state == .running {
                Divider()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    LabeledContent("Next strike", value: "\(secondsUntilNextCue(at: context.date))s")
                }
            }
            if let notice = engine.missedCueNotice {
                Divider()
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func topStatusBarGradient(topInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.50), location: 0.0),
                    .init(color: .black.opacity(0.32), location: 0.65),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: topInset + topCardMargin)
            Spacer(minLength: 0)
        }
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    private func zazenCard<Content: View>(isOff: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(
                isOff
                    ? Color(red: 20/255, green: 20/255, blue: 22/255)
                    : Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .animation(.easeInOut(duration: 0.2), value: isOff)
    }

    @ViewBuilder
    private var zazenPrimaryActionButton: some View {
        if engine.state == .idle {
            Button {
                zen.pauseForZazen()
                let config = ZazenSessionConfig(
                    intervalEnabled: intervalEnabled && interval > 0,
                    intervalSeconds: max(1, interval),
                    intervalCues: intervalStore.cues,
                    intervalCueDuration: intervalStore.duration,
                    intervalCueGap: intervalStore.gap,
                    intervalSharpness: Cue.defaultSharpness,
                    objectEnabled: objectEnabled,
                    objectCues: objectStore.cues,
                    objectCueDuration: objectStore.duration,
                    objectCueGap: objectStore.gap,
                    objectIsSmooth: objectStore.isSmooth
                )
                engine.start(config: config)
            } label: {
                Text("Start")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        Color.keisakuAccent.opacity(canStartZazen ? 1.0 : 0.35),
                        in: Capsule()
                    )
                    .shadow(color: .black.opacity(0.42), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
            .disabled(!canStartZazen)
        } else {
            Button {
                engine.stop()
                Task { await zen.resumeFromZazen() }
            } label: {
                Text("Stop")
                    .font(.headline)
                    .foregroundStyle(Color.keisakuAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        Color(uiColor: .secondarySystemGroupedBackground).opacity(0.92),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.keisakuAccent, lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.42), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
        }
    }

    // MARK: - Object Controls (inside Zazen Section)

    private var objectControlsView: some View {
        HapticEditorView(
            store: objectStore,
            isDisabled: engine.state != .idle || !objectEnabled,
            isPlaying: engine.state == .running && engine.isObjectActive,
            playStart: engine.objectLoopStart,
            playDuration: engine.activeConfig?.objectLoopDuration ?? objectStore.totalLoopDuration,
            isLooping: true,
            summaryTitle: "Loop Duration",
            summaryDuration: objectStore.totalLoopDuration,
            collapseMode: .slidersOnly,
            isExpanded: $objectEditorExpanded,
            onOpenPatterns: { showObjectPatterns = true }
        )
    }

    // MARK: - Tab 2: Zen (Daily Mode)

    private var zenTab: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    zazenCard {
                        VStack(spacing: 12) {
                            if zen.isEnabled {
                                LabeledContent("Status", value: zen.statusSummary)
                                Divider()
                            }

                            LabeledContent("Strike") {
                                Picker("Strike", selection: $zen.intervalMinutes) {
                                    ForEach(ZenManager.intervalOptions, id: \.self) { mins in
                                        Text("\(mins) min").tag(mins)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .tint(.secondary)
                            }
                            .onChange(of: zen.intervalMinutes) { _, _ in
                                Task { await zen.applySettingsChange() }
                            }

                            Divider()

                            DatePicker(
                                "From",
                                selection: Binding(
                                    get: { zen.startTimeDate },
                                    set: { newDate in
                                        zen.startTimeDate = newDate
                                        Task { await zen.applySettingsChange() }
                                    }
                                ),
                                displayedComponents: .hourAndMinute
                            )

                            Divider()

                            DatePicker(
                                "To",
                                selection: Binding(
                                    get: { zen.endTimeDate },
                                    set: { newDate in
                                        zen.endTimeDate = newDate
                                        Task { await zen.applySettingsChange() }
                                    }
                                ),
                                displayedComponents: .hourAndMinute
                            )

                            Divider()

                            LabeledContent("Medium") {
                                Picker("Medium", selection: $zen.soundMode) {
                                    ForEach(ZenSoundMode.allCases) { mode in
                                        Text(mode.title).tag(mode)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .tint(.secondary)
                            }
                            .onChange(of: zen.soundMode) { _, _ in
                                Task { await zen.applySettingsChange() }
                            }

                            Divider()

                            Button {
                                showZenTitles = true
                            } label: {
                                LabeledContent("Title") {
                                    HStack(spacing: 5) {
                                        Text(zen.activeAlarmTitle)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider()

                            Button {
                                showZenQuickControls = true
                            } label: {
                                Label("Pause or Turn Off Zen…", systemImage: "moon.zzz")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 2)

                            if let error = zen.errorNotice {
                                Divider()
                                Text(error)
                                    .font(.footnote)
                                    .foregroundStyle(Color.keisakuAccent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    Text("Zen pauses automatically while Zazen is running, and stays silent outside your chosen hours. Add \"Keisaku Zen\" to Control Center for quick pause controls.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                }
                .padding(.horizontal, 16)
            }
            .contentMargins(.top, topCardMargin, for: .scrollContent)
            .contentMargins(.bottom, 16, for: .scrollContent)
            .overlay(alignment: .top) {
                topStatusBarGradient(topInset: proxy.safeAreaInsets.top)
            }
        }
    }

    @ViewBuilder
    private var zenPrimaryActionButton: some View {
        let isZenPaused = zen.isEnabled && (zen.pausedForZazen || zen.isTemporarilyPaused)

        if !zen.isEnabled {
            Button {
                Task { await zen.setEnabled(true) }
            } label: {
                Text("Start")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.keisakuAccent, in: Capsule())
                    .shadow(color: .black.opacity(0.42), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
        } else {
            Button {
                Task {
                    if isZenPaused {
                        if !zen.pausedForZazen {
                            await zen.resumeNow()
                        }
                    } else {
                        await zen.setEnabled(false)
                    }
                }
            } label: {
                Text(isZenPaused ? "Paused" : "Stop")
                    .font(.headline)
                    .foregroundStyle(Color.keisakuAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        Color(uiColor: .secondarySystemGroupedBackground).opacity(0.92),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.keisakuAccent, lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.42), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .contentShape(Capsule())
        }
    }

    // MARK: - Zen Strike Title Sheet

    private var zenTitlesSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(zen.savedTitles) { item in
                        Button {
                            Task {
                                await zen.selectTitle(item)
                                showZenTitles = false
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Text(item.text)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if zen.activeTitleID == item.id {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.keisakuAccent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .deleteDisabled(item.isBuiltIn)
                    }
                    .onMove { zen.moveTitles(from: $0, to: $1) }
                    .onDelete { offsets in
                        Task { await zen.deleteTitles(at: offsets) }
                    }
                } header: {
                    Text("Saved Titles")
                } footer: {
                    Text("Shown on the Lock Screen when Zen strikes. Tap Reorder to drag, or swipe left to delete custom titles.")
                }

                Section {
                    HStack(spacing: 10) {
                        TextField("Write alarm title…", text: $draftZenTitle)
                            .textInputAutocapitalization(.sentences)
                            .onSubmit {
                                let text = draftZenTitle
                                draftZenTitle = ""
                                Task { await zen.addTitle(text) }
                            }

                        Button {
                            let text = draftZenTitle
                            draftZenTitle = ""
                            Task { await zen.addTitle(text) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                Text("Add")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.keisakuAccent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .opacity(draftZenTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1.0)
                        .disabled(draftZenTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("Add New Title")
                } footer: {
                    Text("Keep it short so it reads clearly on the Lock Screen and StandBy.")
                }
            }
            .environment(\.editMode, $zenTitlesEditMode)
            .navigationTitle("Strike Title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(zenTitlesEditMode == .active ? "Finish" : "Reorder") {
                        withAnimation {
                            zenTitlesEditMode = (zenTitlesEditMode == .active) ? .inactive : .active
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showZenTitles = false
                    }
                }
            }
            .onAppear {
                zenTitlesEditMode = .inactive
                draftZenTitle = ""
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Zen Quick Control Sheet

    private var zenQuickControlSheet: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Current Status", value: zen.statusSummary)
                }

                Section("Pause Zen") {
                    ForEach([15, 30, 60, 120, 180], id: \.self) { mins in
                        Button {
                            Task {
                                await zen.pause(minutes: mins)
                                showZenQuickControls = false
                            }
                        } label: {
                            Label("Pause for \(mins) Min", systemImage: "clock")
                        }
                    }
                }

                Section {
                    Button {
                        Task {
                            await zen.resumeNow()
                            showZenQuickControls = false
                        }
                    } label: {
                        Label("Resume Zen Now", systemImage: "play.circle")
                    }

                    Button {
                        Task {
                            await zen.turnOff()
                            showZenQuickControls = false
                        }
                    } label: {
                        Label("Turn Off Zen", systemImage: "bell.slash")
                            .foregroundStyle(Color.keisakuAccent)
                    }
                }
            }
            .navigationTitle("Zen Controls")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        showZenQuickControls = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Info Sheet

    private var whySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Haptics need the app on screen")
                        .font(.headline)
                    Text("""
                    On iPhone, custom haptics stop as soon as the app leaves the screen. If you lock \
                    the phone or switch apps during Zazen, strikes will not fire.

                    That is why Keisaku keeps the screen awake during Zazen, and blacks it out after \
                    10 seconds of no touch instead. On OLED iPhones those black pixels are genuinely off, \
                    so the session stays cheap.

                    Tap the screen any time to bring the controls back.
                    """)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("About Zazen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showWhyNote = false }
                }
            }
        }
    }
}

/// Snaps the Object card cleanly to the top of the viewport as it approaches the top edge,
/// while still allowing free scrolling inside a tall Interval card or past Object's top.
private struct ObjectTopSnapBehavior: ScrollTargetBehavior {
    let snapOffset: CGFloat
    let isEnabled: Bool

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard isEnabled, snapOffset > 0 else { return }
        let proposedY = target.rect.minY

        // Allow free scrolling further down inside the Object card.
        if proposedY > snapOffset + 24 {
            return
        }

        // Approaching Object's top edge -> snap Object flush to top.
        if proposedY >= snapOffset - 130 {
            target.rect.origin.y = snapOffset
        } else if context.velocity.dy > 0.35, proposedY > snapOffset * 0.45 {
            // Downward flick past halfway of Interval -> snap straight to Object top.
            target.rect.origin.y = snapOffset
        } else if context.velocity.dy < -0.35, proposedY < snapOffset * 0.55 {
            // Upward flick -> snap cleanly back to top of Interval.
            target.rect.origin.y = 0
        }
    }
}

/// Pure black, and any tap anywhere restores the UI.
private struct BlackoutView: View {
    let onTap: () -> Void

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
    }
}
