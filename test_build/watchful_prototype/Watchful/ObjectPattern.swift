import Combine
import Foundation

/// A saved Zazen haptic pattern (used by both Interval and Object Haptic Editors).
struct ObjectPattern: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    /// Per-cue intensity percentages (0...100).
    var cues: [Int]
    /// Duration of each cue in seconds (0.1...2.0).
    var duration: Double
    /// Gap between cues in seconds (0.0...3.0).
    var gap: Double
    /// `false` = Sharp (silent gaps between cues), `true` = Smooth (continuous glide, Object only).
    var isSmooth: Bool
    var isBuiltIn: Bool

    /// Full repeating loop duration for Object Mode (each cue has half-gap on each side).
    var totalLoopDuration: TimeInterval {
        max(0.2, Double(cues.count) * (duration + max(0.0, gap)))
    }

    /// One-shot burst duration for Interval Mode (gaps only appear between cues).
    var totalBurstDuration: TimeInterval {
        guard !cues.isEmpty else { return 0.1 }
        return max(0.1, Double(cues.count) * duration + Double(max(0, cues.count - 1)) * max(0.0, gap))
    }

    static let defaults: [ObjectPattern] = [
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            name: "Wave",
            cues: [40, 70, 100, 70, 40],
            duration: 0.4,
            gap: 0.3,
            isSmooth: true,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
            name: "Pulse",
            cues: [100, 50],
            duration: 0.2,
            gap: 0.4,
            isSmooth: false,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
            name: "Rise",
            cues: [30, 50, 80, 100],
            duration: 0.4,
            gap: 0.3,
            isSmooth: true,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!,
            name: "Echo",
            cues: [100, 70, 40, 20],
            duration: 0.3,
            gap: 0.4,
            isSmooth: false,
            isBuiltIn: true
        )
    ]

    static let intervalDefaults: [ObjectPattern] = [
        ObjectPattern(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
            name: "Single",
            cues: [100],
            duration: 1.0,
            gap: 0.3,
            isSmooth: false,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
            name: "Double",
            cues: [80, 100],
            duration: 0.3,
            gap: 0.3,
            isSmooth: false,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000003")!,
            name: "Triple",
            cues: [60, 80, 100],
            duration: 0.2,
            gap: 0.2,
            isSmooth: false,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000004")!,
            name: "Echo",
            cues: [100, 70, 40],
            duration: 0.3,
            gap: 0.3,
            isSmooth: false,
            isBuiltIn: true
        )
    ]
}

/// Persists ordered haptic patterns (built-in + custom) and active Haptic Editor state.
/// Instantiated separately for Interval (Sharp-only, 1–10 cues) and Object (Sharp/Smooth, 2–10 cues).
@MainActor
final class ObjectPatternStore: ObservableObject {
    let allowSmooth: Bool
    let minCueCount: Int
    let sheetTitle: String
    let countSliderLabel: String
    let unitSingular: String
    let unitPlural: String

    @Published var patterns: [ObjectPattern]
    @Published var activePatternID: UUID?
    @Published var cues: [Int]
    @Published var duration: Double
    @Published var gap: Double
    @Published var isSmooth: Bool

    private let defaults = UserDefaults.standard
    private let patternsKey: String
    private let activeIDKey: String
    private let cuesKey: String
    private let durationKey: String
    private let gapKey: String
    private let isSmoothKey: String

    static func makeObjectStore() -> ObjectPatternStore {
        ObjectPatternStore(
            storagePrefix: "zazen.object",
            allowSmooth: true,
            minCueCount: 2,
            sheetTitle: "Object Patterns",
            countSliderLabel: "Points",
            unitSingular: "point",
            unitPlural: "points",
            builtInDefaults: ObjectPattern.defaults
        )
    }

    static func makeIntervalStore() -> ObjectPatternStore {
        ObjectPatternStore(
            storagePrefix: "zazen.interval",
            allowSmooth: false,
            minCueCount: 1,
            sheetTitle: "Strike Patterns",
            countSliderLabel: "Strikes",
            unitSingular: "strike",
            unitPlural: "strikes",
            builtInDefaults: ObjectPattern.intervalDefaults
        )
    }

    init(
        storagePrefix: String = "zazen.object",
        allowSmooth: Bool = true,
        minCueCount: Int = 2,
        sheetTitle: String = "Object Patterns",
        countSliderLabel: String = "Points",
        unitSingular: String = "point",
        unitPlural: String = "points",
        builtInDefaults: [ObjectPattern] = ObjectPattern.defaults
    ) {
        self.allowSmooth = allowSmooth
        self.minCueCount = max(1, min(10, minCueCount))
        self.sheetTitle = sheetTitle
        self.countSliderLabel = countSliderLabel
        self.unitSingular = unitSingular
        self.unitPlural = unitPlural

        self.patternsKey = "\(storagePrefix).patterns.v1"
        self.activeIDKey = "\(storagePrefix).activeID"
        self.cuesKey = "\(storagePrefix).cues"
        self.durationKey = "\(storagePrefix).duration"
        self.gapKey = "\(storagePrefix).gap"
        self.isSmoothKey = "\(storagePrefix).isSmooth"

        let d = UserDefaults.standard
        let snap10: (Int) -> Int = { val in
            let clamped = max(0, min(100, val))
            return min(100, ((clamped + 5) / 10) * 10)
        }

        let loadedPatterns: [ObjectPattern]
        if let data = d.data(forKey: patternsKey),
           let decoded = try? JSONDecoder().decode([ObjectPattern].self, from: data),
           !decoded.isEmpty {
            loadedPatterns = decoded.map { p in
                var copy = p
                copy.cues = p.cues.map(snap10)
                return copy
            }
        } else {
            loadedPatterns = builtInDefaults
        }
        self.patterns = loadedPatterns

        let first = loadedPatterns[0]
        if let savedCues = d.array(forKey: cuesKey) as? [Int], savedCues.count >= self.minCueCount {
            self.cues = Array(savedCues.prefix(10)).map(snap10)
            self.duration = d.object(forKey: durationKey) != nil ? max(0.1, min(2.0, d.double(forKey: durationKey))) : first.duration
            self.gap = d.object(forKey: gapKey) != nil ? max(0.0, min(3.0, d.double(forKey: gapKey))) : first.gap
            let savedSmooth = d.object(forKey: isSmoothKey) != nil ? d.bool(forKey: isSmoothKey) : first.isSmooth
            self.isSmooth = allowSmooth ? savedSmooth : false
            if let idStr = d.string(forKey: activeIDKey), let uuid = UUID(uuidString: idStr) {
                self.activePatternID = loadedPatterns.contains(where: { $0.id == uuid }) ? uuid : nil
            } else {
                self.activePatternID = nil
            }
        } else {
            self.activePatternID = first.id
            self.cues = first.cues
            self.duration = first.duration
            self.gap = first.gap
            self.isSmooth = allowSmooth ? first.isSmooth : false
        }
    }

