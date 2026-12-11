import SwiftUI
import UIKit

// MARK: - Mini Custom Block-Chart Icon

struct MiniPatternChart: View {
    let cues: [Int]
    var width: CGFloat = 34
    var height: CGFloat = 16

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(cues.enumerated()), id: \.offset) { _, pct in
                let fraction = pct == 0 ? 0.12 : max(0.16, CGFloat(pct) / 100.0)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.keisakuAccent)
                    .opacity(pct == 0 ? 0.25 : 1.0)
                    .frame(maxWidth: 5, minHeight: 2)
                    .frame(height: max(2, height * fraction))
            }
        }
        .frame(width: width, height: height, alignment: .bottom)
    }
}

// MARK: - Reusable Haptic Editor (used by both Zazen Strikes and Zazen Object)

enum HapticEditorCollapseMode {
    case none
    /// Strikes: hides chart, sliders, and summary behind a top-right Edit button.
    case entireEditor
    /// Object: keeps chart visible, shows connected summary pill + Edit button below chart, hides 3 sliders under Edit.
    case slidersOnly
}

struct HapticEditorView: View {
    @ObservedObject var store: ObjectPatternStore
    let isDisabled: Bool
    let isPlaying: Bool
    let playStart: Date?
    let playDuration: TimeInterval
    let isLooping: Bool
    let summaryTitle: String?
    let summaryDuration: TimeInterval
    var forceSmooth: Bool = false
    var collapseMode: HapticEditorCollapseMode = .none
    @Binding var isExpanded: Bool
    let onOpenPatterns: () -> Void

    init(
        store: ObjectPatternStore,
        isDisabled: Bool,
        isPlaying: Bool,
        playStart: Date?,
        playDuration: TimeInterval,
        isLooping: Bool,
        summaryTitle: String? = nil,
        summaryDuration: TimeInterval = 0,
        forceSmooth: Bool = false,
        collapseMode: HapticEditorCollapseMode = .none,
        isExpanded: Binding<Bool> = .constant(true),
        onOpenPatterns: @escaping () -> Void
    ) {
        self.store = store
        self.isDisabled = isDisabled
        self.isPlaying = isPlaying
        self.playStart = playStart
        self.playDuration = playDuration
        self.isLooping = isLooping
        self.summaryTitle = summaryTitle
        self.summaryDuration = summaryDuration
        self.forceSmooth = forceSmooth
        self.collapseMode = collapseMode
        self._isExpanded = isExpanded
        self.onOpenPatterns = onOpenPatterns
    }

