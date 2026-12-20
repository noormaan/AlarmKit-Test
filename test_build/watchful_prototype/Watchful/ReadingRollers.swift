import SwiftUI

// MARK: - Math & Color Interpolation Helpers (Strikes-Style Roller Physics)

private func rollerMod(_ n: Int, _ m: Int) -> Int {
    guard m > 0 else { return 0 }
    return ((n % m) + m) % m
}

private func rollerSmoothstep(_ x: CGFloat) -> CGFloat {
    let c = max(0, min(1, x))
    return c * c * (3 - 2 * c)
}

private func rollerLerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

private func rollerColorLerp(
    _ c1: (CGFloat, CGFloat, CGFloat),
    _ c2: (CGFloat, CGFloat, CGFloat),
    _ t: CGFloat
) -> Color {
    Color(
        red: rollerLerp(c1.0, c2.0, t) / 255.0,
        green: rollerLerp(c1.1, c2.1, t) / 255.0,
        blue: rollerLerp(c1.2, c2.2, t) / 255.0
    )
}

private let accentRGB: (CGFloat, CGFloat, CGFloat) = (255, 166, 0)
private let nearRGB: (CGFloat, CGFloat, CGFloat) = (110, 110, 116)
private let farRGB: (CGFloat, CGFloat, CGFloat) = (66, 66, 72)

// MARK: - Minimalist 1pt Outline Icons

struct ReadingHomeIcon: View {
    var size: CGFloat = 14

    var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let sx = w / 24.0
            let sy = h / 24.0

            var roof = Path()
            roof.move(to: CGPoint(x: 3.5 * sx, y: 10.8 * sy))
            roof.addLine(to: CGPoint(x: 12.0 * sx, y: 3.8 * sy))
            roof.addLine(to: CGPoint(x: 20.5 * sx, y: 10.8 * sy))

            var walls = Path()
            walls.move(to: CGPoint(x: 5.8 * sx, y: 9.2 * sy))
            walls.addLine(to: CGPoint(x: 5.8 * sx, y: 20.0 * sy))
            walls.addLine(to: CGPoint(x: 18.2 * sx, y: 20.0 * sy))
            walls.addLine(to: CGPoint(x: 18.2 * sx, y: 9.2 * sy))

            let style = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)
            ctx.stroke(roof, with: .foreground, style: style)
            ctx.stroke(walls, with: .foreground, style: style)
        }
        .frame(width: size, height: size)
    }
}

struct ReadingShuffleIcon: View {
    var size: CGFloat = 20

    var body: some View {
        Canvas { ctx, canvasSize in
            let sx = canvasSize.width / 24.0
            let sy = canvasSize.height / 24.0
            let style = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)

            var p = Path()
            // Top-right arrow head
            p.move(to: CGPoint(x: 16 * sx, y: 3 * sy))
            p.addLine(to: CGPoint(x: 21 * sx, y: 3 * sy))
            p.addLine(to: CGPoint(x: 21 * sx, y: 8 * sy))
            // Diagonal bottom-left to top-right
            p.move(to: CGPoint(x: 4 * sx, y: 20 * sy))
            p.addLine(to: CGPoint(x: 21 * sx, y: 3 * sy))
            // Bottom-right arrow head
            p.move(to: CGPoint(x: 21 * sx, y: 16 * sy))
            p.addLine(to: CGPoint(x: 21 * sx, y: 21 * sy))
            p.addLine(to: CGPoint(x: 16 * sx, y: 21 * sy))
            // Lower-right diagonal
            p.move(to: CGPoint(x: 15 * sx, y: 15 * sy))
            p.addLine(to: CGPoint(x: 21 * sx, y: 21 * sy))
            // Upper-left diagonal
            p.move(to: CGPoint(x: 4 * sx, y: 4 * sy))
            p.addLine(to: CGPoint(x: 9 * sx, y: 9 * sy))

            ctx.stroke(p, with: .foreground, style: style)
        }
        .frame(width: size, height: size)
    }
}

