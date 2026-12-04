import Dispatch
import Foundation
import XCTest
import TendelmCore
@testable import Tendelm

final class OverviewDataPerformanceTests: XCTestCase {
    private typealias Snapshot = (habit: Habit, completions: [Completion])
    private typealias Metrics = (streak: Int, scorePercent: Int)
    private typealias Result = (rows: [MatrixRow], metrics: [UUID: Metrics])

    @MainActor
    func testProfileOverviewData() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Havana"))
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 12)))
        let original = OverviewPerformanceFixture.snapshots(now: today, calendar: calendar)
        let changed = editLatestValue(in: original, increment: 1)
        let window = days(endingAt: today, count: 30, calendar: calendar)
        let frequency = DefaultFrequencyEvaluator(calendar: calendar)
        let streak = DefaultStreakCalculator(calendar: calendar)
        let score = DefaultHabitScoreCalculator(calendar: calendar)

        func reference(_ snapshots: [Snapshot], window: [Date], asOf: Date, calendar: Calendar,
                       frequency: any FrequencyEvaluating, streak: any StreakCalculating,
                       score: any HabitScoreCalculating) -> Result {
            let rows = OverviewMatrix.compute(
                habits: snapshots.map(\.habit),
                completions: snapshots.flatMap(\.completions),
                days: window, today: calendar.startOfDay(for: asOf), calendar: calendar,
                frequencyEvaluator: frequency, showsRecordedActivity: true
            )
            let metrics = Dictionary(uniqueKeysWithValues: snapshots.map { habit, completions in
                let currentStreak = streak.current(for: habit, completions: completions, asOf: asOf)
                let fraction = score.currentScore(for: habit, completions: completions, asOf: asOf)
                return (habit.id, (streak: currentStreak, scorePercent: Int((fraction * 100).rounded())))
            })
            return (rows, metrics)
        }

        func baseline(_ snapshots: [Snapshot]) -> Result {
            reference(snapshots, window: window, asOf: today, calendar: calendar,
                      frequency: frequency, streak: streak, score: score)
        }

        let expectedOriginal = baseline(original)
        let expectedChanged = baseline(changed)
        XCTAssertNotEqual(expectedOriginal.rows[0].days, expectedChanged.rows[0].days)
        var samples: [String: [Double]] = [:]
        for _ in 0..<5 {
            #if TENDELM_PROFILE_CANDIDATE
            let history = OverviewHistory()
            #endif
            func prepared(_ snapshots: [Snapshot]) -> Result {
                #if TENDELM_PROFILE_CANDIDATE
                history.prepare(
                    snapshots, days: window, asOf: today, calendar: calendar,
                    frequencyEvaluator: frequency, streakCalculator: streak, scoreCalculator: score
                )
                #else
                baseline(snapshots)
                #endif
            }
            for (name, snapshots, expected) in [
                ("prepare_first_render_ms", original, expectedOriginal),
                ("prepare_unchanged_render_ms", original, expectedOriginal),
                ("prepare_after_value_edit_ms", changed, expectedChanged),
            ] {
                let start = DispatchTime.now().uptimeNanoseconds
                let actual = prepared(snapshots)
                samples[name, default: []].append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                assertEqual(actual, expected)
            }
        }

        #if TENDELM_PROFILE_CANDIDATE
        let history = OverviewHistory()
        func check(_ snapshots: [Snapshot], window: [Date], asOf: Date, cal: Calendar,
                   due: any FrequencyEvaluating, score: any HabitScoreCalculating) {
            let currentStreak = DefaultStreakCalculator(calendar: cal)
            let actual = history.prepare(
                snapshots, days: window, asOf: asOf, calendar: cal,
                frequencyEvaluator: due, streakCalculator: currentStreak, scoreCalculator: score
            )
            assertEqual(actual, reference(snapshots, window: window, asOf: asOf, calendar: cal,
                                          frequency: due, streak: currentStreak, score: score))
        }

        // Keep the verification scenarios small and isolate each invalidation.
        var editable = [original[0]]
        editable[0].completions = Array(editable[0].completions.suffix(50))
        check(editable, window: window, asOf: today, cal: calendar, due: frequency, score: score)
        editable[0].habit.name = "Renamed profile habit"
        editable[0].habit.color = .red
        editable[0].completions[0].note = "Edited note"
        check(editable, window: window, asOf: today, cal: calendar, due: frequency, score: score)
        editable[0].completions.removeLast()
        check(editable, window: window, asOf: today, cal: calendar, due: frequency, score: score)
        editable[0].habit.frequency = .daysPerWeek(3)
        editable[0].habit.type = .counter(target: 2)
        check(editable, window: window, asOf: today, cal: calendar, due: frequency, score: score)
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let nextWindow = days(endingAt: tomorrow, count: 30, calendar: calendar)
        check(editable, window: nextWindow, asOf: tomorrow, cal: calendar, due: frequency, score: score)
        let weekWindow = days(endingAt: tomorrow, count: 7, calendar: calendar)
        check(editable, window: weekWindow, asOf: tomorrow, cal: calendar, due: frequency, score: score)
        calendar.firstWeekday = 2
        check(editable, window: weekWindow, asOf: tomorrow, cal: calendar,
              due: DefaultFrequencyEvaluator(calendar: calendar), score: DefaultHabitScoreCalculator(alpha: 0.2, calendar: calendar))
        check(editable, window: weekWindow, asOf: tomorrow, cal: calendar,
              due: NeverDue(), score: DefaultHabitScoreCalculator(calendar: calendar))
        check([], window: weekWindow, asOf: tomorrow, cal: calendar, due: frequency, score: score)
        check(editable, window: weekWindow, asOf: tomorrow, cal: calendar, due: frequency, score: score)
        #endif

        let data = try JSONEncoder().encode(samples)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "overview-data-performance.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("TENDELM_OVERVIEW_DATA \(String(decoding: data, as: UTF8.self))")
    }

    private func days(endingAt today: Date, count: Int, calendar: Calendar) -> [Date] {
        (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
    }

    private func editLatestValue(in snapshots: [Snapshot], increment: Double) -> [Snapshot] {
        var copy = snapshots
        let last = copy[0].completions.count - 1
        copy[0].completions[last].value += increment
        return copy
    }

    private func assertEqual(_ actual: Result, _ expected: Result, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.rows, expected.rows, file: file, line: line)
        XCTAssertEqual(actual.rows.map(\.habit.name), expected.rows.map(\.habit.name), file: file, line: line)
        XCTAssertEqual(actual.rows.map(\.habit.color), expected.rows.map(\.habit.color), file: file, line: line)
        XCTAssertEqual(actual.metrics.mapValues { $0.streak }, expected.metrics.mapValues { $0.streak }, file: file, line: line)
        XCTAssertEqual(actual.metrics.mapValues { $0.scorePercent }, expected.metrics.mapValues { $0.scorePercent }, file: file, line: line)
    }

    private struct NeverDue: FrequencyEvaluating {
        func isDue(habit: Habit, on date: Date, completions: [Completion]) -> Bool { false }
        func isOutstanding(habit: Habit, on date: Date, completions: [Completion]) -> Bool { false }
    }
}