    var body: some View {
        VStack(spacing: 14) {
            // Top bar: Pattern Selector (left) + Sharp/Smooth toggle OR borderless #FFA600 Edit toggle (right)
            HStack(spacing: 8) {
                Button(action: onOpenPatterns) {
                    HStack(spacing: 8) {
                        MiniPatternChart(cues: store.cues, width: 30, height: 15)
                        Text(store.activePatternName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(red: 18/255, green: 18/255, blue: 20/255), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)

                Spacer()

                if store.allowSmooth {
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
                    .disabled(isDisabled)
                } else if collapseMode == .entireEditor {
                    editExpandButton
                }
            }

            // Chart (hidden when collapseMode == .entireEditor && !isExpanded; always visible for .slidersOnly & .none)
            if collapseMode != .entireEditor || isExpanded {
                ObjectPatternChart(
                    store: store,
                    isDisabled: isDisabled,
                    isPlaying: isPlaying,
                    loopStart: playStart,
                    loopDuration: playDuration,
                    isLooping: isLooping,
                    forceSmooth: forceSmooth
                )
            }

            // Object footer row right under chart: connected Loop Duration pill (left) + Edit toggle (right)
            if collapseMode == .slidersOnly {
                HStack(spacing: 8) {
                    if let summaryTitle {
                        HStack(spacing: 7) {
                            Text(summaryTitle)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                            Text(String(format: "%.1fs", summaryDuration))
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.keisakuAccent)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color(red: 18/255, green: 18/255, blue: 20/255), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                    }

                    Spacer()

                    editExpandButton
                }
            }

            // Sliders (shown when uncollapsed or expanded)
            if collapseMode == .none || isExpanded {
                VStack(spacing: 10) {
                    VStack(spacing: 4) {
                        HStack {
                            Text(store.countSliderLabel)
                            Spacer()
                            Text("\(store.cues.count)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.subheadline)
                        Slider(
                            value: Binding(
                                get: { Double(store.cues.count) },
                                set: { store.setCueCount(Int($0.rounded())) }
                            ),
                            in: Double(store.minCueCount)...10.0,
                            step: 1
                        )
                    }

                    VStack(spacing: 4) {
                        HStack {
                            Text("Duration")
                            Spacer()
                            Text(String(format: "%.1fs", store.duration))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.subheadline)
                        Slider(
                            value: Binding(
                                get: { store.duration },
                                set: { store.setDuration($0) }
                            ),
                            in: 0.1...2.0,
                            step: 0.1
                        )
                    }

                    VStack(spacing: 4) {
                        HStack {
                            Text("Gap")
                            Spacer()
                            Text(store.cues.count < 2 ? "—" : String(format: "%.1fs", store.gap))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.subheadline)
                        Slider(
                            value: Binding(
                                get: { store.gap },
                                set: { store.setGap($0) }
                            ),
                            in: 0.0...3.0,
                            step: 0.1
                        )
                        .disabled(store.cues.count < 2)
                    }
                    .opacity(store.cues.count < 2 ? 0.45 : 1.0)
                }
                .disabled(isDisabled)

                // Full-width Duration Summary Pill for Strikes (entireEditor) and .none modes
                if collapseMode != .slidersOnly, let summaryTitle {
                    HStack {
                        Text(summaryTitle)
                            .font(.subheadline)
                        Spacer()
                        Text(String(format: "%.1fs", summaryDuration))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.keisakuAccent)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(red: 38/255, green: 38/255, blue: 41/255), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private var editExpandButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.24)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Text("Edit")
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .foregroundStyle(Color.keisakuAccent)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        }
        .buttonStyle(.plain)
    }

    private func stylePillButton(title: String, smoothValue: Bool) -> some View {
        let effectiveSmooth = forceSmooth || store.isSmooth
        let isSelected = effectiveSmooth == smoothValue
        let isLockedOut = forceSmooth && !smoothValue
        return Button {
            guard !isLockedOut else { return }
            store.setSmooth(smoothValue)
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
        .opacity(isLockedOut ? 0.35 : 1.0)
        .disabled(isLockedOut)
    }
}

// MARK: - Interactive Haptic Pattern Chart (Sharp blocks & Smooth edge-to-edge curve)

struct ObjectPatternChart: View {
    @ObservedObject var store: ObjectPatternStore
    let isDisabled: Bool
    let isPlaying: Bool
    let loopStart: Date?
    let loopDuration: TimeInterval
    var isLooping: Bool = true
    var forceSmooth: Bool = false

    @State private var activeDragIndex: Int?
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private let chartPadding: CGFloat = 12
    private let canvasHeight: CGFloat = 170

    var body: some View {
        GeometryReader { outerGeo in
            let containerW = outerGeo.size.width
            let containerH = outerGeo.size.height
            let usableW = max(1, containerW - chartPadding * 2)

            ZStack(alignment: .topLeading) {
                // 1. Subtle 10%-step horizontal grid lines (no axis numbers)
                gridLayer(width: usableW, height: canvasHeight)
                    .offset(x: chartPadding, y: chartPadding)

                // 2. Smooth mode: edge-to-edge curve + static top-to-bottom vertical fade
                if forceSmooth || (store.allowSmooth && store.isSmooth) {
                    smoothCurveLayer(
                        containerW: containerW,
                        containerH: containerH,
                        padX: chartPadding,
                        usableW: usableW
                    )
                }

                // 3. Cue blocks (Sharp) or centered draggable nodes (Smooth)
                barsAndNodesLayer(usableW: usableW, height: canvasHeight)
                    .frame(width: usableW, height: canvasHeight)
                    .offset(x: chartPadding, y: chartPadding)

                // 4. Playhead aligned to the full chart container height
                if isPlaying, let loopStart {
                    TimelineView(.animation) { context in
                        let elapsed = max(0, context.date.timeIntervalSince(loopStart))
                        let safeDur = max(0.1, loopDuration)
                        let shouldShow = isLooping || elapsed <= safeDur
                        let progress: Double = isLooping
                            ? (elapsed.truncatingRemainder(dividingBy: safeDur)) / safeDur
                            : min(1.0, elapsed / safeDur)
                        let xPos = chartPadding + CGFloat(progress) * usableW

                        if shouldShow {
                            Rectangle()
                                .fill(Color.white)
                                .frame(width: 2, height: containerH)
                                .shadow(color: .white.opacity(0.85), radius: 4)
                                .offset(x: xPos - 1, y: 0)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard !isDisabled, !store.cues.isEmpty else { return }
                        let count = store.cues.count
                        let localX = value.location.x - chartPadding
                        let colIndex: Int
                        if let existing = activeDragIndex {
                            colIndex = existing
                        } else {
                            let raw = Int(floor((localX / usableW) * CGFloat(count)))
                            colIndex = max(0, min(count - 1, raw))
                            activeDragIndex = colIndex
                            selectionFeedback.prepare()
                        }

                        let localY = value.location.y - chartPadding
                        let relY = 1.0 - (localY / canvasHeight)
                        let clamped = max(0.0, min(1.0, relY))
                        let snapped = Int((clamped * 10.0).rounded()) * 10
                        if store.cues[colIndex] != snapped {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            store.setCueIntensity(at: colIndex, to: snapped)
                        }
                    }
                    .onEnded { _ in
                        activeDragIndex = nil
                    }
            )
        }
        .frame(height: canvasHeight + chartPadding * 2)
        .background(Color(red: 18/255, green: 18/255, blue: 20/255))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func gridLayer(width: CGFloat, height: CGFloat) -> some View {
        Canvas { context, size in
            for step in 0...10 {
                let y = size.height * (CGFloat(step) / 10.0)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(
                    path,
                    with: .color(Color.white.opacity(0.07)),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func smoothCurveLayer(
        containerW: CGFloat,
        containerH: CGFloat,
        padX: CGFloat,
        usableW: CGFloat
    ) -> some View {
        let cues = store.cues
        let count = cues.count
        let slotW = usableW / CGFloat(max(1, count))
        let topOffset = chartPadding

        let pts: [CGPoint] = cues.enumerated().map { idx, pct in
            CGPoint(
                x: padX + (CGFloat(idx) + 0.5) * slotW,
                y: topOffset + canvasHeight * (1.0 - CGFloat(pct) / 100.0)
            )
        }

        let curvePath: Path = {
            guard count > 0 else { return Path() }
            var extended: [CGPoint] = []
            extended.append(CGPoint(x: pts[count - 1].x - usableW, y: pts[count - 1].y))
            extended.append(contentsOf: pts)
            extended.append(CGPoint(x: pts[0].x + usableW, y: pts[0].y))

            var p = Path()
            p.move(to: extended[0])
            let minY = topOffset
            let maxY = topOffset + canvasHeight

            for i in 0..<(extended.count - 1) {
                let p0 = extended[max(0, i - 1)]
                let p1 = extended[i]
                let p2 = extended[i + 1]
                let p3 = extended[min(extended.count - 1, i + 2)]

                let cp1 = CGPoint(
                    x: p1.x + (p2.x - p0.x) / 6.0,
                    y: max(minY, min(maxY, p1.y + (p2.y - p0.y) / 6.0))
                )
                let cp2 = CGPoint(
                    x: p2.x - (p3.x - p1.x) / 6.0,
                    y: max(minY, min(maxY, p2.y - (p3.y - p1.y) / 6.0))
                )
                p.addCurve(to: p2, control1: cp1, control2: cp2)
            }
            return p
        }()

        let areaPath: Path = {
            guard count > 0 else { return Path() }
            var p = curvePath
            let lastX = pts[0].x + usableW
            let firstX = pts[count - 1].x - usableW
            p.addLine(to: CGPoint(x: lastX, y: containerH))
            p.addLine(to: CGPoint(x: firstX, y: containerH))
            p.closeSubpath()
            return p
        }()

        return ZStack {
            // Static top-to-bottom vertical gradient pinned to the full chart container
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.keisakuAccent.opacity(0.34), Color.keisakuAccent.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: containerW, height: containerH)
                .mask(areaPath)

            curvePath
                .stroke(Color.keisakuAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .frame(width: containerW, height: containerH)
        .allowsHitTesting(false)
    }

    private func barsAndNodesLayer(usableW: CGFloat, height: CGFloat) -> some View {
        let count = max(1, store.cues.count)
        let slotW = usableW / CGFloat(count)
        let blockW: CGFloat
        if count == 1 {
            blockW = min(usableW - 8, max(8, slotW * 0.6))
        } else {
            // Keep at least the 0.1s visual separation between blocks even when gap is 0.0s.
            let visualGap = max(0.1, store.gap)
            let step = max(0.2, store.duration + visualGap)
            let durRatio = CGFloat(store.duration / step)
            blockW = min(usableW - 8, max(8, slotW * durRatio))
        }
        let renderSmooth = forceSmooth || (store.allowSmooth && store.isSmooth)

        return HStack(spacing: 0) {
            ForEach(Array(store.cues.enumerated()), id: \.offset) { index, pct in
                let barH = height * (CGFloat(pct) / 100.0)
                let isDragging = activeDragIndex == index

                ZStack(alignment: .bottom) {
                    if !renderSmooth {
                        // Flat #FFA600 block centered symmetrically inside its slot
                        ZStack(alignment: .top) {
                            RoundedRectangle(cornerRadius: pct == 0 ? 3 : 7, style: .continuous)
                                .fill(pct == 0 ? Color.white.opacity(0.18) : Color.keisakuAccent)
                                .frame(width: blockW, height: max(4, barH))
                                .shadow(
                                    color: isDragging && pct > 0 ? Color.keisakuAccent.opacity(0.55) : .clear,
                                    radius: 8
                                )

                            if pct >= 10 {
                                Capsule()
                                    .fill(Color.black.opacity(0.30))
                                    .frame(width: min(18, blockW * 0.55), height: 3)
                                    .padding(.top, 4)
                            }
                        }
                    } else {
                        // Centered draggable node sitting cleanly on the Smooth curve
                        let nodeSize: CGFloat = isDragging ? 15 : 12
                        Circle()
                            .fill(isDragging ? Color.keisakuAccent : Color.white)
                            .frame(width: nodeSize, height: nodeSize)
                            .overlay(
                                Circle()
                                    .stroke(isDragging ? Color.white : Color.keisakuAccent, lineWidth: 2.5)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 3)
                            .offset(y: -(barH - nodeSize / 2))
                    }
                }
                .frame(width: slotW, height: height, alignment: .bottom)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Haptic Patterns Sheet (select, drag-to-reorder, delete custom, save/overwrite)

struct ObjectPatternsSheet: View {
    @ObservedObject var store: ObjectPatternStore
    @Binding var isPresented: Bool

    @State private var draftName: String = ""
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.patterns) { pattern in
                        Button {
                            store.select(pattern)
                            isPresented = false
                        } label: {
                            HStack(spacing: 12) {
                                MiniPatternChart(cues: pattern.cues, width: 40, height: 18)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pattern.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(patternSubtitle(for: pattern))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if store.activePatternID == pattern.id {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.keisakuAccent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .deleteDisabled(pattern.isBuiltIn)
                    }
                    .onMove { store.move(from: $0, to: $1) }
                    .onDelete { store.delete(at: $0) }
                } header: {
                    Text("Saved Patterns")
                } footer: {
                    Text("Tap Reorder to drag patterns into your preferred order. Swipe left to delete custom patterns.")
                }

                Section {
                    HStack(spacing: 10) {
                        TextField("Pattern name", text: $draftName)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()

                        Button {
                            _ = store.saveCurrent(named: draftName)
                            draftName = ""
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.down")
                                Text("Save")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.keisakuAccent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Save Current Pattern")
                } footer: {
                    Text("Saving with an existing name overwrites that pattern in place.")
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle(store.sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode == .active ? "Finish" : "Reorder") {
                        withAnimation {
                            editMode = (editMode == .active) ? .inactive : .active
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        isPresented = false
                    }
                }
            }
            .onAppear {
                if let activeID = store.activePatternID,
                   let match = store.patterns.first(where: { $0.id == activeID }) {
                    draftName = match.name
                } else {
                    draftName = ""
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func patternSubtitle(for pattern: ObjectPattern) -> String {
        let countWord = pattern.cues.count == 1
            ? "1 \(store.unitSingular)"
            : "\(pattern.cues.count) \(store.unitPlural)"
        if store.allowSmooth {
            return "\(countWord) · \(String(format: "%.1fs", pattern.totalLoopDuration)) · \(pattern.isSmooth ? "Smooth" : "Sharp")"
        } else {
            return "\(countWord) · \(String(format: "%.1fs", pattern.totalBurstDuration))"
        }
    }
}