struct ReadingPathIcon: View {
    let kind: ReadingPathIconKind
    var size: CGFloat = 22

    var body: some View {
        Canvas { ctx, canvasSize in
            let sx = canvasSize.width / 24.0
            let sy = canvasSize.height / 24.0
            let style = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)

            switch kind {
            case .zazen:
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: 12 * sx, y: 12 * sy),
                    radius: 8.5 * sx,
                    startAngle: .degrees(20),
                    endAngle: .degrees(325),
                    clockwise: false
                )
                ctx.stroke(arc, with: .foreground, style: style)

            case .advaita:
                var outer = Path(ellipseIn: CGRect(x: 4 * sx, y: 4 * sy, width: 16 * sx, height: 16 * sy))
                outer.addEllipse(in: CGRect(x: 9.8 * sx, y: 9.8 * sy, width: 4.4 * sx, height: 4.4 * sy))
                ctx.stroke(outer, with: .foreground, style: style)

            case .tao:
                var w1 = Path()
                w1.move(to: CGPoint(x: 4 * sx, y: 15 * sy))
                w1.addCurve(to: CGPoint(x: 12 * sx, y: 15 * sy), control1: CGPoint(x: 6.5 * sx, y: 9 * sy), control2: CGPoint(x: 9.5 * sx, y: 9 * sy))
                w1.addCurve(to: CGPoint(x: 20 * sx, y: 15 * sy), control1: CGPoint(x: 14.5 * sx, y: 21 * sy), control2: CGPoint(x: 17.5 * sx, y: 21 * sy))
                ctx.stroke(w1, with: .foreground, style: style)

                var w2 = Path()
                w2.move(to: CGPoint(x: 4 * sx, y: 9 * sy))
                w2.addCurve(to: CGPoint(x: 12 * sx, y: 9 * sy), control1: CGPoint(x: 6.5 * sx, y: 3 * sy), control2: CGPoint(x: 9.5 * sx, y: 3 * sy))
                w2.addCurve(to: CGPoint(x: 20 * sx, y: 9 * sy), control1: CGPoint(x: 14.5 * sx, y: 15 * sy), control2: CGPoint(x: 17.5 * sx, y: 15 * sy))
                ctx.opacity = 0.55
                ctx.stroke(w2, with: .foreground, style: style)

            case .vipassana:
                var eye = Path()
                eye.move(to: CGPoint(x: 2.5 * sx, y: 12 * sy))
                eye.addQuadCurve(to: CGPoint(x: 21.5 * sx, y: 12 * sy), control: CGPoint(x: 12 * sx, y: 3.5 * sy))
                eye.addQuadCurve(to: CGPoint(x: 2.5 * sx, y: 12 * sy), control: CGPoint(x: 12 * sx, y: 20.5 * sy))
                eye.addEllipse(in: CGRect(x: 9.5 * sx, y: 9.5 * sy, width: 5 * sx, height: 5 * sy))
                ctx.stroke(eye, with: .foreground, style: style)

            case .sufi:
                var crescent = Path()
                crescent.addArc(center: CGPoint(x: 12 * sx, y: 12 * sy), radius: 7.8 * sx, startAngle: .degrees(35), endAngle: .degrees(290), clockwise: false)
                crescent.addQuadCurve(to: CGPoint(x: 18.4 * sx, y: 16.5 * sy), control: CGPoint(x: 10.5 * sx, y: 13.5 * sy))
                ctx.stroke(crescent, with: .foreground, style: style)
                let dot = Path(ellipseIn: CGRect(x: 15.3 * sx, y: 6.3 * sy, width: 2.4 * sx, height: 2.4 * sy))
                ctx.stroke(dot, with: .foreground, style: style)

