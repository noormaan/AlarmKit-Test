import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var engine = SessionEngine()
    @ObservedObject private var zen = ZenManager.shared

    @State private var hours = 0
    @State private var minutes = 1
    @State private var seconds = 0
    @AppStorage("zazen.intensity") private var zazenIntensity: Double = Cue.defaultIntensity
    @AppStorage("zazen.sharpness") private var zazenSharpness: Double = Cue.defaultSharpness
    @AppStorage("zazen.duration") private var zazenDuration: Double = Cue.defaultDuration
    @State private var showWhyNote = false
    @State private var showZenQuickControls = false

    private var interval: TimeInterval {
        TimeInterval(hours * 3600 + minutes * 60 + seconds)
    }

    /// Derived locally from the engine's cycle start, so no engine publishes per tick.
    /// One cycle is the cue duration plus the interval, so the next cue is due `cycle` after
    /// the current cue began.
    private var secondsUntilNextCue: Int {
        guard let start = engine.cycleStart else { return 0 }
        let elapsed = Date().timeIntervalSince(start)
        let remaining = max(0, engine.currentCueDuration + engine.currentInterval - elapsed)
        return Int(remaining.rounded(.up))
    }

    private var anySheetPresented: Bool {
        showWhyNote || showZenQuickControls
    }

    var body: some View {
        ZStack {
            if engine.isDimmed {
                BlackoutView { engine.noteInteraction() }
                    .transition(.opacity)
            } else {
                mainContent
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: engine.isDimmed)
        // Hides the whole status bar (clock, battery, Wi-Fi) along with the UI during the
        // blackout, so the screen goes genuinely dark rather than leaving lit pixels along
        // the top edge — which also matters on OLED.
        .statusBarHidden(engine.isDimmed)
        .persistentSystemOverlays(engine.isDimmed ? .hidden : .automatic)
        .sheet(isPresented: $showWhyNote) {
            whySheet
        }
        .sheet(isPresented: $showZenQuickControls) {
            zenQuickControlSheet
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
    }

    // MARK: - Main UI

    private var mainContent: some View {
        NavigationStack {
            Form {
                if !engine.isSupported {
                    Section {
                        Label("This device does not support haptics.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.keisakuAccent)
                    }
                }

                // MARK: Zazen (Sitting Mode)
                Section {
                    DurationSelector(hours: $hours, minutes: $minutes, seconds: $seconds)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .disabled(engine.state != .idle)

                    if engine.state == .running || engine.state == .paused {
                        LabeledContent("Status", value: engine.state == .paused ? "Paused" : "Running")
                        LabeledContent("Cues played", value: "\(engine.cueCount)")
                        if engine.state == .running {
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                LabeledContent("Next cue", value: "\(secondsUntilNextCue)s")
                            }
                        }
                        if let notice = engine.missedCueNotice {
                            Text(notice)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Haptic tuning sliders (saved automatically)
                    VStack(spacing: 12) {
                        VStack(spacing: 4) {
                            HStack {
                                Text("Intensity")
                                Spacer()
                                Text("\(Int((zazenIntensity * 100).rounded()))%")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                            Slider(value: $zazenIntensity, in: 0.10...1.00, step: 0.05)
                        }

                        VStack(spacing: 4) {
                            HStack {
                                Text("Sharpness")
                                Spacer()
                                Text("\(Int((zazenSharpness * 100).rounded()))%")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                            Slider(value: $zazenSharpness, in: 0.00...1.00, step: 0.05)
                        }

                        VStack(spacing: 4) {
                            HStack {
                                Text("Duration")
                                Spacer()
                                Text(String(format: "%.1fs", zazenDuration))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                            Slider(value: $zazenDuration, in: 0.2...3.0, step: 0.1)
                        }

                        if engine.state == .idle {
                            Button {
                                engine.previewCue(
                                    intensity: zazenIntensity,
                                    sharpness: zazenSharpness,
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
                    .padding(.vertical, 4)
                    .disabled(engine.state != .idle)

                    // Two distinct buttons rather than one that swaps role: changing a
                    // Button's role rebuilds it, which can swallow the first tap.
                    if engine.state == .idle {
                        Button {
                            zen.pauseForZazen()
                            engine.start(
                                interval: interval,
                                intensity: zazenIntensity,
                                sharpness: zazenSharpness,
                                duration: zazenDuration
                            )
                        } label: {
                            Text("Start Zazen")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(
                                    Color.keisakuAccent.opacity(interval == 0 ? 0.35 : 1.0),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .disabled(interval == 0)
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
                        .listRowSeparator(.hidden)
                    } else {
                        Button {
                            engine.stop()
                            Task { await zen.resumeFromZazen() }
                        } label: {
                            Text("Stop Zazen")
                                .font(.headline)
                                .foregroundStyle(Color.keisakuAccent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.keisakuAccent, lineWidth: 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
                        .listRowSeparator(.hidden)
                    }
                } footer: {
                    Button {
                        showWhyNote = true
                    } label: {
                        Label("Why keep the screen on?", systemImage: "info.circle")
                            .font(.footnote)
                    }
                }

                // MARK: Zen (Daily Mode)
                Section {
                    Toggle("Zen", isOn: Binding(
                        get: { zen.isEnabled },
                        set: { newValue in
                            Task { await zen.setEnabled(newValue) }
                        }
                    ))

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
            .navigationTitle("Keisaku")
        }
    }

    // MARK: - Zen Quick Control Sheet (opened from Control Center or Zen section)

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
                    if !zen.isEnabled || zen.isTemporarilyPaused {
                        Button {
                            Task {
                                await zen.resumeNow()
                                showZenQuickControls = false
                            }
                        } label: {
                            Label("Resume Zen Now", systemImage: "play.circle")
                        }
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
