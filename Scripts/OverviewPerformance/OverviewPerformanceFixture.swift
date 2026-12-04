#if DEBUG
import Foundation
import SwiftData
import TendelmCore

/// Temporary simulator fixture. The profiling script adds it to both builds.
@MainActor
enum OverviewPerformanceFixture {
    static let firstHabitID = UUID(uuidString: "F70A56A4-5F08-4C13-8D75-695E87660663")!
    static let historyDays = 3 * 365 + 1

    static func snapshots(now: Date, calendar: Calendar) -> [(habit: Habit, completions: [Completion])] {
        let today = calendar.startOfDay(for: now)
        let days = (0..<historyDays).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today).map { calendar.startOfDay(for: $0) }
        }
        let schedules: [(HabitType, Frequency)] = [
            (.counter(target: 10), .daily),
            (.binary, .daily),
            (.timer(targetSeconds: 1200), .specificDays([.monday, .wednesday, .friday])),
            (.negative, .daily),
            (.counter(target: 10), .everyNDays(2)),
            (.binary, .everyNDays(3)),
            (.timer(targetSeconds: 1200), .daysPerWeek(3)),
            (.binary, .daysPerWeek(4)),
        ]
        return schedules.enumerated().map { index, schedule in
            let habit = Habit(
                id: index == 0 ? firstHabitID : UUID(),
                name: "Overview profile \(index + 1)",
                frequency: schedule.1,
                type: schedule.0,
                createdAt: days[0],
                sortOrder: index
            )
            var completions: [Completion] = []
            for (dayIndex, day) in days.enumerated() {
                let offset = days.count - 1 - dayIndex
                if index == 0 && offset == 0 {
                    completions.append(Completion(habitID: habit.id, date: day, value: 1))
                } else if (offset + index) % (index == 3 ? 8 : 3) == 0 {
                    let value: Double
                    switch habit.type {
                    case .counter: value = Double((offset % 12) + 1)
                    case .timer: value = Double((offset % 12 + 1) * 120)
                    case .binary, .negative: value = 1
                    }
                    completions.append(Completion(habitID: habit.id, date: day, value: value))
                } else if (offset + index) % 41 == 0 {
                    completions.append(Completion(habitID: habit.id, date: day, value: 0, note: "Profile note"))
                }
            }
            return (habit, completions)
        }
    }

    static func seed(in context: ModelContext) throws {
        for (habit, history) in snapshots(now: .now, calendar: .current) {
            let record = HabitRecord(
                id: habit.id,
                name: habit.name,
                frequency: habit.frequency,
                type: habit.type,
                createdAt: habit.createdAt,
                sortOrder: habit.sortOrder
            )
            context.insert(record)
            for completion in history {
                context.insert(CompletionRecord(
                    id: completion.id, date: completion.date, value: completion.value,
                    note: completion.note, habit: record
                ))
            }
        }
        try context.save()
    }
}
#endif
