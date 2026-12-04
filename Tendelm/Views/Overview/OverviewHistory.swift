import Foundation
import TendelmCore

/// Reuses a habit's derived Overview row across presentation changes and edits
/// to other habits. Only value snapshots are retained, so a SwiftData container
/// swap never leaves a live model in the cache.
@MainActor
final class OverviewHistory {
    typealias Metrics = (streak: Int, scorePercent: Int)
    typealias Snapshot = (habit: Habit, completions: [Completion])

    private struct Context: Equatable {
        let calendar: Calendar
        let today: Date
        let frequencyCalendar: Calendar
        let streakCalendar: Calendar
        let streakDay: Date
        let scoreCalendar: Calendar
        let scoreDay: Date
        let scoreFrequencyCalendar: Calendar
        let scoreAlpha: Double
    }

    private struct Entry {
        let snapshot: Snapshot
        let days: [Date]
        let cells: [DayCell]
        let metrics: Metrics

        func matches(_ current: Snapshot) -> Bool {
            // Habit and Completion equality is by ID. The calculations
            // read values, dates and schedule, but neither IDs of the
            // completions nor notes, names, colors or reminder settings.
            snapshot.habit.frequency == current.habit.frequency
                && snapshot.habit.type == current.habit.type
                && snapshot.habit.createdAt == current.habit.createdAt
                && snapshot.completions.elementsEqual(current.completions) {
                    $0.habitID == $1.habitID
                        && $0.date == $1.date
                        && $0.value.bitPattern == $1.value.bitPattern
                }
        }
    }

    private var context: Context?
    private var entries: [UUID: Entry] = [:]

    func prepare(
        _ snapshots: [Snapshot],
        days: [Date],
        asOf now: Date,
        calendar: Calendar,
        frequencyEvaluator: any FrequencyEvaluating,
        streakCalculator: any StreakCalculating,
        scoreCalculator: any HabitScoreCalculating
    ) -> (rows: [MatrixRow], metrics: [UUID: Metrics]) {
        let today = calendar.startOfDay(for: now)

        func metrics(for snapshot: Snapshot) -> Metrics {
            let (habit, completions) = snapshot
            let streak = streakCalculator.current(for: habit, completions: completions, asOf: now)
            let score = scoreCalculator.currentScore(for: habit, completions: completions, asOf: now)
            return (streak, Int((score * 100).rounded()))
        }

        // Injected services can depend on any snapshot field or instant,
        // so reuse outputs only for the stateless shipping implementations.
        guard let frequency = frequencyEvaluator as? DefaultFrequencyEvaluator,
              let streak = streakCalculator as? DefaultStreakCalculator,
              let score = scoreCalculator as? DefaultHabitScoreCalculator,
              let scoreFrequency = score.frequencyEvaluator as? DefaultFrequencyEvaluator else {
            context = nil
            entries.removeAll()
            let rows = OverviewMatrix.compute(
                habits: snapshots.map(\.habit),
                completions: snapshots.flatMap(\.completions),
                days: days,
                today: today,
                calendar: calendar,
                frequencyEvaluator: frequencyEvaluator,
                showsRecordedActivity: true
            )
            return (rows, Dictionary(uniqueKeysWithValues: snapshots.map { ($0.habit.id, metrics(for: $0)) }))
        }

        let currentContext = Context(
            calendar: calendar,
            today: today,
            frequencyCalendar: frequency.calendar,
            streakCalendar: streak.calendar,
            streakDay: streak.calendar.startOfDay(for: now),
            scoreCalendar: score.calendar,
            scoreDay: score.calendar.startOfDay(for: now),
            scoreFrequencyCalendar: scoreFrequency.calendar,
            scoreAlpha: score.alpha
        )
        if context != currentContext {
            entries.removeAll(keepingCapacity: true)
            context = currentContext
        }

        let active = snapshots.filter { $0.habit.archivedAt == nil }
            .sorted { $0.habit.sortOrder < $1.habit.sortOrder }
        var nextEntries: [UUID: Entry] = [:]
        var rows: [MatrixRow] = []
        var rowMetrics: [UUID: Metrics] = [:]
        for snapshot in active {
            let habit = snapshot.habit
            let cached = entries[habit.id].flatMap { $0.matches(snapshot) ? $0 : nil }
            let rowMetric = cached?.metrics ?? metrics(for: snapshot)
            let cells: [DayCell]
            if let cached, cached.days == days {
                cells = cached.cells
            } else {
                cells = OverviewMatrix.compute(
                    habits: [habit],
                    completions: snapshot.completions,
                    days: days,
                    today: today,
                    calendar: calendar,
                    frequencyEvaluator: frequency,
                    showsRecordedActivity: true
                ).first?.days ?? []
            }

            // The matrix and editor still consume this render's snapshots.
            rows.append(MatrixRow(habit: habit, days: cells))
            rowMetrics[habit.id] = rowMetric
            nextEntries[habit.id] = Entry(snapshot: snapshot, days: days, cells: cells, metrics: rowMetric)
        }
        entries = nextEntries
        return (rows, rowMetrics)
    }
}
