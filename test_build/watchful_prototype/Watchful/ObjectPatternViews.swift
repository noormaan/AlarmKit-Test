import SwiftUI
import UIKit

// MARK: - Mini Custom Block-Chart Icon

struct MiniPatternChart: View {
    let cues: [Int]
    var width: CGFloat = 26
    var height: CGFloat = 14

    var body: some View {
        let spacing: CGFloat = cues.count > 7 ? 1.5 : 2.5
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(Array(cues.enumerated()), id: \.offset) { _, pct in
                let fraction = pct == 0 ? 0.14 : max(0.18, CGFloat(pct) / 100.0)
                Capsule()
                    .fill(pct == 0 ? Color.keisakuStrokeMuted : Color.keisakuAccent)
                    .frame(width: KeisakuStyle.strokeWidth, height: max(2, height * fraction))
            }
        }
        .frame(width: width, height: height, alignment: .bottom)
    }
}

// MARK: - Open-Bottom Rounded-Top Block Shape (Sharp Mode)

/// Outline-only Sharp bar with a completely rounded top arch that scales across all widths/heights
/// and ends cleanly at open bottom endpoints with no bottom closing line.
struct OpenTopRoundedArch: Shape {
    let lineWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let half = lineWidth / 2.0
        let left = rect.minX + half
        let right = rect.maxX - half
        let top = rect.minY + half
        let bottom = rect.maxY
        let innerW = max(0, right - left)
        let innerH = max(0, bottom - top)
        let r = min(innerW / 2.0, innerH)
        let k = r * 0.55228475

        var path = Path()
        path.move(to: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: left, y: top + r))
        path.addCurve(
            to: CGPoint(x: left + r, y: top),
            control1: CGPoint(x: left, y: top + r - k),
            control2: CGPoint(x: left + r - k, y: top)
        )
        path.addLine(to: CGPoint(x: right - r, y: top))
        path.addCurve(
            to: CGPoint(x: right, y: top + r),
            control1: CGPoint(x: right - r + k, y: top),
            control2: CGPoint(x: right, y: top + r - k)
        )
        path.addLine(to: CGPoint(x: right, y: bottom))
        return path
    }
}

// MARK: - Reusable Haptic Editor (used by both Zazen Strikes and Zazen Object)