            case .dzogchen:
                var tri = Path()
                tri.move(to: CGPoint(x: 12 * sx, y: 4 * sy))
                tri.addLine(to: CGPoint(x: 20 * sx, y: 18 * sy))
                tri.addLine(to: CGPoint(x: 4 * sx, y: 18 * sy))
                tri.closeSubpath()
                tri.addEllipse(in: CGRect(x: 9.8 * sx, y: 11.3 * sy, width: 4.4 * sx, height: 4.4 * sy))
                ctx.stroke(tri, with: .foreground, style: style)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 1. Horizontal Paths Roller (Strikes-Style)

struct ReadingPathsRoller: View {
    let paths: [ReadingPath]
    @Binding var selectedIndex: Int
    let onTapSelected: (ReadingPath) -> Void

    @State private var shift: CGFloat = 0
    @State private var dragStartShift: CGFloat = 0
    @State private var isDragging: Bool = false

    private let visibleSlots: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let rowW = max(120, geo.size.width)
            let slotW = rowW / visibleSlots
            let centerX = rowW / 2
            let centerY = geo.size.height / 2

            ZStack {
                ForEach(-3...3, id: \.self) { offset in
                    let idx = rollerMod(selectedIndex + offset, paths.count)
                    let item = paths[idx]
                    let signedDist = CGFloat(offset) - shift
                    let d = abs(signedDist)

                    let scale: CGFloat = {
                        if d <= 1 { return rollerLerp(1.0, 0.76, rollerSmoothstep(d)) }
                        if d <= 2 { return rollerLerp(0.76, 0.62, rollerSmoothstep(d - 1)) }
                        return 0.60
                    }()

                    let color: Color = {
                        if d <= 1 { return rollerColorLerp(accentRGB, nearRGB, rollerSmoothstep(d)) }
                        if d <= 2 { return rollerColorLerp(nearRGB, farRGB, rollerSmoothstep(d - 1)) }
                        return rollerColorLerp(farRGB, farRGB, 1)
                    }()

                    let opacity: Double = {
                        if d <= 1 { return Double(rollerLerp(1.0, 0.78, rollerSmoothstep(d))) }
                        if d <= 2 { return Double(rollerLerp(0.78, 0.42, rollerSmoothstep(d - 1))) }
                        return Double(max(0, rollerLerp(0.42, 0, (d - 2) / 0.85)))
                    }()

                    VStack(spacing: 4) {
                        ReadingPathIcon(kind: item.iconKind, size: 32)
                        Text(item.name)
                            .keisakuFont(12.5, tracking: .text)
                            .lineLimit(1)
                    }
                    .foregroundStyle(color)
                    .scaleEffect(scale)
                    .opacity(opacity)
                    .position(x: centerX + signedDist * slotW, y: centerY)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStartShift = shift
                            KeisakuHorizontalSwipeLock.lock()
                        }
                        var nextShift = dragStartShift - value.translation.width / slotW
                        while nextShift >= 0.5 {
                            selectedIndex = rollerMod(selectedIndex + 1, paths.count)
                            nextShift -= 1
                            dragStartShift -= 1
                        }
                        while nextShift <= -0.5 {
                            selectedIndex = rollerMod(selectedIndex - 1, paths.count)
                            nextShift += 1
                            dragStartShift += 1
                        }
                        shift = nextShift
                    }
                    .onEnded { value in
                        isDragging = false
                        KeisakuHorizontalSwipeLock.unlockDeferred()
                        let dist = hypot(value.translation.width, value.translation.height)
                        if dist < 8 {
                            withAnimation(.easeOut(duration: 0.18)) { shift = 0 }
                            onTapSelected(paths[rollerMod(selectedIndex, paths.count)])
                            return
                        }
                        let predicted = -value.predictedEndTranslation.width / slotW
                        let deltaSteps = max(-2, min(2, Int(round(predicted - (-value.translation.width / slotW)))))
                        if deltaSteps != 0 {
                            selectedIndex = rollerMod(selectedIndex + deltaSteps, paths.count)
                        }
                        withAnimation(.interpolatingSpring(stiffness: 260, damping: 28)) {
                            shift = 0
                        }
                    }
            )
        }
        .clipped()
    }
}

// MARK: - 2. Vertical Masters Roller (Strikes-Style)

