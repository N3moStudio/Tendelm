import Foundation
import SwiftData
import Testing
@testable import Tendelm
import TendelmCore

@Suite("Habit timer")
@MainActor
struct HabitTimerTests {
    private let calendar = TestCalendar.utc
    private let startedAt = TestCalendar.day(0).addingTimeInterval(23 * 3_600)

    private func makeStore(at url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: TendelmSchemaV8.self)
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, migrationPlan: TendelmMigrationPlan.self, configurations: configuration)
            .usingExplicitTestSaves()
    }

    private func makeTimerHabit(in context: ModelContext) throws -> HabitRecord {
        let habit = HabitRecord(name: "Read", type: .timer(targetSeconds: 1_800), createdAt: startedAt)
        context.insert(habit)
        try context.save()
        return habit
    }

    @Test("V7 data, the running timer, its review, and the saved result survive reopening the store")
    func migrateAndRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("timer.sqlite")
        let habitID = UUID()
        let completionID = UUID()
        let trackerID = UUID()
        let boundary = DayBoundary(calendar: calendar, startHour: 4)
        let timer = HabitTimer(dayBoundary: boundary)
        let stoppedAt = startedAt.addingTimeInterval(2 * 3_600 + 45)
        let logger = CompletionLogger(calendar: calendar)

        do {
            let schema = Schema(versionedSchema: TendelmSchemaV7.self)
            let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let old = try ModelContainer(for: schema, configurations: configuration)
                .usingExplicitTestSaves()
            let context = old.mainContext
            let habit = TendelmSchemaV5.HabitRecord(
                id: habitID, name: "Read", type: .timer(targetSeconds: 1_800), sortOrder: 7
            )
            context.insert(habit)
            context.insert(TendelmSchemaV5.CompletionRecord(
                id: completionID, date: startedAt, value: 300, note: "First session", habit: habit
            ))
            context.insert(TimeSinceRecord(id: trackerID, name: "Independent tracker", startedAt: startedAt))
            try context.save()
        }

        let sessionID: UUID
        do {
            let store = try makeStore(at: url)
            let habit = try #require(store.mainContext.fetch(FetchDescriptor<HabitRecord>()).first)
            #expect(habit.id == habitID)
            #expect(habit.sortOrder == 7)
            #expect(habit.timerSession == nil)
            #expect(try store.mainContext.fetch(FetchDescriptor<TimeSinceRecord>()).first?.id == trackerID)
            try timer.start(for: habit, at: startedAt, in: store.mainContext)
            sessionID = try #require(habit.timerSession).id
        }

        do {
            let store = try makeStore(at: url)
            let habit = try #require(store.mainContext.fetch(FetchDescriptor<HabitRecord>()).first)
            let running = try #require(habit.timerSession)
            #expect(running.id == sessionID)
            #expect(running.end == nil)
            #expect(running.elapsedSeconds(at: stoppedAt) == 7_245)
            #expect(logger.value(for: habit, on: startedAt) == 300)
            let stopped = try timer.stop(sessionID, for: habit, at: stoppedAt, in: store.mainContext)
            #expect(stopped.elapsedSeconds(at: stoppedAt.addingTimeInterval(86_400)) == 7_245)
            #expect(logger.value(for: habit, on: startedAt) == 300)
        }

        do {
            let store = try makeStore(at: url)
            let habit = try #require(store.mainContext.fetch(FetchDescriptor<HabitRecord>()).first)
            let pending = try #require(habit.timerSession)
            let end = try #require(pending.end)
            #expect(pending.id == sessionID)
            #expect(end.stoppedAt == stoppedAt)
            #expect(calendar.isDate(end.loggingInstant, inSameDayAs: startedAt))
            let corrected = try timer.save(sessionID, seconds: 125, for: habit, in: store.mainContext)
            #expect(corrected.before == 300)
            #expect(corrected.after == 425)
        }

        let reopened = try makeStore(at: url)
        let context = reopened.mainContext
        let habit = try #require(context.fetch(FetchDescriptor<HabitRecord>()).first)
        let completions = try context.fetch(FetchDescriptor<CompletionRecord>())
        #expect(habit.timerSession == nil)
        #expect(completions.count == 1)
        #expect(completions.first?.id == completionID)
        #expect(completions.first?.note == "First session")
        #expect(completions.first?.value == 425)
        #expect(throws: HabitTimer.Failure.self) {
            try timer.save(sessionID, seconds: 125, for: habit, in: context)
        }
        #expect(logger.value(for: habit, on: startedAt) == 425)
        #expect(logger.value(for: habit, on: stoppedAt) == 0)
    }

    @Test("A failed addition keeps the pending session and an exact retry saves once", arguments: [false, true])
    func retryAfterSaveFailure(existingCompletion: Bool) throws {
        struct SaveFailure: Error {}
        let store = try makeStore()
        let context = store.mainContext
        let habit = try makeTimerHabit(in: context)
        let timer = HabitTimer(dayBoundary: DayBoundary(calendar: calendar))
        let logger = CompletionLogger(calendar: calendar)
        let date = startedAt.addingTimeInterval(70)
        if existingCompletion {
            try logger.saveChanges(for: habit, on: date, in: context) {
                logger.logTimerSession(for: habit, seconds: 200, on: date, in: context)
            }
        }
        let previous = existingCompletion ? 200.0 : 0.0
        try timer.start(for: habit, at: startedAt, in: context)
        let id = try #require(habit.timerSession).id
        let stopped = try timer.stop(id, for: habit, at: date, in: context)
        let failing = HabitTimer(dayBoundary: timer.dayBoundary, saveContext: { _ in throw SaveFailure() })

        #expect(throws: SaveFailure.self) {
            try failing.save(id, seconds: 70, for: habit, in: context)
        }
        #expect(habit.timerSession == stopped)
        #expect(logger.value(for: habit, on: date) == previous)
        #expect(!context.hasChanges)

        try timer.save(id, seconds: 70, for: habit, in: context)
        let reader = ModelContext(store)
        let values = try reader.fetch(FetchDescriptor<CompletionRecord>())
        #expect(values.count == 1)
        #expect(values.first?.value == previous + 70)
    }

    @Test("Discard leaves the daily total and a stale action cannot save a later session")
    func discardAndRejectStaleAction() throws {
        let store = try makeStore()
        let context = store.mainContext
        let habit = try makeTimerHabit(in: context)
        let timer = HabitTimer(dayBoundary: DayBoundary(calendar: calendar))

        try timer.start(for: habit, at: startedAt, in: context)
        let first = try #require(habit.timerSession).id
        try timer.discard(first, for: habit, in: context)
        #expect(habit.timerSession == nil)

        try timer.start(for: habit, at: startedAt, in: context)
        let second = try #require(habit.timerSession).id
        _ = try timer.stop(second, for: habit, at: startedAt.addingTimeInterval(20), in: context)
        #expect(throws: HabitTimer.Failure.self) {
            try timer.save(first, seconds: 20, for: habit, in: context)
        }
        #expect(throws: HabitTimer.Failure.self) {
            try timer.save(second, seconds: 0, for: habit, in: context)
        }
        try timer.discard(second, for: habit, in: context)
        #expect(habit.timerSession == nil)
        #expect(try context.fetchCount(FetchDescriptor<CompletionRecord>()) == 0)
    }

    @Test("A session spanning a logical rollover belongs to its stop day")
    func stopDayStaysFixedDuringReview() throws {
        let store = try makeStore()
        let context = store.mainContext
        let habit = try makeTimerHabit(in: context)
        let otherHabit = try makeTimerHabit(in: context)
        let timer = HabitTimer(dayBoundary: DayBoundary(calendar: calendar, startHour: 4))
        let stoppedAt = startedAt.addingTimeInterval(6 * 3_600)
        try timer.start(for: habit, at: startedAt, in: context)
        try timer.start(for: otherHabit, at: startedAt, in: context)
        let id = try #require(habit.timerSession).id
        let otherSession = try #require(otherHabit.timerSession)
        _ = try timer.stop(id, for: habit, at: stoppedAt, in: context)

        let changedBoundary = HabitTimer(dayBoundary: DayBoundary(calendar: calendar, startHour: 6))
        _ = try changedBoundary.save(id, seconds: 6 * 3_600, for: habit, in: context)
        let logger = CompletionLogger(calendar: calendar)
        #expect(logger.value(for: habit, on: startedAt) == 0)
        #expect(logger.value(for: habit, on: stoppedAt) == 6 * 3_600)
        #expect(otherHabit.timerSession == otherSession)
        #expect(logger.value(for: otherHabit, on: stoppedAt) == 0)
    }

    @Test("Backups include recorded time and skip the unfinished timer")
    func backupCompatibility() throws {
        let store = try makeStore()
        let context = store.mainContext
        let habit = try makeTimerHabit(in: context)
        let timer = HabitTimer(dayBoundary: DayBoundary(calendar: calendar))
        try timer.start(for: habit, at: startedAt, in: context)
        let id = try #require(habit.timerSession).id
        _ = try timer.stop(id, for: habit, at: startedAt.addingTimeInterval(70), in: context)
        _ = try timer.save(id, seconds: 70, for: habit, in: context)
        try timer.start(for: habit, at: startedAt.addingTimeInterval(120), in: context)

        let exporter = DefaultBackupExporter()
        let importer = DefaultBackupImporter()
        let document = try exporter.export(from: context)
        let json = try importer.parse(data: exporter.encode(document))
        let csv = try CSVBackupCoder().decode(CSVBackupCoder().encode(document))
        for backup in [json, csv] {
            let restored = try makeStore()
            try importer.apply(backup, to: restored.mainContext)
            let records = try restored.mainContext.fetch(FetchDescriptor<HabitRecord>())
            let record = try #require(records.first)
            #expect(records.count == 1)
            #expect(record.name == habit.name)
            #expect(record.timerSession == nil)
            #expect(record.completions?.first?.value == 70)
        }
    }
}
