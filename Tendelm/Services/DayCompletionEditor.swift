import Foundation
import SwiftData
import TendelmCore

/// The day-edit popover's mutation path, shared by the detail
/// calendar and the Overview matrix. One method per popover
/// callback; each applies the change through `CompletionToggler` /
/// `CompletionLogger`, saves, and runs the app's post-mutation
/// postamble (`WidgetReloader`), so a screen that presents the
/// popover has nothing left to do but feed the returned `Change`
/// into its haptic.
///
/// The caller resolves `habit` from the `@Query` its screen renders
/// from and passes the live record in. The editor never fetches: a fetch between a view's
/// tracked read and the mutation leaves the view un-notified on
/// value-only saves (issue #80, `ObservationAfterFetchTests`).
@MainActor
struct DayCompletionEditor {
    /// What a mutation moved the day's value from and to. `after` is
    /// derived from the mutation rather than read back, because a
    /// just-deleted record can still answer until the save lands.
    nonisolated struct Change: Equatable, Sendable {
        let before: Double
        let after: Double
    }

    let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    private var logger: CompletionLogger { CompletionLogger(calendar: calendar) }

    enum EditError: Error {
        case habitUnavailable
    }

    /// Binary / negative: flips the day between done and not done.
    @discardableResult
    func toggle(for habit: HabitRecord, on day: Date, in context: ModelContext) throws -> Change {
        try change(for: habit, on: day, in: context) {
            let result = CompletionToggler(calendar: calendar).toggleToday(for: habit, on: day, in: context)
            return result == .completed ? 1 : 0
        }
    }

    /// Counter: sets the day's count. A non-positive value clears the day.
    @discardableResult
    func setCounter(_ value: Double, for habit: HabitRecord, on day: Date, in context: ModelContext) throws -> Change {
        try change(for: habit, on: day, in: context) {
            logger.setCounter(for: habit, on: day, to: value, in: context)
            return max(0, value)
        }
    }

    /// Timer: a duration stepped down to zero clears the day.
    @discardableResult
    func setTimerSeconds(
        _ seconds: TimeInterval, for habit: HabitRecord, on day: Date, in context: ModelContext
    ) throws -> Change {
        guard seconds > 0 else { return try clear(for: habit, on: day, in: context) }
        return try change(for: habit, on: day, in: context) {
            logger.logTimerSession(for: habit, seconds: seconds, on: day, in: context)
            return seconds
        }
    }

    /// Deletes the day's record or zeroes it to preserve a note.
    @discardableResult
    func clear(for habit: HabitRecord, on day: Date, in context: ModelContext) throws -> Change {
        try change(for: habit, on: day, in: context) {
            logger.clear(for: habit, on: day, in: context)
            return 0
        }
    }

    func setNote(_ note: String?, for habit: HabitRecord, on day: Date, in context: ModelContext) throws {
        try logger.saveChanges(for: habit, on: day, in: context) {
            logger.setNote(for: habit, on: day, to: note, in: context)
        }
    }

    private func change(
        for habit: HabitRecord, on day: Date, in context: ModelContext, _ mutate: () -> Double
    ) throws -> Change {
        let before = logger.value(for: habit, on: day)
        return try logger.saveChanges(for: habit, on: day, in: context) {
            Change(before: before, after: mutate())
        }
    }
}
