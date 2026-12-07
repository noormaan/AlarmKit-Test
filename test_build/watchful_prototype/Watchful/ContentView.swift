import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var engine = SessionEngine()
    @StateObject private var objectStore = ObjectPatternStore()
    @ObservedObject private var zen = ZenManager.shared

    // Zazen Interval settings
    @AppStorage("zazen.intervalEnabled") private var intervalEnabled: Bool = true
    @AppStorage("zazen.objectEnabled") private var objectEnabled: Bool = false
    @State private var hours = 0
    @State private var minutes = 1
    @State private var seconds = 0
    @AppStorage("zazen.duration") private var zazenDuration: Double = Cue.defaultDuration

    // Sheets
    @State private var showWhyNote = false
    @State private var showZenQuickControls = false
    @State private var showObjectPatterns = false

    private var interval: TimeInterval {
        TimeInterval(hours * 3600 + minutes * 60 + seconds)
    }

    private var canStartZazen: Bool {
        if !intervalEnabled && !objectEnabled { return false }
        if intervalEnabled && !objectEnabled && interval == 0 { return false }
        return true
    }

    /// Derived locally from the engine's cycle start, so no engine publishes per tick.
    private var secondsUntilNextCue: Int {
        guard let start = engine.cycleStart else { return 0 }
        let elapsed = Date().timeIntervalSince(start)
        let remaining = max(0, engine.currentCueDuration + engine.currentInterval - elapsed)
        return Int(remaining.rounded(.up))
    }

    private var anySheetPresented: Bool {
        showWhyNote || showZenQuickControls || showObjectPatterns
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
        .onAppear {
            zazenDuration = min(3.0, max(1.0, zazenDuration.rounded()))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await zen.refreshOnForeground() }
            }
        }
    }

    // MARK: - Bottom Tab Navigation (Zazen & Zen)

    private var tabRoot: some View {
        TabView {
            zazenTab
                .tabItem {
                    Label("Zazen", systemImage: "circle.inset.filled")
                }

            zenTab
                .tabItem {
                    Label("Zen", systemImage: "bell.and.waves.left.and.right")
                }
        }
    }

    // MARK: - Tab 1: Zazen (Interval + Object)

    private var zazenTab: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    // Snap Target 1: Active Status (if running) + Interval Card
                    VStack(spacing: 16) {
                        if !engine.isSupported {
                            zazenCard {
                                Label("This device does not support haptics.", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(Color.keisakuAccent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        if engine.state == .running || engine.state == .paused {
                            zazenCard {
                                VStack(spacing: 10) {
                                    LabeledContent("Status", value: engine.state == .paused ? "Paused" : "Running")
                                    if engine.isIntervalActive {
                                        Divider()
                                        LabeledContent("Cues played", value: "\(engine.cueCount)")
                                        if engine.state == .running {
                                            Divider()
                                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                                LabeledContent("Next cue", value: "\(secondsUntilNextCue)s")
                                            }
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
                        }

                        // Interval Card (separate gray container)
                        zazenCard {
                            VStack(spacing: 14) {
                                Toggle("Interval", isOn: $intervalEnabled)
                                    .font(.headline)
                                    .disabled(engine.state != .idle)

                                if intervalEnabled {
                                    Divider()

                                    DurationSelector(hours: $hours, minutes: $minutes, seconds: $seconds)
                                        .disabled(engine.state != .idle)

                                    Divider()

                                    VStack(spacing: 12) {
                                        VStack(spacing: 4) {
                                            HStack {
                                                Text("Duration")
                                                Spacer()
                                                Text("\(Int(zazenDuration.rounded()))s")
                                                    .foregroundStyle(.secondary)
                                                    .monospacedDigit()
                                            }
                                            .font(.subheadline)
                                            Slider(value: $zazenDuration, in: 1.0...3.0, step: 1.0)
                                        }

                                        if engine.state == .idle {
                                            Button {
                                                engine.previewCue(
                                                    intensity: Cue.defaultIntensity,
                                                    sharpness: Cue.defaultSharpness,
                                                    duration: zazenDuration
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
                                    .disabled(engine.state != .idle)
                                }
                            }
                        }
                    }
                    .id("zazenIntervalTarget")

                    // Snap Target 2: Object Card (snaps cleanly to the top when scrolling down) + Footer
                    VStack(alignment: .leading, spacing: 12) {
                        zazenCard {
                            VStack(spacing: 14) {
                                Toggle("Object", isOn: $objectEnabled)
                                    .font(.headline)
                                    .disabled(engine.state != .idle)

                                if objectEnabled {
                                    Divider()
                                    objectControlsView
                                }
                            }
                        }

                        Button {
                            showWhyNote = true
                        } label: {
                            Label("Why keep the screen on?", systemImage: "info.circle")
                                .font(.footnote)
                        }
                        .padding(.horizontal, 12)
                    }
                    .frame(
                        minHeight: (intervalEnabled && objectEnabled) ? max(0, proxy.size.height - 28) : nil,
                        alignment: .top
                    )
                    .id("zazenObjectTarget")
                }
                .padding(.horizontal, 16)
                .scrollTargetLayout()
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .contentMargins(.bottom, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            stickyZazenActionBar
        }
    }

    private func zazenCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
    }

    private let stickyActionWidth: CGFloat = 224

    private func stickyBottomBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack {
            Spacer(minLength: 0)
            content()
                .frame(width: stickyActionWidth)
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var stickyZazenActionBar: some View {
        stickyBottomBar {
            if engine.state == .idle {
                Button {
                    zen.pauseForZazen()
                    let config = ZazenSessionConfig(
                        intervalEnabled: intervalEnabled && interval > 0,
                        intervalSeconds: max(1, interval),
                        intervalCueDuration: zazenDuration,
                        intervalIntensity: Cue.defaultIntensity,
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
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            Color.keisakuAccent.opacity(canStartZazen ? 1.0 : 0.35),
                            in: Capsule()
                        )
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
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.keisakuAccent, lineWidth: 1.5)
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Capsule())
            }
        }
    }

    // MARK: - Object Controls (inside Zazen Section)

    private var objectControlsView: some View {
        VStack(spacing: 14) {
            if intervalEnabled && objectEnabled {
                Text("Running with Interval · Object plays at 50% intensity")
                    .font(.caption)
                    .foregroundStyle(Color.keisakuAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.keisakuAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Top bar: Pattern Selector (left) + Sharp/Smooth toggle (right)
            HStack(spacing: 8) {
                Button {
                    showObjectPatterns = true
                } label: {
                    HStack(spacing: 8) {
                        MiniPatternChart(cues: objectStore.cues, width: 30, height: 15)
                        Text(objectStore.activePatternName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(red: 38/255, green: 38/255, blue: 41/255), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(engine.state != .idle)

                Spacer()

                HStack(spacing: 2) {
                    stylePillButton(title: "Sharp", smoothValue: false)
                    stylePillButton(title: "Smooth", smoothValue: true)
                }
                .padding(2)
                .background(Color(red: 18/255, green: 18/255, blue: 20/255), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .disabled(engine.state != .idle)
            }

            // Interactive Chart
            ObjectPatternChart(
                store: objectStore,
                isDisabled: engine.state != .idle,
                isPlaying: engine.state == .running && engine.isObjectActive,
                loopStart: engine.objectLoopStart,
                loopDuration: engine.activeConfig?.objectLoopDuration ?? objectStore.totalLoopDuration
            )

            // Sliders: Cues (2-10), Duration (0.1-2.0s), Gap (0.1-3.0s)
            VStack(spacing: 10) {
                VStack(spacing: 4) {
                    HStack {
                        Text("Cues")
                        Spacer()
                        Text("\(objectStore.cues.count)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    Slider(
                        value: Binding(
                            get: { Double(objectStore.cues.count) },
                            set: { objectStore.setCueCount(Int($0.rounded())) }
                        ),
                        in: 2...10,
                        step: 1
                    )
                }

                VStack(spacing: 4) {
                    HStack {
                        Text("Duration")
                        Spacer()
                        Text(String(format: "%.1fs", objectStore.duration))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    Slider(
                        value: Binding(
                            get: { objectStore.duration },
                            set: { objectStore.setDuration($0) }
                        ),
                        in: 0.1...2.0,
                        step: 0.1
                    )
                }

                VStack(spacing: 4) {
                    HStack {
                        Text("Gap")
                        Spacer()
                        Text(String(format: "%.1fs", objectStore.gap))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    Slider(
                        value: Binding(
                            get: { objectStore.gap },
                            set: { objectStore.setGap($0) }
                        ),
                        in: 0.1...3.0,
                        step: 0.1
                    )
                }
            }
            .disabled(engine.state != .idle)

            // Total Loop Summary
            HStack {
                Text("Total Loop")
                    .font(.subheadline)
                Spacer()
                Text(String(format: "%.1fs", objectStore.totalLoopDuration))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.keisakuAccent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(red: 38/255, green: 38/255, blue: 41/255), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func stylePillButton(title: String, smoothValue: Bool) -> some View {
        let isSelected = objectStore.isSmooth == smoothValue
        return Button {
            objectStore.setSmooth(smoothValue)
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? .black : .secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    isSelected ? Color.keisakuAccent : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 2: Zen (Daily Mode)

    private var zenTab: some View {
        Form {
            Section {
                if zen.isEnabled {
                    LabeledContent("Status", value: zen.statusSummary)
                }

                Picker("Interval", selection: $zen.intervalMinutes) {
                    ForEach(ZenManager.intervalOptions, id: \.self) { mins in
                        Text("\(mins) min").tag(mins)
                    }
                }
                .onChange(of: zen.intervalMinutes) { _, _ in
                    Task { await zen.applySettingsChange() }
                }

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

                Picker("Cue", selection: $zen.soundMode) {
                    ForEach(ZenSoundMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .onChange(of: zen.soundMode) { _, _ in
                    Task { await zen.applySettingsChange() }
                }

                Button {
                    showZenQuickControls = true
                } label: {
                    Label("Pause or Turn Off Zen…", systemImage: "moon.zzz")
                }

                if let error = zen.errorNotice {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.keisakuAccent)
                }
            } footer: {
                Text("Zen pauses automatically while Zazen is running, and stays silent outside your chosen hours. Add \"Keisaku Zen\" to Control Center for quick pause controls.")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            stickyZenActionBar
        }
    }

    private var stickyZenActionBar: some View {
        let isZenPaused = zen.isEnabled && (zen.pausedForZazen || zen.isTemporarilyPaused)

        return stickyBottomBar {
            if !zen.isEnabled {
                Button {
                    Task { await zen.setEnabled(true) }
                } label: {
                    Text("Start")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color.keisakuAccent, in: Capsule())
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
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.keisakuAccent, lineWidth: 1.5)
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Capsule())
            }
        }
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
                    the phone or switch apps during Zazen, cues will not fire.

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
