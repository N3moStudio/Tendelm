import SwiftData
import SwiftUI
import TendelmCore

/// Overview tab: habits × days matrix.
///
/// Layout (single horizontal scroll):
/// - One full-width `ScrollView(.horizontal)` holds a VStack that,
///   per habit, alternates a clear "name" spacer and a cells row.
///   Every cell row moves together because there's only one scroll
///   state.
/// - A sibling VStack overlays the scroll view with the habit
///   labels, positioned over the spacer rows. Only the labels handle
///   touches, so swipes and cell taps reach the scrolling layer.
/// - Outer `ScrollView(.vertical)` keeps the "Overview" title
///   collapsing like Today and Settings.
///
/// Tapping a cell opens `DayEditPopover` on that (habit × day). The
/// popover is fed value snapshots — the same `Completion` array the
/// matrix is computed from — and its callbacks resolve the live
/// `HabitRecord` from `records` only inside the mutation, never a
/// fetch. That is what keeps the matrix following its own edits: a
/// view mutating through the `@Query` it rendered from re-renders on
/// a value-only save (issues #80, #124), and nothing retained across renders holds a
/// record that a container swap could invalidate (issue #63).
struct OverviewView: View {
    @Environment(\.habitTheme) private var habitTheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(
        filter: #Predicate<HabitRecord> { $0.archivedAt == nil },
        sort: \HabitRecord.sortOrder
    )
    private var records: [HabitRecord]

    @Environment(\.calendar) private var calendar
    @Environment(\.today) private var now
    @Environment(\.frequencyEvaluator) private var frequencyEvaluator
    @Environment(\.streakCalculator) private var streakCalculator
    @Environment(\.habitScoreCalculator) private var scoreCalculator
    @Environment(\.modelContext) private var modelContext

    @State private var history = OverviewHistory()
    @State private var selection: CellSelection?
    @State private var showingWeeklyReview = false
    @State private var showingNewHabit = false
    @State private var deletionError: String?
    @State private var noteSaveFailed = false
    @State private var retainedDayNotes: [DayEditPopover.DraftKey: String] = [:]
    /// The latest popover step, for the haptic — recorded at the
    /// mutation site, as on the detail screen.
    @State private var quickLog: QuickLogEvent?

    private static let dayWindow = 30
    private static let cellSize: CGFloat = 36
    private static let cellSpacing: CGFloat = 6
    private static let horizontalPadding: CGFloat = 16
    private static let labelHeight: CGFloat = 44
    private static let labelBottomPadding: CGFloat = 8
    private static let rowGap: CGFloat = 12
    private static let headerHeight: CGFloat = 40

    /// The cell whose popover is up. Addressed by id and day only: the
    /// popover reads its value from the current render, so nothing
    /// captured at tap time can go stale under it.
    struct CellSelection: Equatable {
        let habitID: UUID
        let date: Date
    }

