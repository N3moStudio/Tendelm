import Foundation
import TendelmCore

/// Uses the app's logical day and configured first weekday. The comparison ends before
/// today in both weeks so an open day has the same cutoff on each side.
struct WeeklyReview {
    let week: DateInterval
    let firstDay: Date
    let lastDay: Date
    let today: Date
    let habits: [HabitReview]

    init?(
        habits: [Habit],
        completions: [Completion],
        logicalToday: Date,
        calendar: Calendar,
        frequencyEvaluator: any FrequencyEvaluating
    ) {
        let today = calendar.startOfDay(for: logicalToday)
        guard let week = calendar.dateInterval(of: .weekOfYear, for: today),
              let previousDay = calendar.date(byAdding: .day, value: -1, to: week.start),
              let previousWeek = calendar.dateInterval(of: .weekOfYear, for: previousDay)
        else { return nil }
        let thisWeek = Self.days(in: week, calendar: calendar)
        guard let firstDay = thisWeek.first, let lastDay = thisWeek.last else { return nil }

        self.week = week
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.today = today

        let closedDays = thisWeek.filter { $0 < today }
        let previousDays = Array(Self.days(in: previousWeek, calendar: calendar).prefix(closedDays.count))
        let history = Dictionary(grouping: completions.filter {
            calendar.startOfDay(for: $0.date) <= today
        }, by: \.habitID)

        self.habits = habits.compactMap { habit in
            let records = history[habit.id] ?? []
            let byDay = Dictionary(grouping: records) { calendar.startOfDay(for: $0.date) }
            let start = calendar.startOfDay(for: habit.effectiveStart(completions: records, calendar: calendar))
            let end = habit.archivedAt.map { calendar.startOfDay(for: $0) }
            let quota: Int?
            if case .daysPerWeek(let target) = habit.frequency, target > 0 {
                quota = target
            } else {
                quota = nil
            }

            func isTracking(_ day: Date) -> Bool {
                day >= start && (end.map { day <= $0 } ?? true)
            }

            func review(_ days: [Date], openDay: Date?) -> HabitWeek {
                let entries = days.compactMap { day -> DayEntry? in
                    let dayRecords = byDay[day] ?? []
                    let inTracking = isTracking(day)
                    let hasLog = dayRecords.contains { $0.value > 0 }
                    let hasNote = dayRecords.contains { $0.note?.isEmpty == false }
                    let value = DailyValue.compute(for: habit, completionsOnDay: dayRecords)
                    let isDue = inTracking && quota == nil && frequencyEvaluator.isDue(
                        habit: habit, on: day, completions: records
                    )
                    let status: DayEntry.Status
                    if !inTracking {
                        guard hasLog || hasNote else { return nil }
                        status = .outsideTracking
                    } else if quota != nil {
                        // Weekly quotas count days with a log. A no-log day does
                        // not miss an individual obligation on a flexible schedule.
                        if habit.type == .negative {
                            status = hasLog ? .missed : (day == openDay ? .open : .met)
                        } else {
                            status = hasLog ? (value >= 1 ? .met : .partial) : .notLogged
                        }
                    } else if isDue {
                        if day == openDay && (habit.type == .negative ? !hasLog : value < 1) {
                            status = .open
                        } else {
                            status = value >= 1 ? .met : (value > 0 ? .partial : .missed)
                        }
                    } else {
                        guard hasLog || hasNote else { return nil }
                        status = .offSchedule
                    }
                    return DayEntry(day: day, status: status, isDue: isDue, completions: dayRecords)
                }
                return HabitWeek(
                    entries: entries,
                    quota: quota,
                    intersectsTracking: days.contains(where: isTracking)
                )
            }

            let current = review(closedDays + [today], openDay: today)
            let currentClosed = HabitWeek(
                entries: current.entries.filter { $0.day < today },
                quota: quota,
                intersectsTracking: closedDays.contains(where: isTracking)
            )
            let previous = review(previousDays, openDay: nil)
            guard current.intersectsTracking || previous.intersectsTracking
                    || !current.entries.isEmpty || !previous.entries.isEmpty else { return nil }
            return HabitReview(habit: habit, current: current, currentClosed: currentClosed, previous: previous)
        }
    }

    private static func days(in week: DateInterval, calendar: Calendar) -> [Date] {
        (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: week.start).map { calendar.startOfDay(for: $0) }
        }.filter { $0 < week.end }
    }

    struct HabitReview: Identifiable {
        let habit: Habit
        let current: HabitWeek
        let currentClosed: HabitWeek
        let previous: HabitWeek

        var id: UUID { habit.id }
    }

    struct HabitWeek {
        let entries: [DayEntry]
        let quota: Int?
        let intersectsTracking: Bool

        var progress: Progress {
            if let quota {
                let logged = entries.filter { $0.status == .met || $0.status == .partial }.count
                return .quota(logged: logged, target: quota)
            }
            let resolved = entries.filter { $0.isDue && $0.status != .open }
            return .scheduled(
                met: resolved.filter { $0.status == .met }.count,
                partial: resolved.filter { $0.status == .partial }.count,
                missed: resolved.filter { $0.status == .missed }.count
            )
        }
    }

    enum Progress: Equatable {
        case scheduled(met: Int, partial: Int, missed: Int)
        case quota(logged: Int, target: Int)
    }

    struct DayEntry: Identifiable {
        enum Status: Equatable {
            case met, partial, missed, open, notLogged, offSchedule, outsideTracking
        }

        let day: Date
        let status: Status
        let isDue: Bool
        let completions: [Completion]

        var id: Date { day }
    }

    struct TrackerReview: Identifiable {
        let tracker: TimeSinceTracker
        let status: TimeSinceStatus
        let previousBest: ElapsedDuration?
        let previousBestEnd: Date?
        let resetsThisWeek: [TimeSinceReset]

        var id: UUID { tracker.id }

        init(tracker: TimeSinceTracker, week: DateInterval, now: Date, dayBoundary: DayBoundary) {
            self.tracker = tracker
            let resets = tracker.orderedResets.filter { $0.date >= tracker.startedAt && $0.date <= now }
            var start = tracker.startedAt
            var best: ElapsedDuration?
            var bestEnd: Date?
            for reset in resets {
                let completed = ElapsedDuration(from: start, to: reset.date)
                if best.map({ $0.totalSeconds < completed.totalSeconds }) ?? true {
                    best = completed
                    bestEnd = reset.date
                }
                start = reset.date
            }
            self.status = TimeSinceStatus(start: start, now: now)
            self.previousBest = best
            self.previousBestEnd = bestEnd
            self.resetsThisWeek = resets.filter { reset in
                let day = dayBoundary.startOfDay(for: reset.date)
                return day >= week.start && day < week.end
            }
        }
    }
}