enum HapticEditorCollapseMode {
    case none
    /// Strikes: hides chart, sliders, and summary behind a top-right Edit button.
    case entireEditor
    /// Object: keeps chart visible, shows inline Loop Duration + Edit button below chart, hides 3 sliders under Edit.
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
    let onTestHaptic: (() -> Void)?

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
        onOpenPatterns: @escaping () -> Void,
        onTestHaptic: (() -> Void)? = nil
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
        self.onTestHaptic = onTestHaptic
    }

    var body: some View {
        VStack(spacing: KeisakuStyle.rowGap) {
            // Top bar: Borderless Pattern Selector (left) + Outline Sharp/Smooth toggle OR borderless #FFA600 Edit toggle (right)
            HStack(spacing: 8) {
                Button(action: onOpenPatterns) {
                    HStack(spacing: 8) {
                        MiniPatternChart(cues: store.cues, width: 26, height: 14)
                        Text(store.activePatternName)
                            .keisakuFont(14.5)
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                        KeisakuChevron(color: .keisakuSub)
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)

                Spacer()

                if store.allowSmooth {
                    HStack(spacing: 0) {
                        stylePillButton(title: "Sharp", smoothValue: false)
                        stylePillButton(title: "Smooth", smoothValue: true)
                    }
                    .background(
                        Capsule()
                            .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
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

            // Object footer row right under chart: inline Loop Duration (left) + Edit toggle (right)
            if collapseMode == .slidersOnly {
                HStack(spacing: 8) {
                    if let summaryTitle {
                        HStack(spacing: 6) {
                            Text(summaryTitle)
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuSub)
                            Text(String(format: "%.1fs", summaryDuration))
                                .keisakuFont(14.5, tracking: .number)
                                .monospacedDigit()
                                .foregroundStyle(Color.keisakuAccent)
                        }
                    }

                    Spacer()

                    editExpandButton
                }
            }

            // Sliders (shown when uncollapsed or expanded)
            if collapseMode == .none || isExpanded {
                VStack(spacing: 10) {
                    VStack(spacing: 5) {
                        HStack(spacing: 6) {
                            Text(store.countSliderLabel)
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Button {
                                let feedback = UISelectionFeedbackGenerator()
                                feedback.selectionChanged()
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    store.togglePatternLinked()
                                }
                            } label: {
                                KeisakuLinkIcon(isLinked: store.isPatternLinked)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isDisabled)
                            .accessibilityLabel(store.isPatternLinked ? "Proportional pattern link on" : "Proportional pattern link off")

                            Spacer()
                            Text("\(store.cues.count)")
                                .keisakuFont(14.5, tracking: .number)
                                .foregroundStyle(Color.keisakuSub)
                                .monospacedDigit()
                        }
                        KeisakuSlider(
                            value: Binding(
                                get: { Double(store.cues.count) },
                                set: { store.setCueCount(Int($0.rounded())) }
                            ),
                            range: Double(store.minCueCount)...10.0,
                            step: 1,
                            isDisabled: isDisabled
                        )
                    }

                    VStack(spacing: 5) {
                        HStack {
                            Text("Duration")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            Text(String(format: "%.1fs", store.duration))
                                .keisakuFont(14.5, tracking: .number)
                                .foregroundStyle(Color.keisakuSub)
                                .monospacedDigit()
                        }
                        KeisakuSlider(
                            value: Binding(
                                get: { store.duration },
                                set: { store.setDuration($0) }
                            ),
                            range: 0.1...2.0,
                            step: 0.1,
                            isDisabled: isDisabled
                        )
                    }

                    VStack(spacing: 5) {
                        HStack {
                            Text("Gap")
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuText)
                            Spacer()
                            Text(store.cues.count < 2 ? "—" : String(format: "%.1fs", store.gap))
                                .keisakuFont(14.5, tracking: .number)
                                .foregroundStyle(Color.keisakuSub)
                                .monospacedDigit()
                        }
                        KeisakuSlider(
                            value: Binding(
                                get: { store.gap },
                                set: { store.setGap($0) }
                            ),
                            range: 0.0...3.0,
                            step: 0.1,
                            isDisabled: isDisabled || store.cues.count < 2
                        )
                    }
                    .opacity(store.cues.count < 2 ? 0.45 : 1.0)
                }
                .disabled(isDisabled)

                // Inline Duration Summary (left) + optional Test Haptic (right) for Strikes (entireEditor) and .none modes
                if collapseMode != .slidersOnly, let summaryTitle {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Text(summaryTitle)
                                .keisakuFont(14.5)
                                .foregroundStyle(Color.keisakuSub)
                            Text(String(format: "%.1fs", summaryDuration))
                                .keisakuFont(14.5, tracking: .number)
                                .monospacedDigit()
                                .foregroundStyle(Color.keisakuAccent)
                        }

                        Spacer()

                        if let onTestHaptic {
                            Button(action: onTestHaptic) {
                                HStack(spacing: 5) {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 13, weight: .light))
                                    Text("Test Haptic")
                                        .keisakuFont(14.5)
                                }
                                .foregroundStyle(Color.keisakuAccent)
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isDisabled)
                        }
                    }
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
            HStack(spacing: 5) {
                Text("Edit")
                    .keisakuFont(14.5)
                KeisakuChevron(color: .keisakuAccent, rotated: isExpanded)
            }
            .foregroundStyle(Color.keisakuAccent)
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func stylePillButton(title: String, smoothValue: Bool) -> some View {
        let effectiveSmooth = forceSmooth || store.isSmooth
        let isSelected = effectiveSmooth == smoothValue
        let isLockedOut = forceSmooth && !smoothValue
        return Button {
            guard !isLockedOut else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                store.setSmooth(smoothValue)
            }
        } label: {
            Text(title)
                .keisakuFont(12.5)
                .foregroundStyle(isSelected ? Color.keisakuText : Color.keisakuSub)
                .padding(.horizontal, 11)
                .padding(.vertical, 4.5)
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
        .zIndex(isSelected ? 1 : 0)
        .opacity(isLockedOut ? 0.35 : 1.0)
        .disabled(isLockedOut)
    }
}

