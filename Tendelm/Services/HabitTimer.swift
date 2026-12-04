import Foundation
import SwiftData
import TendelmCore

/// All commands run synchronously on the main context. A command from
/// an older view can only affect the session it originally displayed.
@MainActor
struct HabitTimer {
    let dayBoundary: DayBoundary
    var saveContext: (ModelContext) throws -> Void = { try $0.save() }

    enum Failure: Error {
        case unavailable
        case invalidDuration
    }

    func start(for habit: HabitRecord, at date: Date, in context: ModelContext) throws {
        try requireTimer(habit)
        guard habit.timerSession == nil else { throw Failure.unavailable }
        try setSession(HabitTimerSession(startedAt: date), for: habit, in: context)
    }

    func stop(_ id: UUID, for habit: HabitRecord, at date: Date, in context: ModelContext) throws -> HabitTimerSession {
        let session = try currentSession(id, for: habit)
        guard session.end == nil else { throw Failure.unavailable }
        let stopped = session.stopped(at: date, dayBoundary: dayBoundary)
        try setSession(stopped, for: habit, in: context)
        return stopped
    }

    func discard(_ id: UUID, for habit: HabitRecord, in context: ModelContext) throws {
        _ = try currentSession(id, for: habit)
        try setSession(nil, for: habit, in: context)
    }

    func save(
        _ id: UUID, seconds: Int, for habit: HabitRecord, in context: ModelContext
    ) throws -> (before: Double, after: Double) {
        let session = try currentSession(id, for: habit)
        guard let end = session.end else { throw Failure.unavailable }
        guard seconds > 0 else { throw Failure.invalidDuration }

        let logger = CompletionLogger(calendar: dayBoundary.calendar)
        let before = logger.value(for: habit, on: end.loggingInstant)
        let after = before + TimeInterval(seconds)
        guard after > before, after < Double(Int.max) else { throw Failure.invalidDuration }
        // The daily total and the pending timer are committed together.
        // A second tap or a relaunch after saving cannot apply it again.
        return try logger.saveChanges(for: habit, on: end.loggingInstant, in: context, saveContext: saveContext) {
            logger.logTimerSession(for: habit, seconds: after, on: end.loggingInstant, in: context)
            habit.timerSession = nil
            return (before, after)
        }
    }

    private func currentSession(_ id: UUID, for habit: HabitRecord) throws -> HabitTimerSession {
        try requireTimer(habit)
        guard let session = habit.timerSession, session.id == id else { throw Failure.unavailable }
        return session
    }

    private func requireTimer(_ habit: HabitRecord) throws {
        guard !habit.isDeleted, habit.archivedAt == nil, case .timer = habit.type else {
            throw Failure.unavailable
        }
    }

    private func setSession(_ session: HabitTimerSession?, for habit: HabitRecord, in context: ModelContext) throws {
        if context.hasChanges { try saveContext(context) }
        let previous = habit.timerSession
        habit.timerSession = session
        do {
            try saveContext(context)
        } catch {
            habit.timerSession = previous
            context.rollback()
            throw error
        }
    }
}
