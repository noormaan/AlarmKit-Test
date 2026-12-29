import SwiftUI

struct ContentView: View {
    var onReturnToLauncher: (() -> Void)? = nil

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

    // Unified Navigation & layout tracking (Keisaku × ManageMe as one app)
    @State private var activeScreen: UnifiedAppScreen = .zazen
    @State private var activePracticeMode: UnifiedPracticeMode = .zazen
    @State private var isLearningRadialOpen: Bool = false
    @StateObject private var learningController = UnifiedLearningController()
    @State private var tabTransitionEdge: Edge = .trailing
    @State private var intervalSectionHeight: CGFloat = 0
    @State private var zazenCombinedHeight: CGFloat = 636
    @State private var strikeEditorExpanded: Bool = false
    @State private var objectEditorExpanded: Bool = false

    // Sheets
    @State private var showZenQuickControls = false
    @State private var showZenTitles = false
    @State private var showIntervalPatterns = false
    @State private var showObjectPatterns = false
    @State private var draftZenTitle: String = ""
    @State private var isReorderingZenTitles: Bool = false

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

    private func formattedCountdown(_ totalSeconds: Int) -> String {
        if totalSeconds >= 60 {
            let m = totalSeconds / 60
            let s = totalSeconds % 60
            return s == 0 ? "\(m)m" : "\(m)m \(s)s"
        }
        return "\(totalSeconds)s"
    }

    private var isStrikesSessionActive: Bool {
        (engine.state == .running || engine.state == .paused) && engine.isIntervalActive
    }

    private var anySheetPresented: Bool {
        showZenQuickControls || showZenTitles || showIntervalPatterns || showObjectPatterns
    }

    /// 10-second OLED blackout is active ONLY on the Zazen screen; all other screens stay awake.
    private var isOnZazenScreen: Bool {
        activeScreen == .zazen && !anySheetPresented
    }

    private var isActivePracticeRunning: Bool {
        switch activePracticeMode {
        case .zazen:
            return engine.state != .idle
        case .zen:
            return zen.isEnabled
        }
    }

    private var activePracticeActionLabel: String {
        switch activePracticeMode {
        case .zazen:
            return engine.state == .idle ? "Start" : "Stop"
        case .zen:
            if !zen.isEnabled { return "Start" }
            let isZenPaused = zen.pausedForZazen || zen.isTemporarilyPaused
            return isZenPaused ? "Paused" : "Stop"
        }
    }

    private var isActivePracticeStartDisabled: Bool {
        switch activePracticeMode {
        case .zazen:
            return engine.state == .idle && !canStartZazen
        case .zen:
            return false
        }
    }