// MARK: - Interactive Haptic Pattern Chart (Outline Sharp arches & Outline Smooth curve/points)

struct ObjectPatternChart: View {
    @ObservedObject var store: ObjectPatternStore
    let isDisabled: Bool
    let isPlaying: Bool
    let loopStart: Date?
    let loopDuration: TimeInterval
    var isLooping: Bool = true
    var forceSmooth: Bool = false

    @State private var activeDragIndex: Int?
    @State private var dragStartIntensity: Int?
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private let chartPadding: CGFloat = KeisakuStyle.chartPadding
    private let canvasHeight: CGFloat = KeisakuStyle.chartHeight

    var body: some View {
        let renderSmooth = forceSmooth || (store.allowSmooth && store.isSmooth)

        GeometryReader { outerGeo in
            let containerW = outerGeo.size.width
            let containerH = outerGeo.size.height
            let usableW = max(1, containerW - chartPadding * 2)

            ZStack(alignment: .topLeading) {
                // 1. Subtle 10%-step horizontal dashed grid lines (no axis numbers)
                gridLayer(width: usableW, height: canvasHeight)
                    .offset(x: chartPadding, y: chartPadding)

                // 2. Smooth mode (outline curve + chart-bg-filled outlined points, unified global fade)
                //    OR Sharp mode (open-bottom rounded-top outline arches, unified global fade)
                if renderSmooth {
                    smoothCurveAndPointsLayer(
                        containerW: containerW,
                        containerH: containerH,
                        padX: chartPadding,
                        usableW: usableW
                    )
                } else {
                    sharpBlocksLayer(
                        containerW: containerW,
                        containerH: containerH,
                        usableW: usableW
                    )
                }

                // 3. Playhead aligned to the full chart container height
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
                                .fill(Color.keisakuSub)
                                .frame(width: KeisakuStyle.strokeWidth, height: containerH)
                                .offset(x: xPos - KeisakuStyle.strokeWidth / 2, y: 0)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        guard !isDisabled, !store.cues.isEmpty else { return }
                        let count = store.cues.count
                        let colIndex: Int
                        let startIntensity: Int
                        if let existing = activeDragIndex, let existingStart = dragStartIntensity {
                            colIndex = existing
                            startIntensity = existingStart
                        } else {
                            let startX = value.startLocation.x - chartPadding
                            let raw = Int(floor((startX / usableW) * CGFloat(count)))
                            colIndex = max(0, min(count - 1, raw))
                            startIntensity = store.cues[colIndex]
                            activeDragIndex = colIndex
                            dragStartIntensity = startIntensity
                            selectionFeedback.prepare()
                        }

                        // Slide-only relative vertical adjustment so taps never jump blocks or points.
                        let deltaPct = (-value.translation.height / canvasHeight) * 100.0
                        let clamped = max(0.0, min(100.0, Double(startIntensity) + deltaPct))
                        let snapped = Int((clamped / 10.0).rounded(.toNearestOrAwayFromZero)) * 10
                        if store.cues[colIndex] != snapped {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            store.setCueIntensity(at: colIndex, to: snapped)
                        }
                    }
                    .onEnded { _ in
                        activeDragIndex = nil
                        dragStartIntensity = nil
                    }
            )
        }
        .frame(height: canvasHeight + chartPadding * 2)
        .background(Color.keisakuChartBg)
        .clipShape(RoundedRectangle(cornerRadius: KeisakuStyle.chartRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.chartRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    /// Global top-to-bottom color gradient: accent (#FFA600) at top grid line (and above)
    /// smoothly transitioning to the chart background color (#0F0F11) at the lower edge of the chart container.
    private func globalStrokeGradient(topColor: Color = .keisakuAccent, containerH: CGFloat) -> LinearGradient {
        let topStop = containerH > 0 ? min(1.0, max(0.0, chartPadding / containerH)) : 0.0
        return LinearGradient(
            stops: [
                .init(color: topColor, location: 0.0),
                .init(color: topColor, location: topStop),
                .init(color: .keisakuChartBg, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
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
                    with: .color(Color.keisakuDivider),
                    style: StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, dash: [3, 3])
                )
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func smoothCurveAndPointsLayer(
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
            func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
            }
            func periodicPt(_ index: Int) -> CGPoint {
                let wrapped = ((index % count) + count) % count
                let cycle = Int(floor(Double(index) / Double(count)))
                return CGPoint(
                    x: pts[wrapped].x + CGFloat(cycle) * usableW,
                    y: pts[wrapped].y
                )
            }

            let minY = topOffset
            let maxY = topOffset + canvasHeight
            var p = Path()

            // Segment indices from -1 (wrapped last -> first) through count - 1 (last -> wrapped first).
            // Splitting the first and last periodic segments at t = 0.5 trims the curve cleanly
            // to the exact left/right edges of the chart grid lines with true rounded end caps.
            for seg in -1..<count {
                let p0 = periodicPt(seg - 1)
                let p1 = periodicPt(seg)
                let p2 = periodicPt(seg + 1)
                let p3 = periodicPt(seg + 2)

                let cp1 = CGPoint(
                    x: p1.x + (p2.x - p0.x) / 6.0,
                    y: max(minY, min(maxY, p1.y + (p2.y - p0.y) / 6.0))
                )
                let cp2 = CGPoint(
                    x: p2.x - (p3.x - p1.x) / 6.0,
                    y: max(minY, min(maxY, p2.y - (p3.y - p1.y) / 6.0))
                )

                if seg == -1 {
                    let m01 = mid(p1, cp1)
                    let m12 = mid(cp1, cp2)
                    let m23 = mid(cp2, p2)
                    let m012 = mid(m01, m12)
                    let m123 = mid(m12, m23)
                    let startEdge = mid(m012, m123)
                    p.move(to: startEdge)
                    p.addCurve(to: p2, control1: m123, control2: m23)
                } else if seg == count - 1 {
                    let m01 = mid(p1, cp1)
                    let m12 = mid(cp1, cp2)
                    let m23 = mid(cp2, p2)
                    let m012 = mid(m01, m12)
                    let m123 = mid(m12, m23)
                    let endEdge = mid(m012, m123)
                    p.addCurve(to: endEdge, control1: m01, control2: m012)
                } else {
                    p.addCurve(to: p2, control1: cp1, control2: cp2)
                }
            }
            return p
        }()

        // 100% opaque global accent -> chartBg color gradient on curve & point rings,
        // with opaque chart-bg circle interiors blocking the curve and grid lines cleanly.
        return ZStack {
            Rectangle()
                .fill(globalStrokeGradient(containerH: containerH))
                .frame(width: containerW, height: containerH)
                .mask(
                    curvePath
                        .stroke(
                            Color.black,
                            style: StrokeStyle(
                                lineWidth: KeisakuStyle.strokeWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .frame(width: containerW, height: containerH)
                )

            ForEach(Array(pts.enumerated()), id: \.offset) { _, point in
                Circle()
                    .fill(Color.keisakuChartBg)
                    .frame(width: 11, height: 11)
                    .position(point)
            }

            Rectangle()
                .fill(globalStrokeGradient(containerH: containerH))
                .frame(width: containerW, height: containerH)
                .mask(
                    ZStack {
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, point in
                            Circle()
                                .strokeBorder(Color.black, lineWidth: KeisakuStyle.strokeWidth)
                                .frame(width: 11, height: 11)
                                .position(point)
                        }
                    }
                    .frame(width: containerW, height: containerH)
                )
        }
        .frame(width: containerW, height: containerH)
        .allowsHitTesting(false)
    }

    private func sharpBlocksLayer(
        containerW: CGFloat,
        containerH: CGFloat,
        usableW: CGFloat
    ) -> some View {
        let count = max(1, store.cues.count)
        let slotW = usableW / CGFloat(count)
        let blockW: CGFloat
        if count == 1 {
            blockW = min(usableW - 8, max(8, slotW * 0.56))
        } else {
            // Keep at least the 0.1s visual separation between blocks even when gap is 0.0s.
            let visualGap = max(0.1, store.gap)
            let step = max(0.2, store.duration + visualGap)
            let durRatio = CGFloat(store.duration / step)
            blockW = min(usableW - 8, max(8, slotW * durRatio))
        }

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(globalStrokeGradient(topColor: .keisakuAccent, containerH: containerH))
                .frame(width: containerW, height: containerH)
                .mask(
                    sharpArchMask(usableW: usableW, slotW: slotW, blockW: blockW, zeroOnly: false)
                        .frame(width: containerW, height: containerH, alignment: .topLeading)
                )

            if store.cues.contains(0) {
                Rectangle()
                    .fill(globalStrokeGradient(topColor: .keisakuStrokeMuted, containerH: containerH))
                    .frame(width: containerW, height: containerH)
                    .mask(
                        sharpArchMask(usableW: usableW, slotW: slotW, blockW: blockW, zeroOnly: true)
                            .frame(width: containerW, height: containerH, alignment: .topLeading)
                    )
            }
        }
        .frame(width: containerW, height: containerH, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func sharpArchMask(
        usableW: CGFloat,
        slotW: CGFloat,
        blockW: CGFloat,
        zeroOnly: Bool
    ) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(store.cues.enumerated()), id: \.offset) { _, pct in
                let matches = zeroOnly ? (pct == 0) : (pct > 0)
                let barH = canvasHeight * (CGFloat(pct) / 100.0)

                ZStack(alignment: .bottom) {
                    if matches {
                        OpenTopRoundedArch(lineWidth: KeisakuStyle.strokeWidth)
                            .stroke(
                                Color.black,
                                style: StrokeStyle(
                                    lineWidth: KeisakuStyle.strokeWidth,
                                    lineCap: .butt,
                                    lineJoin: .round
                                )
                            )
                            .frame(width: blockW, height: max(4, barH))
                    }
                }
                .frame(width: slotW, height: canvasHeight, alignment: .bottom)
            }
        }
        .frame(width: usableW, height: canvasHeight)
        .offset(x: chartPadding, y: chartPadding)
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
                                MiniPatternChart(cues: pattern.cues, width: 36, height: 18)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pattern.name)
                                        .keisakuFont(14.5)
                                        .foregroundStyle(Color.keisakuText)
                                    Text(patternSubtitle(for: pattern))
                                        .keisakuFont(11.5)
                                        .foregroundStyle(Color.keisakuSub)
                                }

                                Spacer()

                                if store.activePatternID == pattern.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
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
                        .keisakuFont(11, weight: .regular)
                } footer: {
                    Text("Tap Reorder to drag patterns into your preferred order. Swipe left to delete custom patterns.")
                        .keisakuFont(11.5)
                }

                Section {
                    HStack(spacing: 10) {
                        TextField("Pattern name", text: $draftName)
                            .keisakuFont(14)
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
                            .keisakuFont(14, weight: .medium)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.keisakuAccent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Save Current Pattern")
                        .keisakuFont(11, weight: .regular)
                } footer: {
                    Text("Saving with an existing name overwrites that pattern in place.")
                        .keisakuFont(11.5)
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
                    .keisakuFont(14.5, weight: .regular)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        isPresented = false
                    }
                    .keisakuFont(14.5, weight: .regular)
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
