import Foundation
import Testing
import TendelmCore
@testable import Tendelm

@Suite("Weekly review")
struct WeeklyReviewTests {
    private let calendar = TestCalendar.utc(firstWeekday: 2)

    @Test("The comparison uses the same completed weekdays and excludes future logs")
    func sameWeekdays() throws {
        let habit = makeHabit()
        let records = [-2, 0, 7, 8, 9, 10].map { log(habit, offset: $0) }
        let review = try makeReview([habit], records, today: 9)
        let result = try #require(review.habits.first)

        #expect(review.firstDay == day(7))
        #expect(review.lastDay == day(13))
        #expect(result.current.progress == .scheduled(met: 3, partial: 0, missed: 0))
        #expect(result.currentClosed.progress == .scheduled(met: 2, partial: 0, missed: 0))
        #expect(result.previous.progress == .scheduled(met: 1, partial: 0, missed: 1))
        #expect(result.current.entries.map(\.day) == [day(7), day(8), day(9)])
        #expect(result.current.entries.map(\.status) == [.met, .met, .met])
        #expect(result.previous.entries.map(\.day) == [day(0), day(1)])
    }

    @Test("A Sunday week start shifts the window and the comparison")
    func configuredWeekStart() throws {
        let sundayCalendar = TestCalendar.utc(firstWeekday: 1)
        let habit = makeHabit()
        let review = try #require(WeeklyReview(
            habits: [habit], completions: [], logicalToday: day(7), calendar: sundayCalendar,
            frequencyEvaluator: DefaultFrequencyEvaluator(calendar: sundayCalendar)
        ))
        #expect(review.firstDay == day(6))
        #expect(review.lastDay == day(12))
        #expect(review.habits.first?.currentClosed.entries.map(\.day) == [day(6)])
        #expect(review.habits.first?.previous.entries.map(\.day) == [day(-1)])
    }

    @Test("Sparse schedules, partials, and supporting off-schedule notes stay distinct")
    func sparseCounter() throws {
        let habit = makeHabit(frequency: .specificDays([.monday, .wednesday]), type: .counter(target: 8))
        let records = [
            log(habit, offset: -2),
            log(habit, offset: 7, value: 4, note: "At lunch"),
            log(habit, offset: 8, value: 10),
            log(habit, offset: 9, value: 0, note: "Ran out of time")
        ]
        let review = try makeReview([habit], records, today: 10)
        let result = try #require(review.habits.first)

        #expect(result.current.progress == .scheduled(met: 0, partial: 1, missed: 1))
        #expect(result.current.entries.map(\.status) == [.partial, .offSchedule, .missed])
        #expect(result.current.entries.flatMap(\.completions).compactMap(\.note) == ["At lunch", "Ran out of time"])
    }

    @Test("An early completion re-anchors an every-N-days schedule")
    func intervalSchedule() throws {
        let habit = makeHabit(frequency: .everyNDays(2))
        let records = [log(habit, offset: 6), log(habit, offset: 7)]
        let review = try makeReview([habit], records, today: 10)
        let result = try #require(review.habits.first)

        #expect(result.current.entries.map(\.day) == [day(7), day(9)])
        #expect(result.current.entries.map(\.status) == [.offSchedule, .missed])
        #expect(result.current.progress == .scheduled(met: 0, partial: 0, missed: 1))
    }

    @Test("Flexible weekly quotas count distinct logged days, including a partial log")
    func weeklyQuota() throws {
        let habit = makeHabit(frequency: .daysPerWeek(3), type: .timer(targetSeconds: 600))
        let records = [
            log(habit, offset: -2, value: 600),
            log(habit, offset: 5, value: 600),
            log(habit, offset: 6, value: 600),
            log(habit, offset: 7, value: 100),
            log(habit, offset: 7, value: 200),
            log(habit, offset: 8, value: 0, note: "Rest"),
            log(habit, offset: 9, value: 600)
        ]
        let review = try makeReview([habit], records, today: 9)
        let result = try #require(review.habits.first)

        #expect(result.current.progress == .quota(logged: 2, target: 3))
        #expect(result.currentClosed.progress == .quota(logged: 1, target: 3))
        #expect(result.previous.progress == .quota(logged: 0, target: 3))
        #expect(result.current.entries.map(\.status) == [.partial, .notLogged, .met])
    }

    @Test("Only a scheduled elapsed negative-habit day earns a slip-free result")
    func negativeHabit() throws {
        let habit = makeHabit(frequency: .specificDays([.monday, .wednesday, .thursday]), type: .negative)
        let records = [log(habit, offset: 8), log(habit, offset: 9)]
        let review = try makeReview([habit], records, today: 10)
        let result = try #require(review.habits.first)

        #expect(result.current.entries.map(\.status) == [.met, .offSchedule, .missed, .open])
        #expect(result.current.progress == .scheduled(met: 1, partial: 0, missed: 1))
    }

    @Test("Effective start and archive bounds avoid phantom missed days")
    func trackingBounds() throws {
        var habit = makeHabit()
        habit.archivedAt = day(9)
        let review = try makeReview([habit], [log(habit, offset: 8)], today: 11)
        let result = try #require(review.habits.first)

        #expect(result.current.entries.map(\.day) == [day(8), day(9)])
        #expect(result.current.progress == .scheduled(met: 1, partial: 0, missed: 1))
        #expect(!result.previous.intersectsTracking)
    }

    @Test("Week and reset membership follow the user's logical rollover")
    func logicalRollover() throws {
        let boundary = DayBoundary(calendar: calendar, startHour: 4)
        let instant = TestCalendar.instant(calendar, 2026, 4, 20, 3)
        let habit = makeHabit()
        let review = try #require(WeeklyReview(
            habits: [habit], completions: [], logicalToday: boundary.startOfDay(for: instant), calendar: calendar,
            frequencyEvaluator: DefaultFrequencyEvaluator(calendar: calendar)
        ))
        let reset = TimeSinceReset(date: instant)
        let tracker = TimeSinceTracker(name: "Tracker", startedAt: day(0), resets: [reset])
        let trackerReview = WeeklyReview.TrackerReview(tracker: tracker, week: review.week, now: instant, dayBoundary: boundary)

        #expect(review.firstDay == day(0))
        #expect(review.today == day(6))
        #expect(trackerReview.resetsThisWeek == [reset])
    }

    @Test("A DST week keeps distinct day anchors even when midnight does not exist")
    func midnightDST() throws {
        let havana = TestCalendar.havana
        let habit = Habit(
            name: "Daily", frequency: .daily, type: .binary,
            createdAt: TestCalendar.instant(havana, 2026, 3, 1)
        )
        let review = try #require(WeeklyReview(
            habits: [habit], completions: [], logicalToday: TestCalendar.instant(havana, 2026, 3, 8, 12),
            calendar: havana, frequencyEvaluator: DefaultFrequencyEvaluator(calendar: havana)
        ))
        #expect(review.firstDay == TestCalendar.instant(havana, 2026, 3, 2))
        #expect(review.lastDay == TestCalendar.instant(havana, 2026, 3, 8, 1))
        #expect(review.habits.first?.current.entries.count == 7)
        #expect(review.habits.first?.current.entries.last?.day == review.lastDay)
    }

    @Test("Previous best comes from closed intervals and excludes future resets")
    func trackerIntervals() throws {
        let review = try makeReview([], [], today: 11)
        let bestEnd = TimeSinceReset(date: day(0))
        let latest = TimeSinceReset(date: day(7))
        let future = TimeSinceReset(date: day(12))
        let tracker = TimeSinceTracker(name: "Tracker", startedAt: day(-10), resets: [latest, future, bestEnd])
        let value = WeeklyReview.TrackerReview(
            tracker: tracker, week: review.week, now: day(11), dayBoundary: DayBoundary(calendar: calendar)
        )

        #expect(value.status.duration.days == 4)
        #expect(value.previousBest?.days == 10)
        #expect(value.previousBestEnd == bestEnd.date)
        #expect(value.resetsThisWeek == [latest])

        let surpassed = WeeklyReview.TrackerReview(
            tracker: tracker, week: review.week, now: day(25), dayBoundary: DayBoundary(calendar: calendar)
        )
        #expect(surpassed.status.duration.days == 13)
        #expect(surpassed.previousBest?.days == 10)

        let scheduled = WeeklyReview.TrackerReview(
            tracker: TimeSinceTracker(name: "Scheduled", startedAt: day(12)), week: review.week,
            now: day(11), dayBoundary: DayBoundary(calendar: calendar)
        )
        #expect(scheduled.status.isScheduled)
        #expect(scheduled.previousBest == nil)
        #expect(scheduled.resetsThisWeek.isEmpty)
    }

    private func makeReview(_ habits: [Habit], _ records: [Completion], today: Int) throws -> WeeklyReview {
        try #require(WeeklyReview(
            habits: habits, completions: records, logicalToday: day(today), calendar: calendar,
            frequencyEvaluator: DefaultFrequencyEvaluator(calendar: calendar)
        ))
    }

    private func day(_ offset: Int) -> Date {
        calendar.startOfDay(for: TestCalendar.day(offset))
    }

    private func makeHabit(frequency: Frequency = .daily, type: HabitType = .binary) -> Habit {
        Habit(name: "Habit", frequency: frequency, type: type, createdAt: day(-2))
    }

    private func log(_ habit: Habit, offset: Int, value: Double = 1, note: String? = nil) -> Completion {
        Completion(habitID: habit.id, date: day(offset), value: value, note: note)
    }
}
