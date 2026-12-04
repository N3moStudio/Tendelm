import SwiftData
import SwiftUI
import TendelmCore
import UIKit

struct ReportExportView: View {
    @Environment(\.dayBoundary) private var dayBoundary
    @Query(sort: \HabitRecord.sortOrder) private var habits: [HabitRecord]
    @Query(sort: \TimeSinceRecord.startedAt) private var trackers: [TimeSinceRecord]

    @State private var range = ReportExport.Range.week
    @State private var includeNotes = false
    @State private var habitSelection: Set<UUID> = []
    @State private var trackerSelection: Set<UUID> = []
    @State private var exportTask: Task<Void, Never>?
    @State private var presentedReport: SharedReport?
    @State private var exportFailed = false
    @State private var shareFailed = false

    private var selectedHabits: [HabitRecord] { habits.filter { habitSelection.contains($0.id) } }
    private var selectedTrackers: [TimeSinceRecord] { trackers.filter { trackerSelection.contains($0.id) } }
    private var selectedCount: Int { selectedHabits.count + selectedTrackers.count }
    private var hasItems: Bool { !habits.isEmpty || !trackers.isEmpty }
    private var allSelected: Bool { selectedCount == habits.count + trackers.count }

    var body: some View {
        Form {
            Section {
                Picker("Date range", selection: $range) {
                    Text("7 days").tag(ReportExport.Range.week)
                    Text("30 days").tag(ReportExport.Range.month)
                    Text("90 days").tag(ReportExport.Range.quarter)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("report.range")
            } header: {
                Text("Date range")
            } footer: {
                Text("The range includes today. Your report is a text file with a summary and the saved entries.")
            }
            .listRowBackground(Color.kadoBackgroundSecondary)

            Section {
                Toggle("Include personal notes", isOn: $includeNotes)
                    .accessibilityIdentifier("report.includeNotes")
            } footer: {
                Text("Habit and tracker names are included for the items you select.")
            }
            .listRowBackground(Color.kadoBackgroundSecondary)

            if hasItems {
                Section {
                    Button(allSelected ? "Clear selection" : "Select all") {
                        if allSelected {
                            habitSelection = []
                            trackerSelection = []
                        } else {
                            habitSelection = Set(habits.map(\.id))
                            trackerSelection = Set(trackers.map(\.id))
                        }
                    }
                    .accessibilityIdentifier("report.selectAll")
                } header: {
                    Text("Items to share")
                } footer: {
                    Text("\(selectedCount) selected")
                }
                .listRowBackground(Color.kadoBackgroundSecondary)

                habitSection("Habits", records: habits.filter { $0.archivedAt == nil })
                if !trackers.isEmpty {
                    Section("Time since") {
                        ForEach(trackers, id: \.id) { tracker in
                            Toggle(isOn: selection($trackerSelection, id: tracker.id)) {
                                Text(tracker.name)
                            }
                            .accessibilityIdentifier("report.tracker.\(tracker.id)")
                        }
                    }
                    .listRowBackground(Color.kadoBackgroundSecondary)
                }
                habitSection("Archived habits", records: habits.filter { $0.archivedAt != nil })
            } else {
                Section {
                    Text("Habits and time-since trackers will appear here when you add them.")
                }
                .listRowBackground(Color.kadoBackgroundSecondary)
            }

            if exportTask != nil {
                Section {
                    TendelmProgressLabel(title: "Preparing report…")
                }
                .listRowBackground(Color.kadoBackgroundSecondary)
            }
        }
        .disabled(exportTask != nil)
        .scrollContentBackground(.hidden)
        .background(Color.kadoBackground.ignoresSafeArea())
        .tint(Color.kadoAccent)
        .navigationTitle("Share report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: shareReport) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("report.export")
                .disabled(selectedCount == 0 || exportTask != nil || presentedReport != nil)
            }
        }
        .onDisappear { exportTask?.cancel() }
        .sheet(item: $presentedReport, onDismiss: finishSharing) { report in
            ReportActivityView(file: report.url) { completed, error in
                if !completed || error != nil { ReportExportFileWriter.removeTemporaryReport(at: report.url) }
                if presentedReport?.url == report.url {
                    shareFailed = error != nil
                    presentedReport = nil
                } else if presentedReport == nil, error != nil {
                    exportFailed = true
                }
            }
            .ignoresSafeArea()
        }
        .alert("Couldn’t share the report", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your selections are still here. Try sharing again.")
        }
    }

    @ViewBuilder
    private func habitSection(_ title: LocalizedStringKey, records: [HabitRecord]) -> some View {
        if !records.isEmpty {
            Section(title) {
                ForEach(records, id: \.id) { habit in
                    Toggle(isOn: selection($habitSelection, id: habit.id)) {
                        Text(habit.name)
                    }
                    .accessibilityIdentifier("report.habit.\(habit.id)")
                }
            }
            .listRowBackground(Color.kadoBackgroundSecondary)
        }
    }

    private func selection(_ ids: Binding<Set<UUID>>, id: UUID) -> Binding<Bool> {
        Binding(
            get: { ids.wrappedValue.contains(id) },
            set: { selected in
                if selected { ids.wrappedValue.insert(id) }
                else { ids.wrappedValue.remove(id) }
            }
        )
    }

    private func shareReport() {
        guard exportTask == nil, presentedReport == nil else { return }
        let habitSnapshots = selectedHabits.map { record in
            ReportExport.HabitSource(habit: record.snapshot, completions: (record.completions ?? []).compactMap(\.snapshot))
        }
        let trackerSnapshots = ItemOrdering.trackers(selectedTrackers.map(\.snapshot))
        guard !habitSnapshots.isEmpty || !trackerSnapshots.isEmpty else { return }

        let now = Date.now
        let boundary = dayBoundary
        let selectedRange = range
        let withNotes = includeNotes
        exportTask = Task {
            defer { exportTask = nil }
            do {
                let url = try await ReportExportFileWriter.write(
                    range: selectedRange, includeNotes: withNotes, habits: habitSnapshots,
                    trackers: trackerSnapshots, now: now, dayBoundary: boundary
                )
                guard !Task.isCancelled else {
                    ReportExportFileWriter.removeTemporaryReport(at: url)
                    return
                }
                presentedReport = SharedReport(url: url)
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { exportFailed = true }
            }
        }
    }

    private func finishSharing() {
        if shareFailed {
            exportFailed = true
            shareFailed = false
        }
    }

    private struct SharedReport: Identifiable {
        let url: URL
        var id: URL { url }
    }
}

private struct ReportActivityView: UIViewControllerRepresentable {
    let file: URL
    let onCompletion: @MainActor @Sendable (Bool, (any Error)?) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        let onCompletion = onCompletion
        controller.completionWithItemsHandler = { @Sendable _, completed, _, error in
            Task { @MainActor in onCompletion(completed, error) }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