    private struct DayColumn {
        let date: Date
        let spokenDate: String
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.kadoBackground.ignoresSafeArea())
                .navigationTitle("Overview")
                .alert("Couldn't delete habit", isPresented: Binding(get: { deletionError != nil }, set: { if !$0 { deletionError = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(deletionError ?? "") }
                .alert("Couldn't update habit", isPresented: $noteSaveFailed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Your change wasn’t saved. Try again.")
                }
                .sheet(isPresented: $showingWeeklyReview) {
                    WeeklyReviewView()
                }
                .sheet(isPresented: $showingNewHabit) {
                    NewHabitFormView(model: NewHabitFormModel())
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if records.isEmpty {
            VStack(spacing: 0) {
                weeklyReviewButton
                emptyState
            }
        } else {
            matrix
        }
    }

    private var weeklyReviewButton: some View {
        Button {
            showingWeeklyReview = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .foregroundStyle(Color.kadoAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This Week").font(.headline)
                    Text("Review habits and time since")
                        .font(.subheadline)
                        .foregroundStyle(Color.kadoForegroundSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.kadoForegroundSecondary)
            }
            .padding(12)
            .background(Color.kadoBackgroundSecondary, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("overview.weeklyReview")
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.vertical, 6)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No habits yet", systemImage: "square.grid.2x2")
        } description: {
            Text("Habits you create will appear here.")
        } actions: {
            Button {
                showingNewHabit = true
            } label: {
                Label("Create your first habit", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var matrix: some View {
        let today = calendar.startOfDay(for: now)
        let days = dayRange(endingAt: today)
        // The spoken date is shared by every habit in the column.
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.dateStyle = .full
        let columns = days.map { DayColumn(date: $0, spokenDate: formatter.string(from: $0)) }
        let snapshots = records.map { record -> (Habit, [Completion]) in
            (record.snapshot, (record.completions ?? []).compactMap(\.snapshot))
        }
        let (rows, metrics) = history.prepare(
            snapshots,
            days: days,
            asOf: now,
            calendar: calendar,
            frequencyEvaluator: frequencyEvaluator,
            streakCalculator: streakCalculator,
            scoreCalculator: scoreCalculator
        )
        // What the popover reads its value from — the same snapshots the
        // cells were drawn from, so the two can't disagree.
        let completionsByHabit = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.id, $1) })

        return ScrollView(.vertical) {
            weeklyReviewButton
            ZStack(alignment: .topLeading) {
                scrollingCells(
                    rows: rows,
                    columns: columns,
                    completionsByHabit: completionsByHabit,
                    metrics: metrics
                )
                labelsOverlay(rows: rows, metrics: metrics)
            }
            .padding(.vertical, 8)
        }
        .scrollContentBackground(.hidden)
        .background(Color.kadoBackground.ignoresSafeArea())
        .quickLogFeedback(quickLog)
    }

    /// Binding that reflects whether a specific (habit, date) cell is
    /// the currently selected one. Used to attach `.popover` per-cell
    /// so the popover anchors to the tapped button rather than the
    /// whole matrix. Days compare by calendar day, as the detail
    /// calendar's binding does, not by instant.
    private func isSelected(habitID: UUID, date: Date) -> Bool {
        guard let sel = selection else { return false }
        return sel.habitID == habitID && calendar.isDate(sel.date, inSameDayAs: date)
    }

    private func selectionBinding(habitID: UUID, date: Date) -> Binding<Bool> {
        Binding(
            get: { isSelected(habitID: habitID, date: date) },
            set: { newValue in
                if !newValue,
                   let sel = selection,
                   sel.habitID == habitID,
                   calendar.isDate(sel.date, inSameDayAs: date) {
                    selection = nil
                }
            }
        )
    }

    private func scrollingCells(
        rows: [MatrixRow],
        columns: [DayColumn],
        completionsByHabit: [UUID: [Completion]],
        metrics: [UUID: (streak: Int, scorePercent: Int)]
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Date column headers — scroll horizontally with the cells.
                HStack(spacing: Self.cellSpacing) {
                    ForEach(columns, id: \.date) { column in
                        DayColumnHeader(date: column.date, width: Self.cellSize)
                    }
                }
                .frame(height: Self.headerHeight)

                Color.clear.frame(height: Self.rowGap)

                ForEach(rows, id: \.habit.id) { row in
                    if dynamicTypeSize.isAccessibilitySize {
                        // Size the slot from the same label and viewport width as the overlay.
                        habitLabel(row.habit, metrics: metrics[row.habit.id])
                            .hidden()
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                                max(0, width - 2 * Self.horizontalPadding)
                            }
                            .padding(.bottom, Self.labelBottomPadding)
                    } else {
                        Color.clear.frame(height: Self.labelHeight + Self.labelBottomPadding)
                    }
                    cellRow(row, columns: columns, completions: completionsByHabit[row.habit.id] ?? [])
                    if row.habit.id != rows.last?.habit.id {
                        Color.clear.frame(height: Self.rowGap)
                    }
                }
            }
            .padding(.horizontal, Self.horizontalPadding)
        }
        .defaultScrollAnchor(.trailing)
    }

    private func labelsOverlay(
        rows: [MatrixRow],
        metrics: [UUID: (streak: Int, scorePercent: Int)]
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Match the date-header row + its trailing gap so the first
            // label lands in the first habit's spacer slot.
            Color.clear.frame(height: Self.headerHeight + Self.rowGap)
                .allowsHitTesting(false)

            ForEach(rows, id: \.habit.id) { row in
                habitLabel(row.habit, metrics: metrics[row.habit.id])
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { moveToRecentlyDeleted(row.habit.id) }
                            .accessibilityIdentifier("habit.delete")
                    }
                    .accessibilityAction(named: "Delete") { moveToRecentlyDeleted(row.habit.id) }

                // Spacer for the breathing room below the name + the
                // cell row itself, so the next label lines up with the
                // next habit's spacer slot.
                Color.clear.frame(height: Self.labelBottomPadding + Self.cellSize)
                    .allowsHitTesting(false)
                if row.habit.id != rows.last?.habit.id {
                    Color.clear.frame(height: Self.rowGap)
                        .allowsHitTesting(false)
                }
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
    }

    private func habitLabel(_ habit: Habit, metrics: (streak: Int, scorePercent: Int)?) -> some View {
        let icon = Image(systemName: habit.icon)
            .font(.callout.weight(.semibold))
            .foregroundStyle(habit.color.color(in: habitTheme))
        let title = Text(habit.name)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.kadoForeground)
            .accessibilityIdentifier(AccessibilityID.Overview.habitLabel(habit.id))

        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        icon
                        title
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let metrics {
                        MetricsChip(streak: metrics.streak, scorePercent: metrics.scorePercent)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    icon
                    title.lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    if let metrics {
                        MetricsChip(streak: metrics.streak, scorePercent: metrics.scorePercent)
                    }
                }
                .frame(height: Self.labelHeight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func moveToRecentlyDeleted(_ id: UUID) {
        do {
            selection = nil
            try RecentlyDeletedStore().moveHabit(id: id, in: modelContext)
            WidgetReloader.reloadAll(using: modelContext)
        } catch { deletionError = error.localizedDescription }
    }

    private func cellRow(_ row: MatrixRow, columns: [DayColumn], completions: [Completion]) -> some View {
        HStack(spacing: Self.cellSpacing) {
            ForEach(Array(zip(columns, row.days).enumerated()), id: \.offset) { offset, pair in
                let (column, cell) = pair
                matrixCell(
                    row: row,
                    column: column,
                    cell: cell,
                    daysAgo: columns.count - 1 - offset,
                    completions: completions
                )
            }
        }
        .frame(height: Self.cellSize)
    }

    /// Grey cells inside the tracked range open the editor — a day the
    /// schedule didn't ask for can still be logged, as on the detail
    /// calendar. A day before the habit's start does not: logging it
    /// would quietly move the start back and turn the month in between
    /// into misses (issue #104). Back-dating stays on the detail
    /// calendar, which says so before it happens. The window ends
    /// today, so `.future` never reaches this row.
    ///
    /// The cell whose popover is up stays a button whatever its state.
    /// Stepping a habit's earliest day down to zero moves the start
    /// past it and turns it `.beforeStart` under the open popover;
    /// swapping the branch then would tear the popover down mid-edit,
    /// with no way back from the Overview.
    @ViewBuilder
    private func matrixCell(
        row: MatrixRow,
        column: DayColumn,
        cell: DayCell,
        daysAgo: Int,
        completions: [Completion]
    ) -> some View {
        let day = column.date
        let label = Self.accessibilityLabel(habit: row.habit, spokenDate: column.spokenDate, cell: cell)
        let identifier = AccessibilityID.Overview.cell(row.habit.id, daysAgo: daysAgo)
        let visual = MatrixCell(state: cell, color: row.habit.color, size: Self.cellSize)
        if cell.isEditable || isSelected(habitID: row.habit.id, date: day) {
            Button {
                selection = CellSelection(habitID: row.habit.id, date: day)
            } label: {
                visual
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityHint(Text("Double-tap to edit this day."))
            .accessibilityIdentifier(identifier)
            .popover(isPresented: selectionBinding(habitID: row.habit.id, date: day)) {
                dayEditPopover(for: row.habit, on: day, cell: cell, completions: completions)
            }
        } else {
            visual
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
    }

    /// The editor for one cell, fed from the render's value snapshots.
    /// Kept out of `cellRow` so the type-checker has one closure fewer
    /// to fit inside the `ForEach`.
    private func dayEditPopover(
        for habit: Habit,
        on day: Date,
        cell: DayCell,
        completions: [Completion]
    ) -> some View {
        let completion = completions.first { calendar.isDate($0.date, inSameDayAs: day) }
        // A pre-start day can still get here — it holds a record, or
        // was stepped to zero under this popover — so it carries the
        // detail calendar's warning, which replaces "Not scheduled".
        let backdatesStart = habit.loggingBackdatesStart(
            on: day, completions: completions, calendar: calendar
        )
        let notScheduled: Bool
        switch cell {
        case .notDue, .offSchedule:
            notScheduled = !backdatesStart
        case .future, .beforeStart, .scored:
            notScheduled = false
        }
        let key = DayEditPopover.DraftKey(habitID: habit.id, day: calendar.startOfDay(for: day))
        return DayEditPopover(
            habit: habit,
            date: day,
            currentValue: completion?.value ?? 0,
            currentNote: completion?.note,
            onToggle: { try toggle(habit, on: day) },
            onSetCounter: { value in try setCounter(value, for: habit, on: day) },
            onSetTimerSeconds: { seconds in try setTimerSeconds(seconds, for: habit, on: day) },
            onClear: { try clear(habit, on: day) },
            onNoteChanged: { note in try setNote(note, for: habit, on: day) },
            notScheduled: notScheduled,
            backdatesStart: backdatesStart,
            retainedNoteDraft: Binding(
                get: { retainedDayNotes[key] },
                set: { retainedDayNotes[key] = $0 }
            ),
            onNoteSaveFailureOnDismiss: { noteSaveFailed = true }
        )
        .presentationCompactAdaptation(.popover)
    }

    // MARK: - Cell popover mutations

    private var dayEditor: DayCompletionEditor { DayCompletionEditor(calendar: calendar) }

    /// The live record behind a cell, resolved against the query that
    /// is mounted now. Called from the mutations only, never from a
    /// render — see the type comment.
    private func record(for habit: Habit) -> HabitRecord? {
        records.first { $0.id == habit.id }
    }

    private func recordQuickLog(_ change: DayCompletionEditor.Change, type: HabitType) {
        guard let event = QuickLogEvent.next(
            after: quickLog, type: type, oldValue: change.before, newValue: change.after
        ) else { return }
        quickLog = event
    }

    private func toggle(_ habit: Habit, on day: Date) throws {
        guard let record = record(for: habit) else { throw DayCompletionEditor.EditError.habitUnavailable }
        let change = try dayEditor.toggle(for: record, on: day, in: modelContext)
        recordQuickLog(change, type: habit.type)
    }

    private func setCounter(_ value: Double, for habit: Habit, on day: Date) throws {
        guard let record = record(for: habit) else { throw DayCompletionEditor.EditError.habitUnavailable }
        let change = try dayEditor.setCounter(value, for: record, on: day, in: modelContext)
        recordQuickLog(change, type: habit.type)
    }

    private func setTimerSeconds(_ seconds: TimeInterval, for habit: Habit, on day: Date) throws {
        guard let record = record(for: habit) else { throw DayCompletionEditor.EditError.habitUnavailable }
        let change = try dayEditor.setTimerSeconds(seconds, for: record, on: day, in: modelContext)
        recordQuickLog(change, type: habit.type)
    }

    private func clear(_ habit: Habit, on day: Date) throws {
        guard let record = record(for: habit) else { throw DayCompletionEditor.EditError.habitUnavailable }
        let change = try dayEditor.clear(for: record, on: day, in: modelContext)
        recordQuickLog(change, type: habit.type)
    }

    private func setNote(_ note: String?, for habit: Habit, on day: Date) throws {
        guard let record = record(for: habit) else { throw DayCompletionEditor.EditError.habitUnavailable }
        try dayEditor.setNote(note, for: record, on: day, in: modelContext)
    }

    private func dayRange(endingAt today: Date) -> [Date] {
        (0..<Self.dayWindow).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today)
        }
    }

    /// Composes a per-cell VoiceOver label:
    /// `"{habit}, {localized date}, {state}"`.
    private static func accessibilityLabel(
        habit: Habit,
        spokenDate: String,
        cell: DayCell
    ) -> String {
        let state: String
        switch cell {
        case .future:
            state = String(localized: "upcoming")
        case .notDue:
            state = String(localized: "not scheduled")
        case .beforeStart:
            state = String(localized: "before tracking started")
        case .scored(let s):
            state = habit.type == .negative ? (s > 0 ? "Slip recorded" : "No slip recorded") : completionPhrase(for: s)
        case .offSchedule(let s):
            // The hollow cell is a purely visual distinction, so
            // VoiceOver has to say it out loud.
            state = String(
                localized: "\(habit.type == .negative ? "Slip recorded" : completionPhrase(for: s)), off schedule",
                comment: "Overview cell state for a day logged outside the habit's schedule. Argument: the completion phrase, e.g. 'completed'."
            )
        }
        return "\(habit.name), \(spokenDate), \(state)"
    }

    /// Shared wording for a day's value, used on its own for
    /// scheduled days and embedded in the off-schedule phrasing.
    private static func completionPhrase(for value: Double) -> String {
        if value >= 1.0 {
            return String(localized: "completed")
        } else if value <= 0.0 {
            return String(localized: "missed")
        } else {
            let percent = Int((value * 100).rounded())
            return String(localized: "\(percent)% complete")
        }
    }
}

#Preview("Populated") {
    OverviewView()
        .modelContainer(PreviewContainer.shared)
}

#Preview("Empty") {
    OverviewView()
        .modelContainer(PreviewContainer.emptyContainer())
}

#Preview("Dark") {
    OverviewView()
        .modelContainer(PreviewContainer.shared)
        .preferredColorScheme(.dark)
}

#Preview("Dynamic Type XXXL") {
    OverviewView()
        .modelContainer(PreviewContainer.shared)
        .environment(\.dynamicTypeSize, .accessibility3)
}