struct ReadingMastersRoller: View {
    let masters: [ReadingMaster]
    @Binding var selectedIndex: Int
    let onTapSelected: (ReadingMaster) -> Void

    @State private var shift: CGFloat = 0
    @State private var dragStartShift: CGFloat = 0
    @State private var isDragging: Bool = false

    private let visibleSlots: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let trackH = max(140, geo.size.height)
            let slotH = trackH / visibleSlots
            let centerX = geo.size.width / 2
            let centerY = trackH / 2

            ZStack {
                ForEach(-3...3, id: \.self) { offset in
                    let idx = rollerMod(selectedIndex + offset, masters.count)
                    let master = masters[idx]
                    let signedDist = CGFloat(offset) - shift
                    let d = abs(signedDist)

                    let scale: CGFloat = {
                        if d <= 1 { return rollerLerp(1.0, 0.84, rollerSmoothstep(d)) }
                        if d <= 2 { return rollerLerp(0.84, 0.72, rollerSmoothstep(d - 1)) }
                        return 0.68
                    }()

                    let color: Color = {
                        if d <= 1 { return rollerColorLerp(accentRGB, nearRGB, rollerSmoothstep(d)) }
                        if d <= 2 { return rollerColorLerp(nearRGB, farRGB, rollerSmoothstep(d - 1)) }
                        return rollerColorLerp(farRGB, farRGB, 1)
                    }()

                    let opacity: Double = {
                        if d <= 1 { return Double(rollerLerp(1.0, 0.78, rollerSmoothstep(d))) }
                        if d <= 2 { return Double(rollerLerp(0.78, 0.40, rollerSmoothstep(d - 1))) }
                        return Double(max(0, rollerLerp(0.40, 0, (d - 2) / 0.85)))
                    }()

                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .strokeBorder(color, lineWidth: KeisakuStyle.strokeWidth)
                            Text(master.initials)
                                .keisakuFont(11, tracking: .number)
                                .foregroundStyle(color)
                        }
                        .frame(width: 32, height: 32)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(master.name)
                                .keisakuFont(13, tracking: .text)
                                .foregroundStyle(color)
                                .lineLimit(1)
                            Text(master.subtitle)
                                .keisakuFont(9.5, tracking: .number)
                                .foregroundStyle(color.opacity(0.65))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: max(60, geo.size.width - 4))
                    .scaleEffect(scale)
                    .opacity(opacity)
                    .position(x: centerX, y: centerY + signedDist * slotH)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStartShift = shift
                        }
                        var nextShift = dragStartShift - value.translation.height / slotH
                        while nextShift >= 0.5 {
                            selectedIndex = rollerMod(selectedIndex + 1, masters.count)
                            nextShift -= 1
                            dragStartShift -= 1
                        }
                        while nextShift <= -0.5 {
                            selectedIndex = rollerMod(selectedIndex - 1, masters.count)
                            nextShift += 1
                            dragStartShift += 1
                        }
                        shift = nextShift
                    }
                    .onEnded { value in
                        isDragging = false
                        let dist = hypot(value.translation.width, value.translation.height)
                        if dist < 8 {
                            withAnimation(.easeOut(duration: 0.18)) { shift = 0 }
                            onTapSelected(masters[rollerMod(selectedIndex, masters.count)])
                            return
                        }
                        let predicted = -value.predictedEndTranslation.height / slotH
                        let deltaSteps = max(-2, min(2, Int(round(predicted - (-value.translation.height / slotH)))))
                        if deltaSteps != 0 {
                            selectedIndex = rollerMod(selectedIndex + deltaSteps, masters.count)
                        }
                        withAnimation(.interpolatingSpring(stiffness: 260, damping: 28)) {
                            shift = 0
                        }
                    }
            )
        }
        .clipped()
    }
}

// MARK: - 3. Collapsing Spine + 2:3 Front Cover Bookshelf Roller

struct ReadingBookshelfRoller: View {
    let books: [ReadingBook]
    @Binding var selectedIndex: Int
    var isLarge: Bool = false
    var onTapCenteredBook: ((Int) -> Void)? = nil

