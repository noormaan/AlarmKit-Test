import SwiftUI
import UIKit
import Combine

/// Full-screen Bento Menu overlay shown when swiping up from Zazen or Zen.
/// Scales its top Strikes/Object squares and 3-row bento grid proportionally
/// so the bottom of the Ask card aligns with Zazen's combined Strikes + Gap + Object height.
struct MenuBentoView: View {
    @Binding var intervalEnabled: Bool
    @Binding var objectEnabled: Bool
    let isSessionRunning: Bool
    let minutes: Int
    let seconds: Int
    @ObservedObject var intervalStore: ObjectPatternStore
    @ObservedObject var objectStore: ObjectPatternStore
    let referenceCombinedHeight: CGFloat
    let topSafeAreaInset: CGFloat
    let bottomScrollMargin: CGFloat
    let onOpenIntervalPatterns: () -> Void
    let onOpenObjectPatterns: () -> Void
    let onOpenReading: () -> Void
    let onDismissMenu: () -> Void
    var onReturnToLauncher: (() -> Void)? = nil

    @State private var questionText: String = ""
    @State private var selectedMaster: String = "Osho"
    @State private var showMasterPicker: Bool = false
    @State private var askCardHeight: CGFloat = 98
    @FocusState private var isAskFocused: Bool

    private let bentoGap: CGFloat = 13
    private let bentoPad: CGFloat = 16
    private let topRatio: CGFloat = 1.12
    private let gridRows: CGFloat = 3

    private let masters: [String] = [
        "Osho",
        "J. Krishnamurti",
        "Dogen",
        "Ramana Maharshi",
        "Bodhidharma",
        "Thich Nhat Hanh"
    ]

    private var computedHeights: (topH: CGFloat, rowH: CGFloat) {
        let targetH = max(500, referenceCombinedHeight)
        let totalGaps = (gridRows + 1) * bentoGap
        let avail = max(240, targetH - askCardHeight - totalGaps)
        let rowH = max(56, floor(avail / (topRatio + gridRows)))
        let topH = max(108, round(avail - rowH * gridRows))
        return (topH, rowH)
    }

    var body: some View {
        let dims = computedHeights

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: bentoGap) {
                // Top 2-Column Bento Squares: Strikes & Object
                HStack(spacing: bentoGap) {
                    strikesBentoTile(height: dims.topH)
                    objectBentoTile(height: dims.topH)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { value in
                            if value.translation.height > 38,
                               abs(value.translation.height) > abs(value.translation.width) * 1.3 {
                                isAskFocused = false
                                onDismissMenu()
                            }
                        }
                )

                // Row 1 (2×1): Learning
                Button {
                    isAskFocused = false
                    onOpenReading()
                } label: {
                    learningBentoTile
                        .frame(maxWidth: .infinity)
                        .frame(height: dims.rowH)
                }
                .buttonStyle(.plain)

                // Rows 2–3: Masters (1×2) | Raking/Astrology/Japa Roller (1×1) + Profile (1×1)
                HStack(spacing: bentoGap) {
                    bentoPlaceholderTile(title: "Masters")
                        .frame(maxWidth: .infinity)
                        .frame(height: dims.rowH * 2 + bentoGap)

                    VStack(spacing: bentoGap) {
                        MenuPracticeRollerTile(padding: bentoPad)
                            .frame(maxWidth: .infinity)
                            .frame(height: dims.rowH)

                        bentoPlaceholderTile(title: "Profile")
                            .frame(maxWidth: .infinity)
                            .frame(height: dims.rowH)
                    }
                    .frame(maxWidth: .infinity)
                }

                // Bottom Full-Width Ask Card (1pt orange outline)
                askMasterCard
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        if newHeight > 40 {
                            askCardHeight = newHeight
                        }
                    }

                if let onReturnToLauncher {
                    Button {
                        isAskFocused = false
                        onReturnToLauncher()
                    } label: {
                        HStack(spacing: 6) {
                            KeisakuChevron(color: .keisakuSub)
                                .rotationEffect(.degrees(90))
                            Text("Test App Launcher")
                                .keisakuFont(11.5, tracking: .text)
                                .foregroundStyle(Color.keisakuSub)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.keisakuCard, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, KeisakuStyle.sideMargin)
        }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.top, KeisakuStyle.topMargin, for: .scrollContent)
        .contentMargins(.bottom, bottomScrollMargin, for: .scrollContent)
        .overlay(alignment: .top) {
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
                .frame(height: topSafeAreaInset + KeisakuStyle.topMargin)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        .sheet(isPresented: $showMasterPicker) {
            masterPickerSheet
        }
    }