    private func toggleActivePracticeSession() {
        let feedback = UIImpactFeedbackGenerator(style: .medium)
        feedback.impactOccurred()

        switch activePracticeMode {
        case .zazen:
            if engine.state == .idle {
                guard canStartZazen else { return }
                zen.pauseForZazen()
                let config = ZazenSessionConfig(
                    intervalEnabled: intervalEnabled && interval > 0,
                    intervalSeconds: max(1, interval),
                    intervalCues: intervalStore.cues,
                    intervalCueDuration: intervalStore.duration,
                    intervalCueGap: intervalStore.gap,
                    intervalSharpness: Cue.defaultSharpness,
                    intervalOutputMode: intervalStore.outputMode,
                    intervalSoundIDs: intervalStore.selectedSoundIDs,
                    objectEnabled: objectEnabled,
                    objectCues: objectStore.cues,
                    objectCueDuration: objectStore.duration,
                    objectCueGap: objectStore.gap,
                    objectIsSmooth: objectStore.isSmooth,
                    objectOutputMode: objectStore.outputMode,
                    objectSoundIDs: objectStore.selectedSoundIDs
                )
                engine.start(config: config)
            } else {
                engine.stop()
                Task { await zen.resumeFromZazen() }
            }

        case .zen:
            if !zen.isEnabled {
                Task { await zen.setEnabled(true) }
            } else {
                let isZenPaused = zen.pausedForZazen || zen.isTemporarilyPaused
                Task {
                    if isZenPaused {
                        if !zen.pausedForZazen {
                            await zen.resumeNow()
                        }
                    } else {
                        await zen.setEnabled(false)
                    }
                }
            }
        }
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
        .onAppear {
            engine.setBlackoutPaused(!isOnZazenScreen)
        }
        .onChange(of: isOnZazenScreen) { _, onZazen in
            if !onZazen {
                engine.noteInteraction()
                engine.setBlackoutPaused(true)
            } else {
                engine.setBlackoutPaused(false)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, engine.state == .idle {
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

    // MARK: - Unified Keisaku × ManageMe Navigation Shell (Option 1: 50pt Nav Bar, 30pt Bottom Pad)

    private var dockClearanceMargin: CGFloat {
        // Dock (50) + bottom pad (30) + resting gap (16)
        KeisakuStyle.dockHeight + 30 + 16
    }

    private func openScreen(_ target: UnifiedAppScreen) {
        if isLearningRadialOpen {
            isLearningRadialOpen = false
        }
        if target == .zazen || target == .zen {
            if activeScreen == .zazen && target == .zen {
                tabTransitionEdge = .trailing
            } else if activeScreen == .zen && target == .zazen {
                tabTransitionEdge = .leading
            }
            activePracticeMode = (target == .zazen ? .zazen : .zen)
        }
        guard target != activeScreen else { return }
        let feedback = UISelectionFeedbackGenerator()
        feedback.selectionChanged()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            activeScreen = target
        }
    }

    private func selectPracticeMode(_ mode: UnifiedPracticeMode) {
        activePracticeMode = mode
        openScreen(mode == .zazen ? .zazen : .zen)
    }

    private var tabRoot: some View {
        GeometryReader { rootProxy in
            ZStack(alignment: .bottom) {
                Group {
                    switch activeScreen {
                    case .zazen:
                        zazenTab
                            .transition(
                                .asymmetric(
                                    insertion: .move(edge: tabTransitionEdge).combined(with: .opacity),
                                    removal: .move(edge: tabTransitionEdge == .trailing ? .leading : .trailing).combined(with: .opacity)
                                )
                            )

                    case .zen:
                        zenTab
                            .transition(
                                .asymmetric(
                                    insertion: .move(edge: tabTransitionEdge).combined(with: .opacity),
                                    removal: .move(edge: tabTransitionEdge == .trailing ? .leading : .trailing).combined(with: .opacity)
                                )
                            )

                    case .menu:
                        MenuBentoView(
                            intervalEnabled: $intervalEnabled,
                            objectEnabled: $objectEnabled,
                            isSessionRunning: engine.state != .idle,
                            minutes: minutes,
                            seconds: seconds,
                            intervalStore: intervalStore,
                            objectStore: objectStore,
                            referenceCombinedHeight: zazenCombinedHeight,
                            topSafeAreaInset: rootProxy.safeAreaInsets.top,
                            bottomScrollMargin: dockClearanceMargin,
                            onOpenIntervalPatterns: { showIntervalPatterns = true },
                            onOpenObjectPatterns: { showObjectPatterns = true },
                            onOpenReading: { openScreen(.learning) },
                            onDismissMenu: { openScreen(activePracticeMode == .zazen ? .zazen : .zen) },
                            onReturnToLauncher: onReturnToLauncher
                        )
                        .transition(.opacity)

                    case .learning:
                        ReadingView(
                            referenceCombinedHeight: zazenCombinedHeight,
                            topSafeAreaInset: rootProxy.safeAreaInsets.top,
                            bottomScrollMargin: dockClearanceMargin,
                            onBackToMenu: { openScreen(.menu) },
                            learningController: learningController
                        )
                        .transition(.opacity)

                    case .notes:
                        ManageMeAppView(
                            onReturnToLauncher: { openScreen(.menu) },
                            isUnifiedEmbedded: true,
                            isPracticeRunning: isActivePracticeRunning,
                            isPracticeStartDisabled: isActivePracticeStartDisabled,
                            onTogglePractice: { toggleActivePracticeSession() },
                            onOpenMenu: { openScreen(.menu) }
                        )
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 36)
                        .onEnded { value in
                            guard (activeScreen == .zazen || activeScreen == .zen), !KeisakuHorizontalSwipeLock.isLocked else { return }
                            let dx = value.translation.width
                            let dy = value.translation.height
                            guard abs(dx) > 48, abs(dx) > abs(dy) * 1.4 else { return }
                            if dx < 0 && activeScreen == .zazen {
                                openScreen(.zen)
                            } else if dx > 0 && activeScreen == .zen {
                                openScreen(.zazen)
                            }
                        }
                )

                // ManageMe Notes hosts its own synchronized Mode B sub-screen nav bar so keyboard writing hides it seamlessly
                if activeScreen != .notes {
                    bottomNavigationGradient(bottomInset: rootProxy.safeAreaInsets.bottom)

                    if activeScreen == .learning && isLearningRadialOpen {
                        Color.black.opacity(0.001)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    isLearningRadialOpen = false
                                }
                            }
                            .zIndex(50)

                        VStack {
                            Spacer()
                            HStack {
                                UnifiedBackForwardStackPopup { action in
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        isLearningRadialOpen = false
                                    }
                                    switch action {
                                    case .menu:
                                        openScreen(.menu)
                                    case .back:
                                        learningController.send(.back)
                                    case .forward:
                                        learningController.send(.chapters)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.leading, KeisakuStyle.sideMargin + 10)
                            .padding(.bottom, 30 + KeisakuStyle.dockHeight + 10)
                        }
                        .ignoresSafeArea(.container, edges: .bottom)
                        .zIndex(60)
                    }

                    unifiedBottomNavBar
                        .ignoresSafeArea(.container, edges: .bottom)
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                        .zIndex(55)
                }
            }
            .background(Color.keisakuBackground.ignoresSafeArea())
        }
    }

    private func bottomNavigationGradient(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            LinearGradient(
                stops: [
                    .init(color: Color.keisakuBackground.opacity(0.0), location: 0.0),
                    .init(color: Color.keisakuBackground.opacity(0.72), location: 0.28),
                    .init(color: Color.keisakuBackground.opacity(0.96), location: 0.56),
                    .init(color: Color.keisakuBackground.opacity(1.0), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 30 + KeisakuStyle.dockHeight + 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var unifiedBottomNavBar: some View {
        Group {
            if activeScreen == .learning {
                UnifiedLearningNavBar(
                    isRadialOpen: $isLearningRadialOpen,
                    isSessionRunning: isActivePracticeRunning,
                    isStartDisabled: isActivePracticeStartDisabled,
                    onTapLibrary: { learningController.send(.library) },
                    onTapChapters: { learningController.send(.chapters) },
                    onTapAudio: { learningController.send(.audio) },
                    onToggleStartStop: { toggleActivePracticeSession() }
                )
            } else {
                UnifiedDefaultNavBar(
                    activeScreen: activeScreen,
                    activePracticeMode: activePracticeMode,
                    actionLabel: activePracticeActionLabel,
                    isActionDisabled: isActivePracticeStartDisabled,
                    onTapMenu: {
                        if activeScreen == .menu {
                            openScreen(activePracticeMode == .zazen ? .zazen : .zen)
                        } else {
                            openScreen(.menu)
                        }
                    },
                    onTapNotes: { openScreen(.notes) },
                    onSelectPracticeMode: { mode in selectPracticeMode(mode) },
                    onToggleStartStop: { toggleActivePracticeSession() }
                )
            }
        }
        .padding(.horizontal, KeisakuStyle.sideMargin)
        .padding(.top, 4)
        .padding(.bottom, 30)
    }

    // MARK: - Tab 1: Zazen (Strikes + Object)

    private var zazenTab: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: KeisakuStyle.cardGap) {
                    // Section 1: Unsupported notice (if any) + Strikes Card (always open, grayscale when off)
                    VStack(spacing: KeisakuStyle.cardGap) {
                        if !engine.isSupported {
                            zazenCard {
                                Label("This device does not support haptics.", systemImage: "exclamationmark.triangle")
                                    .keisakuFont(14)
                                    .foregroundStyle(Color.keisakuAccent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        // Strikes Card (dark card with 1pt divider outline, always open)
                        zazenCard(isOff: !intervalEnabled) {
                            VStack(spacing: KeisakuStyle.rowGap) {
                                HStack(spacing: 8) {
                                    Text("Strikes")
                                        .keisakuFont(20)
                                        .foregroundStyle(intervalEnabled ? Color.keisakuText : Color.keisakuTitleOff)
                                    Spacer()
                                    KeisakuToggle(isOn: $intervalEnabled, isDisabled: engine.state != .idle)
                                }

                                VStack(spacing: KeisakuStyle.rowGap) {
                                    KeisakuDivider()

                                    // Full-width 7-slot ruler when idle; compact 3-slot ruler on left + live stats on right when active
                                    HStack(alignment: .center, spacing: isStrikesSessionActive ? 12 : 0) {
                                        DurationSelector(
                                            hours: $hours,
                                            minutes: $minutes,
                                            seconds: $seconds,
                                            isCompact: isStrikesSessionActive
                                        )
                                        .frame(width: isStrikesSessionActive ? 132 : nil)
                                        .frame(maxWidth: isStrikesSessionActive ? 132 : .infinity)
                                        .disabled(engine.state != .idle || !intervalEnabled)

                                        if isStrikesSessionActive {
                                            Rectangle()
                                                .fill(Color.keisakuDivider)
                                                .frame(width: KeisakuStyle.strokeWidth)

                                            zazenRunningStatsColumn
                                                .frame(maxWidth: .infinity)
                                                .transition(.opacity)
                                        }
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                    .animation(.easeInOut(duration: 0.28), value: isStrikesSessionActive)

                                    if isStrikesSessionActive, let notice = engine.missedCueNotice {
                                        KeisakuDivider()
                                        Text(notice)
                                            .keisakuFont(12)
                                            .foregroundStyle(Color.keisakuSub)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }

                                    KeisakuDivider()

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
                                        onOpenPatterns: { showIntervalPatterns = true },
                                        onTestHaptic: engine.state == .idle ? {
                                            engine.previewIntervalPattern(
                                                cues: intervalStore.cues,
                                                duration: intervalStore.duration,
                                                gap: intervalStore.gap,
                                                sharpness: Cue.defaultSharpness
                                            )
                                        } : nil
                                    )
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

                    // Section 2: Object Card (always open; toggling off changes only toggle color)
                    zazenCard {
                        VStack(spacing: KeisakuStyle.rowGap) {
                            HStack(spacing: 8) {
                                Text("Object")
                                    .keisakuFont(20)
                                    .foregroundStyle(Color.keisakuText)

                                if intervalEnabled && objectEnabled {
                                    Text("Object stops for Strikes")
                                        .keisakuFont(10.5)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .foregroundStyle(Color.keisakuSub)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3)
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(
                                                    Color.keisakuStrokeMuted,
                                                    lineWidth: KeisakuStyle.strokeWidth
                                                )
                                        )
                                }

                                Spacer()

                                KeisakuToggle(isOn: $objectEnabled, isDisabled: engine.state != .idle)
                            }

                            KeisakuDivider()

                            objectControlsView
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { newHeight in
                    if !strikeEditorExpanded && !objectEditorExpanded && newHeight > 300 {
                        zazenCombinedHeight = newHeight
                    }
                }
                .padding(.horizontal, KeisakuStyle.sideMargin)
            }
            .contentMargins(.top, topCardMargin, for: .scrollContent)
            .contentMargins(.bottom, dockClearanceMargin, for: .scrollContent)
            .scrollTargetBehavior(
                ObjectTopSnapBehavior(
                    snapOffset: intervalSectionHeight + KeisakuStyle.cardGap,
                    isEnabled: strikeEditorExpanded || objectEditorExpanded
                )
            )
            .overlay(alignment: .top) {
                topStatusBarGradient(topInset: proxy.safeAreaInsets.top)
            }
        }
    }

    private let topCardMargin: CGFloat = KeisakuStyle.topMargin

    private var zazenRunningStatsColumn: some View {
        VStack(spacing: 8) {
            statsRow(title: "Status", value: engine.state == .paused ? "Paused" : "Running")
            KeisakuDivider()
            statsRow(title: "Strikes played", value: "\(engine.cueCount)", isNumeric: true)
            if engine.state == .running {
                KeisakuDivider()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    statsRow(
                        title: "Next strike",
                        value: formattedCountdown(secondsUntilNextCue(at: context.date)),
                        isAccent: true,
                        isNumeric: true
                    )
                }
            }
        }
    }

    private func statsRow(
        title: String,
        value: String,
        isAccent: Bool = false,
        isNumeric: Bool = false
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .keisakuFont(13)
                .foregroundStyle(Color.keisakuSub)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            Text(value)
                .keisakuFont(13, tracking: isNumeric ? .number : .text)
                .foregroundStyle(isAccent ? Color.keisakuAccent : Color.keisakuText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    /// Top status-bar fade in exact screen background color, ending cleanly at the top edge of cards.
    private func topStatusBarGradient(topInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: Color.keisakuBackground.opacity(1.0), location: 0.0),
                    .init(color: Color.keisakuBackground.opacity(0.65), location: 0.55),
                    .init(color: Color.keisakuBackground.opacity(0.0), location: 1.0)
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
            .padding(KeisakuStyle.cardPadding)
            .background(
                isOff ? Color.keisakuCardOff : Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
            .animation(.easeInOut(duration: 0.2), value: isOff)
    }

    // MARK: - Object Controls (inside Zazen Section)

    private var objectControlsView: some View {
        HapticEditorView(
            store: objectStore,
            isDisabled: engine.state != .idle,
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
                VStack(alignment: .leading, spacing: KeisakuStyle.cardGap) {
                    // Card 1: Bells (Horizontal 5-min interval slider + Vertical From / between / To sliders)
                    zazenCard {
                        VStack(spacing: KeisakuStyle.rowGap) {
                            HStack(alignment: .center, spacing: 10) {
                                Text("Bells")
                                    .keisakuFont(21)
                                    .foregroundStyle(Color.keisakuText)
                                Spacer()
                                if zen.isEnabled {
                                    Text(zen.statusSummary)
                                        .keisakuFont(11.5)
                                        .foregroundStyle(Color.keisakuAccent)
                                        .lineLimit(1)
                                }
                            }

                            KeisakuDivider()

                            // 3-column vertical sliders: FROM (HOUR) | BELL (MINUTE) | TILL (HOUR)
                            HStack(spacing: 6) {
                                VStack(spacing: 6) {
                                    Text("FROM")
                                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))

                                    ZenTimeVerticalRuler(
                                        minutesOfDay: $zen.startMinutesOfDay,
                                        onCommit: {
                                            Task { await zen.applySettingsChange() }
                                        }
                                    )

                                    Text("HOUR")
                                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))
                                }
                                .frame(maxWidth: .infinity)

                                Rectangle()
                                    .fill(Color.keisakuDivider)
                                    .frame(width: KeisakuStyle.strokeWidth, height: 120)

                                VStack(spacing: 6) {
                                    Text("BELL")
                                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))

                                    ZenIntervalVerticalRuler(
                                        options: ZenManager.intervalOptions,
                                        intervalMinutes: $zen.intervalMinutes,
                                        onCommit: {
                                            Task { await zen.applySettingsChange() }
                                        }
                                    )

                                    Text("MINUTE")
                                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))
                                }
                                .frame(maxWidth: .infinity)

                                Rectangle()
                                    .fill(Color.keisakuDivider)
                                    .frame(width: KeisakuStyle.strokeWidth, height: 120)

                                VStack(spacing: 6) {
                                    Text("TILL")
                                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))

                                    ZenTimeVerticalRuler(
                                        minutesOfDay: $zen.endMinutesOfDay,
                                        onCommit: {
                                            Task { await zen.applySettingsChange() }
                                        }
                                    )

                                    Text("HOUR")
                                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                                        .foregroundStyle(Color.keisakuSub.opacity(0.78))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    // Card 2: Rest of Zen info below the sliders
                    zazenCard {
                        VStack(spacing: KeisakuStyle.rowGap) {
                            if zen.isEnabled {
                                HStack {
                                    Text("Status")
                                        .foregroundStyle(Color.keisakuText)
                                    Spacer()
                                    Text(zen.statusSummary)
                                        .foregroundStyle(Color.keisakuSub)
                                }
                                .keisakuFont(14.5)
                                KeisakuDivider()
                            }

                            // Custom Keisaku inline pill toggle for Medium (replaces iOS menu picker)
                            HStack(spacing: 10) {
                                Text("Medium")
                                    .keisakuFont(14.5)
                                    .foregroundStyle(Color.keisakuText)
                                Spacer()
                                HStack(spacing: 2) {
                                    ForEach(ZenSoundMode.allCases) { mode in
                                        let isSelected = zen.soundMode == mode
                                        Button {
                                            guard zen.soundMode != mode else { return }
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                zen.soundMode = mode
                                            }
                                            Task { await zen.applySettingsChange() }
                                        } label: {
                                            Text(mode.title)
                                                .keisakuFont(11.5)
                                                .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuSub)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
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
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(2)
                                .background(Color.keisakuCardOff, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                )
                            }

                            KeisakuDivider()

                            Button {
                                showZenTitles = true
                            } label: {
                                HStack {
                                    Text("Title")
                                        .keisakuFont(14.5)
                                        .foregroundStyle(Color.keisakuText)
                                    Spacer()
                                    HStack(spacing: 5) {
                                        Text(zen.activeAlarmTitle)
                                            .keisakuFont(14.5)
                                            .foregroundStyle(Color.keisakuSub)
                                            .lineLimit(1)
                                        KeisakuChevron(color: .keisakuSub)
                                            .rotationEffect(.degrees(-90))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            KeisakuDivider()

                            Button {
                                showZenQuickControls = true
                            } label: {
                                HStack {
                                    Text("Pause or Turn Off Zen")
                                        .keisakuFont(14.5)
                                        .foregroundStyle(Color.keisakuAccent)
                                    Spacer()
                                    KeisakuChevron(color: .keisakuAccent)
                                        .rotationEffect(.degrees(-90))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 2)

                            if let error = zen.errorNotice {
                                KeisakuDivider()
                                Text(error)
                                    .keisakuFont(12)
                                    .foregroundStyle(Color.keisakuAccent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    Text("Zen pauses automatically while Zazen is running, and stays silent outside your chosen hours. Add \"Keisaku Zen\" to Control Center for quick pause controls.")
                        .keisakuFont(10.5)
                        .foregroundStyle(Color.keisakuSub)
                        .lineSpacing(3)
                        .padding(.horizontal, 8)
                }
                .padding(.horizontal, KeisakuStyle.sideMargin)
            }
            .contentMargins(.top, topCardMargin, for: .scrollContent)
            .contentMargins(.bottom, dockClearanceMargin, for: .scrollContent)
            .overlay(alignment: .top) {
                topStatusBarGradient(topInset: proxy.safeAreaInsets.top)
            }
        }
    }

    // MARK: - Zen Bell Title Sheet

    private var zenTitlesSheet: some View {
        KeisakuSheetContainer(
            title: "Bell Title",
            onDone: { showZenTitles = false },
            leading: {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isReorderingZenTitles.toggle()
                    }
                } label: {
                    Text(isReorderingZenTitles ? "Finish" : "Edit")
                        .keisakuFont(13)
                        .foregroundStyle(isReorderingZenTitles ? Color.keisakuText : Color.keisakuSub)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.keisakuCard, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                        )
                }
                .buttonStyle(.plain)
            }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Saved Titles")

                KeisakuSheetCard {
                    ForEach(Array(zen.savedTitles.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 {
                            KeisakuDivider()
                                .padding(.vertical, 10)
                        }
                        let isSelected = zen.activeTitleID == item.id
                        HStack(spacing: 12) {
                            Button {
                                guard !isReorderingZenTitles else { return }
                                Task {
                                    await zen.selectTitle(item)
                                    showZenTitles = false
                                }
                            } label: {
                                HStack {
                                    Text(item.text)
                                        .keisakuFont(15)
                                        .foregroundStyle(isSelected ? Color.keisakuAccent : Color.keisakuText)
                                    Spacer()
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if isReorderingZenTitles {
                                HStack(spacing: 6) {
                                    Button {
                                        guard idx > 0 else { return }
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            zen.moveTitles(from: IndexSet(integer: idx), to: idx - 1)
                                        }
                                    } label: {
                                        KeisakuChevron(color: idx > 0 ? .keisakuText : .keisakuSub.opacity(0.3))
                                            .rotationEffect(.degrees(180))
                                            .frame(width: 26, height: 26)
                                            .overlay(
                                                Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == 0)

                                    Button {
                                        guard idx < zen.savedTitles.count - 1 else { return }
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            zen.moveTitles(from: IndexSet(integer: idx), to: idx + 2)
                                        }
                                    } label: {
                                        KeisakuChevron(color: idx < zen.savedTitles.count - 1 ? .keisakuText : .keisakuSub.opacity(0.3))
                                            .frame(width: 26, height: 26)
                                            .overlay(
                                                Circle().strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == zen.savedTitles.count - 1)

                                    if !item.isBuiltIn {
                                        Button {
                                            Task { await zen.deleteTitles(at: IndexSet(integer: idx)) }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 10, weight: .light))
                                                .foregroundStyle(Color.keisakuAccent)
                                                .frame(width: 26, height: 26)
                                                .overlay(
                                                    Circle().strokeBorder(Color.keisakuAccent.opacity(0.55), lineWidth: KeisakuStyle.strokeWidth)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            } else {
                                KeisakuSheetCheckmark(isSelected: isSelected)
                            }
                        }
                    }
                }

                KeisakuSheetFooterNote("Shown on the Lock Screen when Zen bells ring.")
            }

            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Add New Title")

                KeisakuSheetCard(borderColor: Color.keisakuAccent.opacity(0.55)) {
                    HStack(spacing: 10) {
                        TextField(
                            "",
                            text: $draftZenTitle,
                            prompt: Text("Write bell title…").foregroundColor(Color.keisakuSub)
                        )
                        .keisakuFont(14.5)
                        .foregroundStyle(Color.keisakuText)
                        .tint(Color.keisakuAccent)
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
                            Text("Add")
                                .keisakuFont(13.5)
                                .foregroundStyle(Color.keisakuAccent)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Color.keisakuCardOff, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                                )
                        }
                        .buttonStyle(.plain)
                        .opacity(draftZenTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1.0)
                        .disabled(draftZenTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                KeisakuSheetFooterNote("Keep it short so it reads clearly on the Lock Screen and StandBy.")
            }
        }
        .onAppear {
            isReorderingZenTitles = false
            draftZenTitle = ""
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Zen Quick Control Sheet

    private var zenQuickControlSheet: some View {
        KeisakuSheetContainer(
            title: "Zen Controls",
            onDone: { showZenQuickControls = false }
        ) {
            KeisakuSheetCard {
                HStack {
                    Text("Status")
                        .keisakuFont(14.5)
                        .foregroundStyle(Color.keisakuText)
                    Spacer()
                    Text(zen.statusSummary)
                        .keisakuFont(14)
                        .foregroundStyle(Color.keisakuSub)
                }
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Pause Zen")

                KeisakuSheetCard {
                    let durations = [15, 30, 60, 120, 180]
                    ForEach(Array(durations.enumerated()), id: \.element) { idx, mins in
                        if idx > 0 {
                            KeisakuDivider()
                                .padding(.vertical, 10)
                        }
                        Button {
                            Task {
                                await zen.pause(minutes: mins)
                                showZenQuickControls = false
                            }
                        } label: {
                            HStack {
                                Text("Pause for \(mins) Min")
                                    .keisakuFont(15)
                                    .foregroundStyle(Color.keisakuText)
                                Spacer()
                                KeisakuChevron(color: .keisakuSub)
                                    .rotationEffect(.degrees(-90))
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            KeisakuSheetCard {
                Button {
                    Task {
                        await zen.resumeNow()
                        showZenQuickControls = false
                    }
                } label: {
                    HStack {
                        Text("Resume Zen Now")
                            .keisakuFont(15)
                            .foregroundStyle(Color.keisakuText)
                        Spacer()
                        KeisakuChevron(color: .keisakuSub)
                            .rotationEffect(.degrees(-90))
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                KeisakuDivider()
                    .padding(.vertical, 10)

                Button {
                    Task {
                        await zen.turnOff()
                        showZenQuickControls = false
                    }
                } label: {
                    HStack {
                        Text("Turn Off Zen")
                            .keisakuFont(15)
                            .foregroundStyle(Color.keisakuAccent)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Snaps the Object card cleanly to the top of the viewport as it approaches the top edge,
/// while still allowing free scrolling inside a tall Strikes card or past Object's top.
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
            // Downward flick past halfway of Strikes -> snap straight to Object top.
            target.rect.origin.y = snapOffset
        } else if context.velocity.dy < -0.35, proposedY < snapOffset * 0.55 {
            // Upward flick -> snap cleanly back to top of Strikes.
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