    @State private var shift: CGFloat = 0
    @State private var dragStartShift: CGFloat = 0
    @State private var isDragging: Bool = false

    private var spineW: CGFloat { isLarge ? 22 : 16 }
    private var coverW: CGFloat { isLarge ? 108 : 76 }   // exact 2:3 with bookH
    private var bookH: CGFloat { isLarge ? 162 : 114 }
    private var gap: CGFloat { isLarge ? 6 : 4 }
    private var step: CGFloat { spineW + gap + coverW / 2 }
    private var visibleRange: Int { isLarge ? 5 : 4 }

    var body: some View {
        GeometryReader { geo in
            let centerX = geo.size.width / 2
            let centerY = geo.size.height / 2
            let offsets = Array(-visibleRange...visibleRange)

            let layout = computeShelfLayout(offsets: offsets, centerX: centerX)

            ZStack {
                ForEach(layout, id: \.offset) { entry in
                    let idx = rollerMod(selectedIndex + entry.offset, books.count)
                    let book = books[idx]

                    bookUnitView(
                        book: book,
                        coverWidth: entry.coverWidth,
                        openFactor: entry.openFactor,
                        color: entry.color,
                        opacity: entry.opacity
                    )
                    .position(x: entry.centerX, y: centerY)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard !books.isEmpty else { return }
                        if !isDragging {
                            isDragging = true
                            dragStartShift = shift
                            KeisakuHorizontalSwipeLock.lock()
                        }
                        var nextShift = dragStartShift - value.translation.width / step
                        while nextShift >= 0.5 {
                            selectedIndex = rollerMod(selectedIndex + 1, books.count)
                            nextShift -= 1
                            dragStartShift -= 1
                        }
                        while nextShift <= -0.5 {
                            selectedIndex = rollerMod(selectedIndex - 1, books.count)
                            nextShift += 1
                            dragStartShift += 1
                        }
                        shift = nextShift
                    }
                    .onEnded { value in
                        isDragging = false
                        KeisakuHorizontalSwipeLock.unlockDeferred()
                        guard !books.isEmpty else { return }
                        let dist = hypot(value.translation.width, value.translation.height)
                        if dist < 8 {
                            withAnimation(.easeOut(duration: 0.18)) { shift = 0 }
                            onTapCenteredBook?(rollerMod(selectedIndex, books.count))
                            return
                        }
                        let predicted = -value.predictedEndTranslation.width / step
                        let deltaSteps = max(-2, min(2, Int(round(predicted - (-value.translation.width / step)))))
                        if deltaSteps != 0 {
                            selectedIndex = rollerMod(selectedIndex + deltaSteps, books.count)
                        }
                        withAnimation(.interpolatingSpring(stiffness: 250, damping: 27)) {
                            shift = 0
                        }
                    }
            )
        }
        .frame(height: bookH + 8)
        .clipped()
    }

    private struct ShelfEntry {
        let offset: Int
        let centerX: CGFloat
        let coverWidth: CGFloat
        let openFactor: CGFloat
        let color: Color
        let opacity: Double
    }

