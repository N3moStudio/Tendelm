import Foundation

nonisolated public struct HabitTimerSession: Codable, Equatable, Identifiable, Sendable {
    public struct End: Codable, Equatable, Sendable {
        public let stoppedAt: Date
        public let loggingInstant: Date
    }

    public let id: UUID
    public let startedAt: Date
    public private(set) var end: End?

    public init(startedAt: Date) {
        self.id = UUID()
        self.startedAt = startedAt
    }

    public func stopped(at date: Date, dayBoundary: DayBoundary) -> Self {
        var session = self
        session.end = End(stoppedAt: date, loggingInstant: dayBoundary.loggingInstant(for: date))
        return session
    }

    public func elapsedSeconds(at date: Date) -> Int {
        let elapsed = (end?.stoppedAt ?? date).timeIntervalSince(startedAt)
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return Int(exactly: elapsed.rounded(.down)) ?? Int.max
    }
}
