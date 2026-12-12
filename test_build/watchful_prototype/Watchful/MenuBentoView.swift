import SwiftUI
import UIKit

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

                // Row 1 (2×1): Reading
                Button {
                    isAskFocused = false
                    onOpenReading()
                } label: {
                    bentoPlaceholderTile(title: "Reading")
                        .frame(maxWidth: .infinity)
                        .frame(height: dims.rowH)
                }
                .buttonStyle(.plain)

                // Rows 2–3: Masters (1×2) | Astrology (1×1) + Raking (1×1)
                HStack(spacing: bentoGap) {
                    bentoPlaceholderTile(title: "Masters")
                        .frame(maxWidth: .infinity)
                        .frame(height: dims.rowH * 2 + bentoGap)

                    VStack(spacing: bentoGap) {
                        bentoPlaceholderTile(title: "Astrology")
                            .frame(maxWidth: .infinity)
                            .frame(height: dims.rowH)

                        bentoPlaceholderTile(title: "Raking")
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
        NavigationStack {
            List {
                Section {
                    ForEach(masters, id: \.self) { name in
                        Button {
                            selectedMaster = name
                            showMasterPicker = false
                        } label: {
                            HStack(spacing: 12) {
                                Text(name)
                                    .keisakuFont(14.5)
                                    .foregroundStyle(Color.keisakuText)
                                Spacer()
                                if selectedMaster == name {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Color.keisakuAccent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Public Archive Agents")
                        .keisakuFont(11, weight: .regular)
                }
            }
            .navigationTitle("Select Master")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showMasterPicker = false
                    }
                    .keisakuFont(14.5, weight: .regular)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