    // MARK: - Top Bento Square 1: Strikes

    private func strikesBentoTile(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Strikes")
                    .keisakuFont(17)
                    .foregroundStyle(intervalEnabled ? Color.keisakuText : Color.keisakuTitleOff)
                    .lineLimit(1)
                Spacer(minLength: 4)
                KeisakuToggle(isOn: $intervalEnabled, isDisabled: isSessionRunning, isCompact: true)
            }

            KeisakuDivider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(String(format: "%02d", minutes))
                        .keisakuFont(21, tracking: .number)
                        .foregroundStyle(Color.keisakuAccent)
                        .monospacedDigit()
                    Text("m")
                        .keisakuFont(12.5)
                        .foregroundStyle(Color.keisakuSub)
                        .padding(.leading, 1)
                    Text(String(format: "%02d", seconds))
                        .keisakuFont(21, tracking: .number)
                        .foregroundStyle(Color.keisakuText)
                        .monospacedDigit()
                        .padding(.leading, 4)
                    Text("s")
                        .keisakuFont(12.5)
                        .foregroundStyle(Color.keisakuSub)
                        .padding(.leading, 1)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)

                Button(action: onOpenIntervalPatterns) {
                    HStack(spacing: 7) {
                        MiniPatternChart(cues: intervalStore.cues, width: 22, height: 12)
                        Text(intervalStore.activePatternName)
                            .keisakuFont(13)
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSessionRunning || !intervalEnabled)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .saturation(intervalEnabled ? 1.0 : 0.0)
            .brightness(intervalEnabled ? 0.0 : -0.12)
        }
        .padding(bentoPad)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            intervalEnabled ? Color.keisakuCard : Color.keisakuCardOff,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .animation(.easeInOut(duration: 0.2), value: intervalEnabled)
    }

    // MARK: - Top Bento Square 2: Object

    private func objectBentoTile(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Object")
                    .keisakuFont(17)
                    .foregroundStyle(Color.keisakuText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                KeisakuToggle(isOn: $objectEnabled, isDisabled: isSessionRunning, isCompact: true)
            }

            KeisakuDivider()

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    guard !isSessionRunning else { return }
                    let feedback = UISelectionFeedbackGenerator()
                    feedback.selectionChanged()
                    objectStore.setSmooth(!objectStore.isSmooth)
                } label: {
                    Text(objectStore.isSmooth ? "Smooth" : "Sharp")
                        .keisakuFont(20)
                        .foregroundStyle(Color.keisakuAccent)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(isSessionRunning)

                Button(action: onOpenObjectPatterns) {
                    HStack(spacing: 7) {
                        MiniPatternChart(cues: objectStore.cues, width: 22, height: 12)
                        Text(objectStore.activePatternName)
                            .keisakuFont(13)
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSessionRunning)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(bentoPad)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    // MARK: - Learning Bento Tile (2×1 with Right-to-Left Yellow Bookshelf Outline)

    private var learningBentoTile: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { geo in
                let maxH = max(36, geo.size.height - bentoPad * 2)
                let maxW = max(120, geo.size.width - bentoPad * 2)
                let aspect: CGFloat = 300.0 / 112.0
                let iconH = min(maxH, maxW / aspect)
                let iconW = iconH * aspect

                LearningBookshelfOutline()
                    .frame(width: iconW, height: iconH)
                    .opacity(0.5)
                    .position(
                        x: geo.size.width - bentoPad - iconW / 2,
                        y: geo.size.height - bentoPad - iconH / 2
                    )
            }
            .allowsHitTesting(false)

            Text("Learning")
                .keisakuFont(15)
                .foregroundStyle(Color.keisakuText)
                .lineLimit(1)
                .padding(bentoPad)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    // MARK: - Bento Container Tile (Bottom-Left Label)

    private func bentoPlaceholderTile(title: String) -> some View {
        VStack(alignment: .leading) {
            Spacer(minLength: 0)
            Text(title)
                .keisakuFont(15)
                .foregroundStyle(Color.keisakuText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(bentoPad)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    // MARK: - Bottom Ask Master Card

    private var askMasterCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(
                "",
                text: $questionText,
                prompt: Text("Ask a Question about Anything.")
                    .foregroundColor(Color.keisakuText.opacity(0.92))
            )
            .keisakuFont(15.5)
            .foregroundStyle(Color.keisakuText)
            .tint(Color.keisakuAccent)
            .focused($isAskFocused)
            .submitLabel(.send)
            .onSubmit {
                isAskFocused = false
            }

            KeisakuDivider()

            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Button {
                        showMasterPicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Text(selectedMaster)
                                .keisakuFont(11)
                                .foregroundStyle(Color.keisakuSub)
                                .lineLimit(1)
                            KeisakuChevron(color: .keisakuSub)
                                .scaleEffect(0.82)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Text("Master")
                        .keisakuFont(10.5)
                        .foregroundStyle(Color.keisakuSub)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                Text("AI Agents trained on Master's Public Data.")
                    .keisakuFont(9.5, tracking: .number)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, bentoPad)
        .padding(.bottom, 13)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    // MARK: - Select Master Sheet

    private var masterPickerSheet: some View {
        KeisakuSheetContainer(
            title: "Select Master",
            onDone: { showMasterPicker = false }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                KeisakuSheetSectionLabel("Public Archive Agents")

                KeisakuSheetCard {
                    ForEach(Array(masters.enumerated()), id: \.element) { idx, name in
                        if idx > 0 {
                            KeisakuDivider()
                                .padding(.vertical, 10)
                        }
                        let isSelected = selectedMaster == name
                        Button {
                            selectedMaster = name
                            showMasterPicker = false
                        } label: {
                            HStack(spacing: 12) {
                                Text(name)
                                    .keisakuFont(15)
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
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Scrolling 3-Section Bento Tile (Astrology · Raking · Japa)

private enum MenuPracticeSection: Int, CaseIterable, Identifiable {
    case astrology = 0
    case raking = 1
    case japa = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .astrology: return "Astrology"
        case .raking:    return "Raking"
        case .japa:      return "Beads"
        }
    }
}

private struct MenuPracticeRollerTile: View {
    let padding: CGFloat

    // Default to Raking (index 1) so Astrology sits above in smaller grey font and Japa sits below
    @State private var activeIndex: Int = MenuPracticeSection.raking.rawValue
    @State private var dragShift: CGFloat = 0
    @State private var isDragging: Bool = false
    @State private var lastDragY: CGFloat = 0
    @State private var pauseAutoUntil: Date = .distantPast

    private let items = MenuPracticeSection.allCases
    private let autoScrollTimer = Timer.publish(every: 3.4, on: .main, in: .common).autoconnect()
    private let stepHeight: CGFloat = 20

    private func wrappedIndex(_ raw: Int) -> Int {
        let count = items.count
        return ((raw % count) + count) % count
    }

    private func smoothstep(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }

    private var activeSection: MenuPracticeSection {
        items[wrappedIndex(activeIndex)]
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            // Vertical 3-slot circular roller (Astrology / Raking / Japa)
            GeometryReader { geo in
                let centerY = geo.size.height / 2
                ZStack(alignment: .leading) {
                    ForEach(-2...2, id: \.self) { offset in
                        let idx = wrappedIndex(activeIndex + offset)
                        let section = items[idx]
                        let signedDist = CGFloat(offset) - dragShift
                        let d = abs(signedDist)
                        let t = smoothstep(min(1, d))

                        let fontSize: CGFloat = 15.0 - 4.0 * t
                        let opacity: Double = d <= 1.0
                            ? Double(1.0 - 0.52 * t)
                            : Double(max(0, 0.48 * (1.0 - (d - 1.0) / 0.65)))
                        let color: Color = d < 0.45 ? Color.keisakuText : Color.keisakuSub

                        Text(section.title)
                            .keisakuFont(fontSize)
                            .foregroundStyle(color)
                            .lineLimit(1)
                            .opacity(opacity)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .position(x: geo.size.width / 2, y: centerY + signedDist * stepHeight)
                    }
                }
                .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Dynamic 1pt-stroke icon that morphs/crossfades as the active section changes
            ZStack {
                MenuPracticeSectionIcon(section: activeSection)
                    .id(activeSection.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.84)))
            }
            .frame(width: 28, height: 28)
            .animation(.easeInOut(duration: 0.32), value: activeSection.id)
        }
        .padding(.horizontal, padding)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        lastDragY = value.translation.height
                    }
                    let dy = value.translation.height - lastDragY
                    lastDragY = value.translation.height
                    pauseAutoUntil = Date().addingTimeInterval(5.0)

                    var nextShift = dragShift - dy / stepHeight
                    var nextIdx = activeIndex
                    var changed = false

                    while nextShift >= 0.5 {
                        nextIdx = wrappedIndex(nextIdx + 1)
                        nextShift -= 1.0
                        changed = true
                    }
                    while nextShift <= -0.5 {
                        nextIdx = wrappedIndex(nextIdx - 1)
                        nextShift += 1.0
                        changed = true
                    }

                    activeIndex = nextIdx
                    dragShift = nextShift

                    if changed {
                        let fb = UISelectionFeedbackGenerator()
                        fb.selectionChanged()
                    }
                }
                .onEnded { _ in
                    isDragging = false
                    pauseAutoUntil = Date().addingTimeInterval(5.0)
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        dragShift = 0
                    }
                }
        )
        .onReceive(autoScrollTimer) { now in
            guard !isDragging, now >= pauseAutoUntil else { return }
            withAnimation(.spring(response: 0.58, dampingFraction: 0.86)) {
                activeIndex = wrappedIndex(activeIndex + 1)
            }
        }
    }
}

private struct MenuPracticeSectionIcon: View {
    let section: MenuPracticeSection

    var body: some View {
        Group {
            switch section {
            case .raking:
                // Minimal Zen sand garden wavy rake lines
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    let stroke = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)
                    for row in 0..<3 {
                        let y = h * (0.28 + CGFloat(row) * 0.22)
                        var p = Path()
                        p.move(to: CGPoint(x: w * 0.12, y: y))
                        p.addCurve(
                            to: CGPoint(x: w * 0.50, y: y),
                            control1: CGPoint(x: w * 0.24, y: y - 3.2),
                            control2: CGPoint(x: w * 0.38, y: y + 3.2)
                        )
                        p.addCurve(
                            to: CGPoint(x: w * 0.88, y: y),
                            control1: CGPoint(x: w * 0.62, y: y - 3.2),
                            control2: CGPoint(x: w * 0.76, y: y + 3.2)
                        )
                        ctx.stroke(p, with: .color(row == 1 ? Color.keisakuAccent : Color.keisakuSub), style: stroke)
                    }
                }
            case .astrology:
                // Minimal celestial orbit ring + 4-point star + tiny planet
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    let cx = w * 0.5
                    let cy = h * 0.5
                    let stroke = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)

                    var orbit = Path()
                    orbit.addEllipse(in: CGRect(x: w * 0.14, y: h * 0.28, width: w * 0.72, height: h * 0.44))
                    var tf = CGAffineTransform(translationX: cx, y: cy)
                    tf = tf.rotated(by: -.pi / 6)
                    tf = tf.translatedBy(x: -cx, y: -cy)
                    ctx.stroke(orbit.applying(tf), with: .color(Color.keisakuSub), style: stroke)

                    var star = Path()
                    star.move(to: CGPoint(x: cx, y: cy - 5.2))
                    star.addLine(to: CGPoint(x: cx, y: cy + 5.2))
                    star.move(to: CGPoint(x: cx - 5.2, y: cy))
                    star.addLine(to: CGPoint(x: cx + 5.2, y: cy))
                    ctx.stroke(star, with: .color(Color.keisakuAccent), style: stroke)

                    var planet = Path()
                    planet.addEllipse(in: CGRect(x: w * 0.73, y: h * 0.26, width: 3.6, height: 3.6))
                    ctx.stroke(planet, with: .color(Color.keisakuAccent), style: stroke)
                }
            case .japa:
                // Minimal mala beads circle + guru bead + tassel
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    let cx = w * 0.5
                    let cy = h * 0.44
                    let r = min(w, h) * 0.30
                    let stroke = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)

                    let beadCount = 8
                    for i in 0..<beadCount {
                        let angle = (CGFloat(i) / CGFloat(beadCount)) * (.pi * 2) - .pi / 2
                        let bx = cx + cos(angle) * r
                        let by = cy + sin(angle) * r
                        let isGuru = (i == beadCount / 2)
                        let br: CGFloat = isGuru ? 2.4 : 1.7
                        var bead = Path()
                        bead.addEllipse(in: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2))
                        ctx.stroke(bead, with: .color(isGuru ? Color.keisakuAccent : Color.keisakuSub), style: stroke)
                    }

                    // Tassel drop below guru bead
                    var tassel = Path()
                    tassel.move(to: CGPoint(x: cx, y: cy + r + 2.4))
                    tassel.addLine(to: CGPoint(x: cx, y: h * 0.90))
                    ctx.stroke(tassel, with: .color(Color.keisakuAccent), style: stroke)
                }
            }
        }
    }
}

