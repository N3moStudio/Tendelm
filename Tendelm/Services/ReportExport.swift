import Foundation
import TendelmCore

nonisolated struct ReportExport: Encodable, Sendable {
    enum Range: Int, CaseIterable, Sendable {
        case week = 7
        case month = 30
        case quarter = 90
    }

    struct HabitSource: Sendable {
        let habit: Habit
        let completions: [Completion]
    }

    struct HabitHistory: Encodable, Sendable {
        struct Entry: Encodable, Sendable {
            let day: String
            let value: Double
            let note: String?
        }

        let name: String
        let type: HabitType
        let frequency: Frequency
        let archived: Bool
        let daysWithActivity: Int
        let daysMeetingTarget: Int?
        let totalValue: Double?
        let entries: [Entry]

        fileprivate init(
            source: HabitSource,
            start: Date,
            end: Date,
            calendar: Calendar,
            dayFormatter: DateFormatter,
            includeNotes: Bool
        ) {
            let habit = source.habit
            name = habit.name
            type = habit.type
            frequency = habit.frequency
            archived = habit.archivedAt != nil
            let records = source.completions.filter { completion in
                guard completion.habitID == habit.id else { return false }
                let day = calendar.startOfDay(for: completion.date)
                return day >= start && day <= end
            }.sorted {
                $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date
            }

            // A note-only row would reveal the existence of an excluded note.
            entries = records.compactMap { record in
                if !includeNotes, record.value == 0, record.note != nil { return nil }
                let note = includeNotes ? record.note : nil
                return Entry(day: dayFormatter.string(from: record.date), value: record.value, note: note)
            }

            let activity = records.filter { $0.value.isFinite && $0.value > 0 }
            let activeDays = Dictionary(grouping: activity) { calendar.startOfDay(for: $0.date) }
            daysWithActivity = activeDays.count
            switch habit.type {
            case .binary, .negative:
                daysMeetingTarget = nil
                totalValue = nil
            case .counter, .timer:
                daysMeetingTarget = activeDays.values.count { dayEntries in
                    DailyValue.compute(for: habit, completionsOnDay: dayEntries) == 1
                }
                totalValue = activity.reduce(0) { $0 + $1.value }
            }
        }

        fileprivate var summary: String {
            let label = archived ? "\(ReportExport.singleLine(name)) (archived)" : ReportExport.singleLine(name)
            let savedEntries = ReportExport.quantity(entries.count, singular: "saved entry", plural: "saved entries")
            let days = ReportExport.quantity(daysWithActivity, singular: "day", plural: "days")
            switch type {
            case .binary:
                return "- \(label) — completed on \(days) (\(savedEntries))."
            case .negative:
                return "- \(label) — a marked occurrence on \(days) (\(savedEntries))."
            case .counter(let target), .timer(let target):
                let unit = if case .timer = type { "seconds" } else { "units" }
                let targetDays = ReportExport.quantity(daysMeetingTarget ?? 0, singular: "day", plural: "days")
                return "- \(label) — logged progress on \(days) and met its target of \(target.formatted()) \(unit) on \(targetDays) (\(savedEntries))."
            }
        }
    }

    struct TrackerHistory: Encodable, Sendable {
        struct Baseline: Encodable, Sendable {
            enum Kind: String, Encodable, Sendable {
                case initialStart, priorReset
            }

            let kind: Kind
            let timestamp: Date
        }

        struct Reset: Encodable, Sendable {
            let timestamp: Date
            let elapsedSecondsSincePreviousStart: Int
        }

        let name: String
        let baseline: Baseline
        let resets: [Reset]
        let currentElapsedSeconds: Int?

        fileprivate init(tracker: TimeSinceTracker, start: Date, now: Date) {
            name = tracker.name
            let orderedResets = tracker.orderedResets
            if let priorReset = orderedResets.last(where: { $0.date < start && $0.date <= now }) {
                baseline = Baseline(kind: .priorReset, timestamp: priorReset.date)
            } else {
                baseline = Baseline(kind: .initialStart, timestamp: tracker.startedAt)
            }

            var previousStart = baseline.timestamp
            var reportedResets: [Reset] = []
            for reset in orderedResets where reset.date >= start && reset.date <= now {
                reportedResets.append(Reset(
                    timestamp: reset.date,
                    elapsedSecondsSincePreviousStart: ElapsedDuration(from: previousStart, to: reset.date).totalSeconds
                ))
                previousStart = reset.date
            }
            resets = reportedResets
            currentElapsedSeconds = previousStart <= now ? ElapsedDuration(from: previousStart, to: now).totalSeconds : nil
        }

        fileprivate var summary: String {
            let label = ReportExport.singleLine(name)
            if let elapsed = currentElapsedSeconds {
                let resets = ReportExport.quantity(resets.count, singular: "reset", plural: "resets")
                let days = ReportExport.quantity(elapsed / 86_400, singular: "day", plural: "days")
                let hours = ReportExport.quantity(elapsed % 86_400 / 3_600, singular: "hour", plural: "hours")
                let minutes = ReportExport.quantity(elapsed % 3_600 / 60, singular: "minute", plural: "minutes")
                return "- \(label) — \(resets). Current interval is \(days), \(hours), \(minutes)."
            }
            return "- \(label) — scheduled to start at \(ReportExport.timestamp(baseline.timestamp))."
        }
    }

    let rangeDays: Int
    let startDay: String
    let endDay: String
    let rangeStart: Date
    let generatedAt: Date
    let timeZone: String
    let dayStartHour: Int
    let notesIncluded: Bool
    let habits: [HabitHistory]
    let trackers: [TrackerHistory]

    init(
        range: Range,
        includeNotes: Bool = false,
        habits: [HabitSource],
        trackers: [TimeSinceTracker],
        now: Date,
        dayBoundary: DayBoundary
    ) {
        let calendar = dayBoundary.calendar
        let end = dayBoundary.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: 1 - range.rawValue, to: end) ?? end
        let start = calendar.startOfDay(for: first)
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"

        rangeDays = range.rawValue
        startDay = dayFormatter.string(from: start)
        endDay = dayFormatter.string(from: end)
        let firstRollover = dayBoundary.rollover(into: start)
        rangeStart = firstRollover
        generatedAt = now
        timeZone = calendar.timeZone.identifier
        dayStartHour = dayBoundary.startHour
        notesIncluded = includeNotes
        self.habits = habits.map { source in
            HabitHistory(
                source: source, start: start, end: end, calendar: calendar,
                dayFormatter: dayFormatter, includeNotes: includeNotes
            )
        }
        self.trackers = trackers.map { TrackerHistory(tracker: $0, start: firstRollover, now: now) }
    }

    var filename: String { "tendelm-report-\(startDay)-to-\(endDay).txt" }

    func text() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.timestamp(date))
        }
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let data = try encoder.encode(self)
        let details = String(decoding: data, as: UTF8.self)

        var lines = [
            "Tendelm report",
            "\(startDay) through \(endDay) inclusive (\(rangeDays) days, \(timeZone))",
            notesIncluded ? "Personal notes included." : "Personal notes excluded.",
        ]
        if !habits.isEmpty { lines += ["", "Habit summary"] + habits.map(\.summary) }
        if !trackers.isEmpty { lines += ["", "Time-since summary"] + trackers.map(\.summary) }
        lines += [
            "", "Underlying entries (JSON)",
            "Habit days use the saved local day. Positive values on habits you are avoiding record an occurrence. Timer values are seconds.",
            "Tracker timestamps are UTC. The baseline is the initial start or the last reset before the range.",
            "", details, "",
        ]
        return lines.joined(separator: "\n")
    }

    fileprivate static func timestamp(_ date: Date) -> String {
        Date.ISO8601FormatStyle()
            .year().month().day()
            .time(includingFractionalSeconds: true)
            .timeZone(separator: .omitted)
            .format(date)
    }

    fileprivate static func singleLine(_ string: String) -> String {
        string.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    fileprivate static func quantity(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }
}

enum ReportExportFileWriter {
    @concurrent
    nonisolated static func write(
        range: ReportExport.Range,
        includeNotes: Bool,
        habits: [ReportExport.HabitSource],
        trackers: [TimeSinceTracker],
        now: Date,
        dayBoundary: DayBoundary
    ) async throws -> URL {
        try Task.checkCancellation()
        let report = ReportExport(
            range: range, includeNotes: includeNotes, habits: habits,
            trackers: trackers, now: now, dayBoundary: dayBoundary
        )
        let text = try report.text()
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = directory.appendingPathComponent(report.filename)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            try Task.checkCancellation()
            return url
        } catch {
            removeTemporaryReport(at: url)
            throw error
        }
    }

    nonisolated static func removeTemporaryReport(at url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
