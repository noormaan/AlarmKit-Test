import SwiftUI

/// Shared wheel styling so the three selectors read as one control group.
private struct Wheel: View {
    let title: String
    let range: Range<Int>
    @Binding var value: Int
    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker(title, selection: $value) {
                ForEach(range, id: \.self) { n in
                    Text(String(format: "%02d", n))
                        .font(.title3.monospacedDigit())
                        .tag(n)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .frame(height: 100)
            // No .clipped(): it can swallow drag gestures on the wheel.
        }
    }
}

/// Hour / minute / second selectors plus the derived interval readout.
struct DurationSelector: View {
    @Binding var hours: Int
    @Binding var minutes: Int
    @Binding var seconds: Int

    var totalInterval: TimeInterval {
        TimeInterval(hours * 3600 + minutes * 60 + seconds)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("INTERVAL")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 0) {
                Wheel(title: "HH", range: 0..<24, value: $hours)
                Wheel(title: "MM", range: 0..<60, value: $minutes)
                Wheel(title: "SS", range: 0..<60, value: $seconds)
            }
            .frame(height: 120)

            Text(summary)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(totalInterval > 0 ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var summary: String {
        guard totalInterval > 0 else { return "Set an interval above zero" }
        let h = hours, m = minutes, s = seconds
        var parts: [String] = []
        if h > 0 { parts.append("\(h)h") }
        if m > 0 { parts.append("\(m)m") }
        if s > 0 { parts.append("\(s)s") }
        return "Cue every " + parts.joined(separator: " ")
    }
}