    var activePatternName: String {
        if let activePatternID, let match = patterns.first(where: { $0.id == activePatternID }) {
            return match.name
        }
        return "Custom"
    }

    var totalLoopDuration: TimeInterval {
        max(0.2, Double(cues.count) * (duration + max(0.0, gap)))
    }

    var totalBurstDuration: TimeInterval {
        guard !cues.isEmpty else { return 0.1 }
        return max(0.1, Double(cues.count) * duration + Double(max(0, cues.count - 1)) * max(0.0, gap))
    }

    func select(_ pattern: ObjectPattern) {
        activePatternID = pattern.id
        cues = pattern.cues
        duration = pattern.duration
        gap = pattern.gap
        isSmooth = allowSmooth ? pattern.isSmooth : false
        persistEditor()
    }

    func setCueCount(_ count: Int) {
        let clamped = max(minCueCount, min(10, count))
        while cues.count < clamped {
            cues.append(cues.last ?? 80)
        }
        while cues.count > clamped {
            cues.removeLast()
        }
        markCustom()
    }

    func setCueIntensity(at index: Int, to value: Int) {
        guard cues.indices.contains(index) else { return }
        let clamped = max(0, min(100, value))
        let snapped = min(100, ((clamped + 5) / 10) * 10)
        if cues[index] != snapped {
            cues[index] = snapped
            markCustom()
        }
    }

    func setDuration(_ value: Double) {
        duration = (max(0.1, min(2.0, value)) * 10).rounded() / 10
        markCustom()
    }

    func setGap(_ value: Double) {
        gap = (max(0.0, min(3.0, value)) * 10).rounded() / 10
        markCustom()
    }

    func setSmooth(_ smooth: Bool) {
        isSmooth = allowSmooth ? smooth : false
        markCustom()
    }

    /// Saves the current editor state under `rawName`.
    /// If a pattern with the same name already exists (case-insensitive), it overwrites it in place.
    @discardableResult
    func saveCurrent(named rawName: String) -> ObjectPattern {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Pattern \(patterns.count + 1)" : trimmed
        let effectiveSmooth = allowSmooth ? isSmooth : false

        if let existingIndex = patterns.firstIndex(where: { $0.name.caseInsensitiveCompare(finalName) == .orderedSame }) {
            patterns[existingIndex].name = finalName
            patterns[existingIndex].cues = cues
            patterns[existingIndex].duration = duration
            patterns[existingIndex].gap = gap
            patterns[existingIndex].isSmooth = effectiveSmooth
            activePatternID = patterns[existingIndex].id
            persistPatterns()
            persistEditor()
            return patterns[existingIndex]
        } else {
            let newPattern = ObjectPattern(
                id: UUID(),
                name: finalName,
                cues: cues,
                duration: duration,
                gap: gap,
                isSmooth: effectiveSmooth,
                isBuiltIn: false
            )
            patterns.append(newPattern)
            activePatternID = newPattern.id
            persistPatterns()
            persistEditor()
            return newPattern
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        patterns.move(fromOffsets: source, toOffset: destination)
        persistPatterns()
    }

    func delete(at offsets: IndexSet) {
        let idsToRemove = offsets.map { patterns[$0].id }
        for index in offsets.sorted(by: >) {
            guard !patterns[index].isBuiltIn else { continue }
            patterns.remove(at: index)
        }
        if let activeID = activePatternID, idsToRemove.contains(activeID),
           !patterns.contains(where: { $0.id == activeID }) {
            activePatternID = nil
        }
        persistPatterns()
        persistEditor()
    }

    private func markCustom() {
        activePatternID = nil
        persistEditor()
    }

    private func persistPatterns() {
        if let data = try? JSONEncoder().encode(patterns) {
            defaults.set(data, forKey: patternsKey)
        }
    }

    private func persistEditor() {
        defaults.set(cues, forKey: cuesKey)
        defaults.set(duration, forKey: durationKey)
        defaults.set(gap, forKey: gapKey)
        defaults.set(allowSmooth ? isSmooth : false, forKey: isSmoothKey)
        if let activePatternID {
            defaults.set(activePatternID.uuidString, forKey: activeIDKey)
        } else {
            defaults.removeObject(forKey: activeIDKey)
        }
    }
}
