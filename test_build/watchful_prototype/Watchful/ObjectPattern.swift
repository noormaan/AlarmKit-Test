import Combine
import Foundation

/// A saved Zazen Object meditation pattern.
struct ObjectPattern: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    /// Per-cue intensity percentages (0...100), count 2...10.
    var cues: [Int]
    /// Duration of each cue in seconds (0.1...2.0).
    var duration: Double
    /// Gap between cues in seconds (0.1...3.0).
    var gap: Double
    /// `false` = Sharp (silent gaps between cues), `true` = Smooth (continuous glide).
    var isSmooth: Bool
    var isBuiltIn: Bool

    var totalLoopDuration: TimeInterval {
        max(0.2, Double(cues.count) * (duration + gap))
    }

    static let defaults: [ObjectPattern] = [
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            name: "Wave",
            cues: [35, 70, 100, 70, 35],
            duration: 0.4,
            gap: 0.3,
            isSmooth: true,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
            name: "Pulse",
            cues: [95, 50],
            duration: 0.2,
            gap: 0.4,
            isSmooth: false,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
            name: "Rise",
            cues: [25, 50, 75, 100],
            duration: 0.4,
            gap: 0.3,
            isSmooth: true,
            isBuiltIn: true
        ),
        ObjectPattern(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!,
            name: "Echo",
            cues: [100, 65, 35, 15],
            duration: 0.3,
            gap: 0.4,
            isSmooth: false,
            isBuiltIn: true
        )
    ]
}

/// Persists ordered Object patterns (built-in + custom) and the currently active editor state.
@MainActor
final class ObjectPatternStore: ObservableObject {
    @Published var patterns: [ObjectPattern]
    @Published var activePatternID: UUID?
    @Published var cues: [Int]
    @Published var duration: Double
    @Published var gap: Double
    @Published var isSmooth: Bool

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let patterns = "zazen.object.patterns.v1"
        static let activeID = "zazen.object.activeID"
        static let cues = "zazen.object.cues"
        static let duration = "zazen.object.duration"
        static let gap = "zazen.object.gap"
        static let isSmooth = "zazen.object.isSmooth"
    }

    init() {
        let d = UserDefaults.standard
        let loadedPatterns: [ObjectPattern]
        if let data = d.data(forKey: Keys.patterns),
           let decoded = try? JSONDecoder().decode([ObjectPattern].self, from: data),
           !decoded.isEmpty {
            loadedPatterns = decoded
        } else {
            loadedPatterns = ObjectPattern.defaults
        }
        self.patterns = loadedPatterns

        let first = loadedPatterns[0]
        if let savedCues = d.array(forKey: Keys.cues) as? [Int], savedCues.count >= 2 {
            self.cues = Array(savedCues.prefix(10)).map { max(0, min(100, $0)) }
            self.duration = d.object(forKey: Keys.duration) != nil ? max(0.1, min(2.0, d.double(forKey: Keys.duration))) : first.duration
            self.gap = d.object(forKey: Keys.gap) != nil ? max(0.1, min(3.0, d.double(forKey: Keys.gap))) : first.gap
            self.isSmooth = d.object(forKey: Keys.isSmooth) != nil ? d.bool(forKey: Keys.isSmooth) : first.isSmooth
            if let idStr = d.string(forKey: Keys.activeID), let uuid = UUID(uuidString: idStr) {
                self.activePatternID = loadedPatterns.contains(where: { $0.id == uuid }) ? uuid : nil
            } else {
                self.activePatternID = nil
            }
        } else {
            self.activePatternID = first.id
            self.cues = first.cues
            self.duration = first.duration
            self.gap = first.gap
            self.isSmooth = first.isSmooth
        }
    }

    var activePatternName: String {
        if let activePatternID, let match = patterns.first(where: { $0.id == activePatternID }) {
            return match.name
        }
        return "Custom"
    }

    var totalLoopDuration: TimeInterval {
        max(0.2, Double(cues.count) * (duration + gap))
    }

    func select(_ pattern: ObjectPattern) {
        activePatternID = pattern.id
        cues = pattern.cues
        duration = pattern.duration
        gap = pattern.gap
        isSmooth = pattern.isSmooth
        persistEditor()
    }

    func setCueCount(_ count: Int) {
        let clamped = max(2, min(10, count))
        while cues.count < clamped {
            cues.append(cues.last ?? 75)
        }
        while cues.count > clamped {
            cues.removeLast()
        }
        markCustom()
    }

    func setCueIntensity(at index: Int, to value: Int) {
        guard cues.indices.contains(index) else { return }
        let clamped = max(0, min(100, value))
        if cues[index] != clamped {
            cues[index] = clamped
            markCustom()
        }
    }

    func setDuration(_ value: Double) {
        duration = (max(0.1, min(2.0, value)) * 10).rounded() / 10
        markCustom()
    }

    func setGap(_ value: Double) {
        gap = (max(0.1, min(3.0, value)) * 10).rounded() / 10
        markCustom()
    }

    func setSmooth(_ smooth: Bool) {
        isSmooth = smooth
        markCustom()
    }

    /// Saves the current editor state under `rawName`.
    /// If a pattern with the same name already exists (case-insensitive), it overwrites it in place.
    @discardableResult
    func saveCurrent(named rawName: String) -> ObjectPattern {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Pattern \(patterns.count + 1)" : trimmed

        if let existingIndex = patterns.firstIndex(where: { $0.name.caseInsensitiveCompare(finalName) == .orderedSame }) {
            patterns[existingIndex].name = finalName
            patterns[existingIndex].cues = cues
            patterns[existingIndex].duration = duration
            patterns[existingIndex].gap = gap
            patterns[existingIndex].isSmooth = isSmooth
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
                isSmooth: isSmooth,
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
        // Keep built-in patterns protected unless you want all deletable; allow deleting custom patterns.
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
            defaults.set(data, forKey: Keys.patterns)
        }
    }

    private func persistEditor() {
        defaults.set(cues, forKey: Keys.cues)
        defaults.set(duration, forKey: Keys.duration)
        defaults.set(gap, forKey: Keys.gap)
        defaults.set(isSmooth, forKey: Keys.isSmooth)
        if let activePatternID {
            defaults.set(activePatternID.uuidString, forKey: Keys.activeID)
        } else {
            defaults.removeObject(forKey: Keys.activeID)
        }
    }
}
