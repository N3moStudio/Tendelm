import Foundation
import TendelmCore
import Testing
@testable import Tendelm

@Suite("Share report")
struct ReportExportTests {
    @Test("The date range includes exactly the requested number of logical days", arguments: ReportExport.Range.allCases)
    func selectedRange(_ range: ReportExport.Range) {
        let report = ReportExport(
            range: range, habits: [], trackers: [], now: TestCalendar.referenceDate,
            dayBoundary: DayBoundary(calendar: TestCalendar.utc)
        )
        let expectedStart: String
        switch range {
        case .week: expectedStart = "2026-04-07"
        case .month: expectedStart = "2026-03-15"
        case .quarter: expectedStart = "2026-01-14"
        }
        #expect(report.rangeDays == range.rawValue)
        #expect(report.startDay == expectedStart)
        #expect(report.endDay == "2026-04-13")
        #expect(report.filename == "tendelm-report-\(expectedStart)-to-2026-04-13.txt")
    }

    @Test("Default reporting omits notes and entries that only hold a note")
    func notesRequireOptIn() throws {
        let habit = Habit(name: "Water", frequency: .daily, type: .counter(target: 8), createdAt: TestCalendar.day(-10))
        let noteOnly = Completion(habitID: habit.id, date: TestCalendar.day(-2), value: 0, note: "Note-only private words")
        let active = Completion(habitID: habit.id, date: TestCalendar.day(-1), value: 8, note: "Private note\nSecond line")
        let partial = Completion(habitID: habit.id, date: TestCalendar.day(0), value: 4)
        let unrelated = Completion(habitID: UUID(), date: TestCalendar.day(0), value: 100, note: "Unrelated private words")
        let sources = [ReportExport.HabitSource(habit: habit, completions: [partial, unrelated, active, noteOnly])]
        let boundary = DayBoundary(calendar: TestCalendar.utc)
        let defaultReport = ReportExport(
            range: .week, habits: sources, trackers: [], now: TestCalendar.referenceDate, dayBoundary: boundary
        )
        let defaultHabit = try #require(defaultReport.habits.first)
        let defaultText = try defaultReport.text()
        #expect(defaultHabit.entries.map(\.value) == [8, 4])
        #expect(defaultHabit.entries.allSatisfy { $0.note == nil })
        #expect(defaultHabit.daysWithActivity == 2)
        #expect(defaultHabit.daysMeetingTarget == 1)
        #expect(defaultHabit.totalValue == 12)
        #expect(defaultText.contains("Personal notes excluded."))
        #expect(!defaultText.contains("Private note"))
        #expect(!defaultText.contains("Note-only private words"))
        #expect(!defaultText.contains("\"note\""))

        let optedInReport = ReportExport(
            range: .week, includeNotes: true, habits: sources, trackers: [],
            now: TestCalendar.referenceDate, dayBoundary: boundary
        )
        let optedInHabit = try #require(optedInReport.habits.first)
        let optedInText = try optedInReport.text()
        #expect(optedInHabit.entries.map(\.value) == [0, 8, 4])
        #expect(optedInHabit.entries.map(\.note) == ["Note-only private words", "Private note\nSecond line", nil])
        #expect(optedInHabit.daysWithActivity == 2)
        #expect(optedInText.contains("Personal notes included."))
        #expect(optedInText.contains("Private note\\nSecond line"))
        #expect(!optedInText.contains("Unrelated private words"))
    }

    @Test("Habit entries use their saved dates and tracker resets use the actual rollover instant")
    func boundariesAndBaselineAcrossDST() throws {
        let paris = TestCalendar.paris
        let now = TestCalendar.instant(paris, 2026, 4, 3, 2)
        let windowStart = TestCalendar.instant(paris, 2026, 3, 27, 4)
        let firstHabitDay = TestCalendar.instant(paris, 2026, 3, 27, 1)
        let finalHabitDay = TestCalendar.instant(paris, 2026, 4, 2, 1)
        let baseline = windowStart.addingTimeInterval(-1)
        let tracker = TimeSinceTracker(
            name: "Evening scrolling", startedAt: windowStart.addingTimeInterval(-86_400),
            resets: [now.addingTimeInterval(1), now, windowStart, baseline, baseline.addingTimeInterval(-3_600)]
                .map { TimeSinceReset(date: $0) }
        )
        let habit = Habit(name: "Reading", frequency: .daily, type: .binary, createdAt: firstHabitDay)
        let completions = [firstHabitDay.addingTimeInterval(-86_400), firstHabitDay, finalHabitDay, now]
            .map { Completion(habitID: habit.id, date: $0) }
        let report = ReportExport(
            range: .week, habits: [.init(habit: habit, completions: completions)], trackers: [tracker],
            now: now, dayBoundary: DayBoundary(calendar: paris, startHour: 4)
        )
        let history = try #require(report.trackers.first)
        #expect(report.startDay == "2026-03-27")
        #expect(report.endDay == "2026-04-02")
        #expect(report.rangeStart == windowStart)
        #expect(report.habits.first?.entries.map(\.day) == ["2026-03-27", "2026-04-02"])
        #expect(history.baseline.kind == .priorReset)
        #expect(history.baseline.timestamp == baseline)
        #expect(history.resets.map(\.timestamp) == [windowStart, now])
        #expect(history.resets.map(\.elapsedSecondsSincePreviousStart) == [1, Int(now.timeIntervalSince(windowStart))])
        #expect(history.currentElapsedSeconds == 0)
    }

    @Test("A scheduled tracker has a baseline and no elapsed time")
    func scheduledTracker() throws {
        let now = TestCalendar.referenceDate
        let future = now.addingTimeInterval(300)
        let report = ReportExport(
            range: .week, habits: [], trackers: [TimeSinceTracker(name: "New start", startedAt: future)],
            now: now, dayBoundary: DayBoundary(calendar: TestCalendar.utc)
        )
        let tracker = try #require(report.trackers.first)
        #expect(tracker.baseline.kind == .initialStart)
        #expect(tracker.baseline.timestamp == future)
        #expect(tracker.resets.isEmpty)
        #expect(tracker.currentElapsedSeconds == nil)
    }

    @Test("Writes a shareable text file with a readable summary and parseable entries")
    func textFile() async throws {
        let url = try await ReportExportFileWriter.write(
            range: .week, includeNotes: false, habits: [],
            trackers: [TimeSinceTracker(name: "Evening scrolling", startedAt: TestCalendar.day(-3))],
            now: TestCalendar.referenceDate, dayBoundary: DayBoundary(calendar: TestCalendar.utc)
        )
        defer { ReportExportFileWriter.removeTemporaryReport(at: url) }
        #expect(url.pathExtension == "txt")
        let report = try String(contentsOf: url, encoding: .utf8)
        #expect(report.hasPrefix("Tendelm report\n"))
        #expect(report.contains("Time-since summary\n- Evening scrolling"))
        let detailsStart = try #require(report.range(of: "\n\n{\n"))
        let details = Data(report[detailsStart.lowerBound...].utf8)
        let json = try #require(JSONSerialization.jsonObject(with: details) as? [String: Any])
        let trackers = try #require(json["trackers"] as? [[String: Any]])
        #expect(json["rangeDays"] as? Int == 7)
        let timestamp = try #require(json["generatedAt"] as? String)
        #expect(timestamp.hasPrefix("2026-04-13T12:00:00."))
        #expect(timestamp.hasSuffix("Z"))
        #expect(trackers.first?["name"] as? String == "Evening scrolling")
        #expect(trackers.first?["currentElapsedSeconds"] as? Int == 259_200)
    }
}
