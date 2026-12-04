import SwiftUI
import TendelmCore

struct HabitTimerReviewSheet: View {
    let session: HabitTimerSession
    let end: HabitTimerSession.End
    let save: (Int) throws -> Void
    let discard: () throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var minutesText: String?
    @State private var secondsText: String?
    @State private var showingError = false

    private var entry: WholeNumberEntry { WholeNumberEntry(locale: locale) }
    private var elapsed: Int { session.elapsedSeconds(at: end.stoppedAt) }

    private var minutes: Binding<String> {
        Binding(get: { minutesText ?? entry.text(for: elapsed / 60) }, set: { minutesText = $0 })
    }

    private var seconds: Binding<String> {
        Binding(get: { secondsText ?? entry.text(for: elapsed % 60) }, set: { secondsText = $0 })
    }

    private var totalSeconds: Int? {
        guard let minutes = entry.value(from: minutes.wrappedValue),
              let seconds = entry.value(from: seconds.wrappedValue),
              (0...59).contains(seconds) else { return nil }
        let (minuteSeconds, minutesOverflow) = minutes.multipliedReportingOverflow(by: 60)
        let (total, totalOverflow) = minuteSeconds.addingReportingOverflow(seconds)
        return !minutesOverflow && !totalOverflow && total > 0 ? total : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Minutes") {
                        WholeNumberField(title: "Minutes", text: minutes, autofocus: false)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier(AccessibilityID.HabitTimer.minutes)
                    }
                    LabeledContent("Seconds") {
                        WholeNumberField(title: "Seconds", text: seconds, autofocus: false)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier(AccessibilityID.HabitTimer.seconds)
                    }
                } header: {
                    Text("Session length")
                } footer: {
                    if let value = entry.value(from: seconds.wrappedValue), value > 59 {
                        Text("Enter seconds from 0 to 59.")
                    } else {
                        Text("Adds to your total for \(end.loggingInstant.formatted(date: .abbreviated, time: .omitted)).")
                    }
                }
                .listRowBackground(Color.kadoBackgroundSecondary)
            }
            .scrollContentBackground(.hidden)
            .background(Color.kadoBackground.ignoresSafeArea())
            .navigationTitle("Review session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) { finish(discard) }
                        .accessibilityIdentifier(AccessibilityID.HabitTimer.discard)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveSession)
                        .disabled(totalSeconds == nil)
                        .accessibilityIdentifier(AccessibilityID.HabitTimer.save)
                }
            }
            .onSubmit(saveSession)
            .alert("Couldn't update timer", isPresented: $showingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your change wasn't saved. Try again.")
            }
        }
        .interactiveDismissDisabled()
    }

    private func saveSession() {
        guard let totalSeconds else { return }
        finish { try save(totalSeconds) }
    }

    private func finish(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            showingError = true
        }
    }
}
