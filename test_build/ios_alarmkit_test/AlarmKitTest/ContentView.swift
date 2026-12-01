import SwiftUI
import AlarmKit
import ActivityKit

struct ContentView: View {
    @State private var statusText: String = "Ready. Tap any test button below."
    @State private var authText: String = "Unknown"
    @State private var scheduledIDs: [UUID] = []

    private let manager = AlarmManager.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Alarm Permission: \(authText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(statusText)
                        .font(.body)
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(spacing: 12) {
                    Button {
                        Task { await scheduleFixedAlarm(soundChoice: .defaultSound, seconds: 10) }
                    } label: {
                        Text("Alarm in 10s — Default Sound")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        Task { await scheduleFixedAlarm(soundChoice: .bell, seconds: 10) }
                    } label: {
                        Text("Alarm in 10s — Watchful Bell")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)

                    Button {
                        Task { await scheduleFixedAlarm(soundChoice: .silent, seconds: 10) }
                    } label: {
                        Text("Alarm in 10s — Silent (Haptic Only)")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)

                    Button {
                        Task { await scheduleTimer(seconds: 10) }
                    } label: {
                        Text("Timer in 10s — Default Sound")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        cancelAll()
                    } label: {
                        Text("Cancel Scheduled Alarms")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("How to test:")
                        .font(.headline)
                    Text("1. Tap a button above (allow Alarm permission if asked).")
                    Text("2. Lock your iPhone immediately.")
                    Text("3. Wait 10 seconds and feel the buzz.")
                    Text("4. Try once with Ring on, and once with Silent Mode on.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)

                Spacer()
            }
            .padding()
            .navigationTitle("AlarmKit Buzz Test")
            .onAppear {
                refreshAuthStatus()
            }
        }
    }

    private func refreshAuthStatus() {
        switch manager.authorizationState {
        case .notDetermined:
            authText = "Not requested yet"
        case .authorized:
            authText = "Authorized"
        case .denied:
            authText = "Denied (enable in Settings)"
        @unknown default:
            authText = "Other"
        }
    }

    private func ensureAuthorized() async -> Bool {
        refreshAuthStatus()
        switch manager.authorizationState {
        case .authorized:
            return true
        case .notDetermined:
            do {
                let state = try await manager.requestAuthorization()
                refreshAuthStatus()
                if state == .authorized {
                    return true
                }
                statusText = "Alarm permission was not granted."
                return false
            } catch {
                statusText = "Permission error: \(error.localizedDescription)"
                return false
            }
        case .denied:
            statusText = "Alarm permission denied. Enable it in iPhone Settings."
            return false
        @unknown default:
            statusText = "Unknown authorization state."
            return false
        }
    }

    private func makeAttributes(label: String) -> AlarmAttributes<WatchfulAlarmMetadata> {
        let stopButton = AlarmButton(
            text: "Stop",
            textColor: .white,
            systemImageName: "stop.circle"
        )
        let alert = AlarmPresentation.Alert(
            title: "Watchful",
            stopButton: stopButton
        )
        let presentation = AlarmPresentation(alert: alert)
        return AlarmAttributes(
            presentation: presentation,
            metadata: WatchfulAlarmMetadata(label: label),
            tintColor: .white
        )
    }

    private enum SoundChoice {
        case defaultSound
        case bell
        case silent

        var alertSound: AlertConfiguration.AlertSound {
            switch self {
            case .defaultSound: return .default
            case .bell: return .named("bell.caf")
            case .silent: return .named("silence.caf")
            }
        }

        var label: String {
            switch self {
            case .defaultSound: return "Default Alarm"
            case .bell: return "Watchful Bell"
            case .silent: return "Silent (Haptic Only)"
            }
        }
    }

    private func scheduleFixedAlarm(soundChoice: SoundChoice, seconds: TimeInterval) async {
        guard await ensureAuthorized() else { return }

        let id = UUID()
        let fireDate = Date().addingTimeInterval(seconds)
        let sound = soundChoice.alertSound
        let label = soundChoice.label
        let attributes = makeAttributes(label: label)

        let config = AlarmManager.AlarmConfiguration.alarm(
            schedule: .fixed(fireDate),
            attributes: attributes,
            stopIntent: nil,
            secondaryIntent: nil,
            sound: sound
        )

        do {
            _ = try await manager.schedule(id: id, configuration: config)
            scheduledIDs.append(id)
            statusText = "Scheduled \(label) for 10 seconds from now. Lock your phone now!"
        } catch {
            statusText = "Schedule failed: \(error.localizedDescription)"
        }
    }

    private func scheduleTimer(seconds: TimeInterval) async {
        guard await ensureAuthorized() else { return }

        let id = UUID()
        let attributes = makeAttributes(label: "10s Timer")
        let config = AlarmManager.AlarmConfiguration.timer(
            duration: seconds,
            attributes: attributes,
            stopIntent: nil,
            secondaryIntent: nil,
            sound: .default
        )

        do {
            _ = try await manager.schedule(id: id, configuration: config)
            scheduledIDs.append(id)
            statusText = "Scheduled 10s timer. Lock your phone now!"
        } catch {
            statusText = "Timer failed: \(error.localizedDescription)"
        }
    }

    private func cancelAll() {
        var count = 0
        for id in scheduledIDs {
            if (try? manager.cancel(id: id)) != nil {
                count += 1
            }
        }
        scheduledIDs.removeAll()
        statusText = "Cancelled \(count) alarm(s)."
    }
}