    private func computeShelfLayout(offsets: [Int], centerX: CGFloat) -> [ShelfEntry] {
        guard !offsets.isEmpty else { return [] }
        let widths: [(offset: Int, d: CGFloat, openFactor: CGFloat, coverW: CGFloat, totalW: CGFloat)] = offsets.map { off in
            let signedDist = CGFloat(off) - shift
            let d = abs(signedDist)
            let openFactor = 1.0 - rollerSmoothstep(min(1.0, d))
            let cw = coverW * openFactor
            return (off, d, openFactor, cw, spineW + cw)
        }

        var centers = Array(repeating: CGFloat(0), count: offsets.count)
        let zeroIdx = visibleRange
        centers[zeroIdx] = centerX - shift * step
        if zeroIdx + 1 < offsets.count {
            for i in (zeroIdx + 1)..<offsets.count {
                centers[i] = centers[i - 1] + widths[i - 1].totalW / 2 + gap + widths[i].totalW / 2
            }
        }
        if zeroIdx > 0 {
            for i in stride(from: zeroIdx - 1, through: 0, by: -1) {
                centers[i] = centers[i + 1] - widths[i + 1].totalW / 2 - gap - widths[i].totalW / 2
            }
        }

        // Exact composited gray of container outline (rgba(255,255,255,0.06) on #131315)
        // Note: rollerColorLerp expects 0...255 RGB tuples (it divides by 255 internally).
        let shelfNearRGB: (CGFloat, CGFloat, CGFloat) = (92, 92, 98)
        let shelfEdgeRGB: (CGFloat, CGFloat, CGFloat) = (33, 33, 35)
        let edgeDist: CGFloat = isLarge ? 3.5 : 2.0

        return widths.enumerated().map { idx, w in
            let d = w.d
            let color: Color
            if d <= 1 {
                let t = rollerSmoothstep(d)
                color = rollerColorLerp(accentRGB, shelfNearRGB, t)
            } else if d <= edgeDist {
                let t = rollerSmoothstep((d - 1) / (edgeDist - 1))
                color = rollerColorLerp(shelfNearRGB, shelfEdgeRGB, t)
            } else {
                color = rollerColorLerp(shelfEdgeRGB, shelfEdgeRGB, 1)
            }
            return ShelfEntry(
                offset: w.offset,
                centerX: centers[idx],
                coverWidth: w.coverW,
                openFactor: w.openFactor,
                color: color,
                opacity: 1.0
            )
        }
    }

    @ViewBuilder
    private func bookUnitView(
        book: ReadingBook,
        coverWidth: CGFloat,
        openFactor: CGFloat,
        color: Color,
        opacity: Double
    ) -> some View {
        let isClosed = coverWidth < 1.5
        let spineRadius: CGFloat = isLarge ? 5 : 4
        let coverRadius: CGFloat = isLarge ? 8 : 6

        HStack(spacing: 0) {
            // Thin Left Book Spine (vertical bottom-to-top title, transparent fill)
            ZStack {
                UnevenRoundedRectangle(
                    topLeadingRadius: spineRadius,
                    bottomLeadingRadius: spineRadius,
                    bottomTrailingRadius: isClosed ? spineRadius : 0,
                    topTrailingRadius: isClosed ? spineRadius : 0,
                    style: .continuous
                )
                .strokeBorder(color, lineWidth: KeisakuStyle.strokeWidth)

                Text(book.title)
                    .keisakuFont(isLarge ? 9 : 8, tracking: .number)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: bookH - 14, alignment: .center)
                    .rotationEffect(.degrees(-90))
                    .frame(width: spineW - 2, height: bookH - 12)
                    .clipped()
            }
            .frame(width: spineW, height: bookH)

            // Collapsing 2:3 Front Cover snapped to right of spine (transparent fill)
            if !isClosed {
                ZStack(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(book.title)
                            .keisakuFont(isLarge ? 13 : 10.5, tracking: .number)
                            .foregroundStyle(Color.keisakuText)
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                        Spacer(minLength: 4)
                        Text(book.author)
                            .keisakuFont(isLarge ? 10.5 : 9, tracking: .number)
                            .foregroundStyle(Color.keisakuSub)
                            .lineLimit(1)
                    }
                    .padding(.vertical, isLarge ? 12 : 9)
                    .padding(.horizontal, isLarge ? 10 : 7)
                    .frame(width: coverW, height: bookH, alignment: .topLeading)
                    .opacity(Double(max(0, (openFactor - 0.15) / 0.85)))
                }
                .frame(width: coverWidth, height: bookH, alignment: .leading)
                .clipped()
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: coverRadius,
                        topTrailingRadius: coverRadius,
                        style: .continuous
                    )
                    .strokeBorder(color, lineWidth: KeisakuStyle.strokeWidth)
                )
            }
        }
        .opacity(opacity)
    }
}