// MARK: - Learning Outline Icon (300×112 Note + Globe + Books Geometry)

private struct LearningBookshelfOutline: View {
    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 300.0
            let sy = size.height / 112.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * sx, y: y * sy)
            }
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * sx, y: y * sy, width: w * sx, height: h * sy)
            }

            var path = Path()

            // 1. Pinned sticky note (far left, tilted slightly clockwise)
            // Break top edge around the circular pin at (19.5, 17.5), r = 3.2
            path.move(to: pt(16.2, 17.4))
            path.addLine(to: pt(5.5, 15.5))
            path.addLine(to: pt(0.5, 44.5))
            path.addLine(to: pt(28.5, 49.5))
            path.addLine(to: pt(34.0, 20.5))
            path.addLine(to: pt(22.8, 18.5))
            path.addEllipse(in: rect(16.3, 14.3, 6.4, 6.4))

            // 2. Desk Globe (center-left)
            // Sphere (center 87.5, 43.0, r = 28.5)
            path.addEllipse(in: rect(59.0, 14.5, 57.0, 57.0))

            // Outer meridian cradle arc (center 87.5, 43.0, r = 35.5, from 223° CCW down around left/bottom to 47°)
            var arc = Path()
            arc.addArc(
                center: CGPoint(x: 87.5, y: 43.0),
                radius: 35.5,
                startAngle: .degrees(223),
                endAngle: .degrees(47),
                clockwise: true
            )
            path.addPath(arc.applying(CGAffineTransform(scaleX: sx, y: sy)))

            // Globe neck ball (center 87.5, 85.0, r = 6.5)
            path.addEllipse(in: rect(81.0, 78.5, 13.0, 13.0))

            // Mid dome collar above base (arch from 77.5,99 to 97.5,99)
            path.move(to: pt(77.5, 99.0))
            path.addQuadCurve(to: pt(97.5, 99.0), control: pt(87.5, 89.5))

            // Flat-bottomed base with rounded top corners (x: 66..109, y: 99..111)
            path.move(to: pt(66.0, 111.0))
            path.addLine(to: pt(66.0, 105.0))
            path.addQuadCurve(to: pt(72.0, 99.0), control: pt(66.0, 99.0))
            path.addLine(to: pt(103.0, 99.0))
            path.addQuadCurve(to: pt(109.0, 105.0), control: pt(109.0, 99.0))
            path.addLine(to: pt(109.0, 111.0))
            path.closeSubpath()

            // 3. Books (right side: 2 tilted + 6 upright)
            // Left tilted book
            path.move(to: pt(151.5, 33.3))
            path.addLine(to: pt(162.5, 37.8))
            path.addLine(to: pt(130.0, 111.0))
            path.addLine(to: pt(119.0, 106.5))
            path.closeSubpath()

            // Right tilted book
            path.move(to: pt(169.0, 7.5))
            path.addLine(to: pt(187.0, 11.5))
            path.addLine(to: pt(164.5, 111.0))
            path.addLine(to: pt(146.5, 107.0))
            path.closeSubpath()

            // Right upright stack (6 standing books)
            path.addRect(rect(180.5, 33.0, 13.5, 78.0))
            path.addRect(rect(194.0, 0.5, 31.0, 110.5))
            path.addRect(rect(225.0, 18.0, 18.0, 93.0))
            path.addRect(rect(243.0, 4.0, 9.0, 107.0))
            path.addRect(rect(252.0, 13.0, 29.0, 98.0))
            path.addRect(rect(281.0, 0.5, 18.5, 110.5))

            let gradient = Gradient(colors: [
                Color.keisakuAccent.opacity(0.5),
                Color.keisakuAccent
            ])
            let shading = GraphicsContext.Shading.linearGradient(
                gradient,
                startPoint: CGPoint(x: 0, y: size.height * 0.5),
                endPoint: CGPoint(x: size.width, y: size.height * 0.5)
            )
            let style = StrokeStyle(
                lineWidth: KeisakuStyle.strokeWidth,
                lineCap: .round,
                lineJoin: .round
            )
            ctx.stroke(path, with: shading, style: style)
        }
    }
}
