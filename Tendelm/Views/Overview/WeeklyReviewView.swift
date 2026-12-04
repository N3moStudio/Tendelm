import SwiftData
import SwiftUI
import TendelmCore

struct WeeklyReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.dayBoundary) private var dayBoundary
    @Environment(\.today) private var today
    @Environment(\.frequencyEvaluator) private var frequencyEvaluator
    @Environment(\.habitTheme) private var habitTheme
    @Environment(\.locale) private var locale
    @Query(sort: \HabitRecord.sortOrder) private var habitRecords: [HabitRecord]
    @Query(sort: \TimeSinceRecord.startedAt) private var trackerRecords: [TimeSinceRecord]

    var body: some View {
        let review = WeeklyReview(
            habits: habitRecords.map(\.snapshot),
            completions: habitRecords.flatMap { ($0.completions ?? []).compactMap(\.snapshot) },
            logicalToday: today,
            calendar: calendar,
            frequencyEvaluator: frequencyEvaluator
        )
        let trackers = ItemOrdering.trackers(trackerRecords.map(\.snapshot))

        NavigationStack {
            List {
                Section {
                    if let review {
                        Text(dateRange(for: review))
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text("The current week is unavailable.")
                    }
                    NavigationLink {
                        ReportExportView()
                    } label: {
                        Label("Share report", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("weeklyReview.shareReport")
                }
                .listRowBackground(Color.kadoBackgroundSecondary)

                if let review {
                    Section {
                        if review.habits.isEmpty {
                            Text("No habits in this review yet.")
                                .foregroundStyle(Color.kadoForegroundSecondary)
                        }
                        ForEach(review.habits) { habit in
                            NavigationLink {
                                WeeklyHabitReviewDetail(review: habit, today: review.today)
                            } label: {
                                habitRow(habit, today: review.today)
                            }
                            .accessibilityIdentifier("weeklyReview.habit.\(habit.id)")
                        }
                    } header: {
                        Text("Habits")
                    } footer: {
                        if review.habits.contains(where: { $0.currentClosed.intersectsTracking && $0.previous.intersectsTracking }) {
                            Text("Both weeks are compared through the same day of the week. Today’s activity appears separately.")
                        }
                    }
                    .listRowBackground(Color.kadoBackgroundSecondary)

                    if !trackers.isEmpty {
                        Section("Time since") {
                            ForEach(trackers) { tracker in
                                NavigationLink {
                                    WeeklyTrackerReviewContent(tracker: tracker, week: review.week, dayBoundary: dayBoundary) { value in
                                        WeeklyTrackerReviewDetail(review: value)
                                    }
                                } label: {
                                    WeeklyTrackerReviewContent(tracker: tracker, week: review.week, dayBoundary: dayBoundary) { value in
                                        trackerRow(value)
                                    }
                                }
                                .accessibilityIdentifier("weeklyReview.tracker.\(tracker.id)")
                            }
                        }
                        .listRowBackground(Color.kadoBackgroundSecondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.kadoBackground.ignoresSafeArea())
            .navigationTitle("This Week")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("weeklyReview.done")
                }
            }
            .accessibilityIdentifier("weeklyReview.list")
        }
    }

    private func dateRange(for review: WeeklyReview) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateTemplate = "MMMd"
        return formatter.string(from: review.firstDay, to: review.lastDay)
    }

    private func habitRow(_ review: WeeklyReview.HabitReview, today: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(review.habit.name).font(.headline)
            } icon: {
                Image(systemName: review.habit.icon)
                    .foregroundStyle(review.habit.color.color(in: habitTheme))
                    .accessibilityHidden(true)
            }
            WeeklyHabitProgress(week: review.current, type: review.habit.type)
                .font(.subheadline)
            if review.currentClosed.intersectsTracking, review.previous.intersectsTracking {
                let current = shortProgress(review.currentClosed.progress)
                let previous = shortProgress(review.previous.progress)
                Text("Through yesterday, \(current) this week · \(previous) last week")
                    .font(.footnote)
                    .foregroundStyle(Color.kadoForegroundSecondary)
            }
            if review.current.entries.contains(where: { $0.day == today && $0.status == .open }) {
                Text("Today is in progress")
                    .font(.footnote)
                    .foregroundStyle(Color.kadoForegroundSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func shortProgress(_ progress: WeeklyReview.Progress) -> String {
        switch progress {
        case .scheduled(let met, let partial, let missed):
            let due = met + partial + missed
            return due == 0 ? String(localized: "No days due") : String(localized: "\(met) of \(due)")
        case .quota(let logged, let target):
            return String(localized: "\(logged) of \(target)")
        }
    }

    private func trackerRow(_ review: WeeklyReview.TrackerReview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(review.tracker.name).font(.headline)
            } icon: {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(review.tracker.color.color(in: habitTheme))
                    .accessibilityHidden(true)
            }
            if review.status.isScheduled {
                Text("Scheduled start").font(.subheadline)
            } else {
                Text("\(weeklyDuration(review.status.duration, locale: locale)) current")
                    .font(.subheadline)
                    .monospacedDigit()
            }
            if let best = review.previousBest {
                Text("\(weeklyDuration(best, locale: locale)) previous best")
                    .font(.footnote)
                    .foregroundStyle(Color.kadoForegroundSecondary)
            } else {
                Text("No previous best yet")
                    .font(.footnote)
                    .foregroundStyle(Color.kadoForegroundSecondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct WeeklyHabitProgress: View {
    let week: WeeklyReview.HabitWeek
    let type: HabitType

    var body: some View {
        if !week.intersectsTracking {
            Text("No tracking days in this period")
        } else {
            switch week.progress {
            case .scheduled(let met, let partial, let missed):
                let due = met + partial + missed
                if due == 0 {
                    Text("No scheduled days to review yet")
                } else {
                    Text("\(met) of \(due) scheduled days met")
                }
            case .quota(let logged, let target):
                if type == .negative {
                    Text("\(logged) of \(target) slip-free days")
                } else {
                    Text("\(logged) of \(target) weekly days logged")
                }
            }
        }
    }
}

private struct WeeklyHabitReviewDetail: View {
    let review: WeeklyReview.HabitReview
    let today: Date

    var body: some View {
        List {
            Section("This week") {
                WeeklyHabitProgress(week: review.current, type: review.habit.type)
                if review.current.entries.isEmpty {
                    Text("No entries to review yet.")
                        .foregroundStyle(Color.kadoForegroundSecondary)
                }
                ForEach(review.current.entries) { entry in
                    entryRow(entry, isToday: entry.day == today)
                }
            }
            .listRowBackground(Color.kadoBackgroundSecondary)

            if review.previous.intersectsTracking || !review.previous.entries.isEmpty {
                Section("Comparison through yesterday") {
                    if review.currentClosed.intersectsTracking {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("This week").font(.headline)
                            WeeklyHabitProgress(week: review.currentClosed, type: review.habit.type)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last week").font(.headline)
                        WeeklyHabitProgress(week: review.previous, type: review.habit.type)
                    }
                    ForEach(review.previous.entries) { entry in
                        entryRow(entry, isToday: false)
                    }
                }
                .listRowBackground(Color.kadoBackgroundSecondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.kadoBackground.ignoresSafeArea())
        .navigationTitle(review.habit.name)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("weeklyReview.habitDetail")
    }

    private func entryRow(_ entry: WeeklyReview.DayEntry, isToday: Bool) -> some View {
        let records = entry.completions.sorted { $0.date < $1.date }
        let amount = records.reduce(0.0) { $0 + max(0, $1.value) }
        return VStack(alignment: .leading, spacing: 4) {
            if isToday {
                Text("Today").font(.headline)
            } else {
                Text(entry.day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.headline)
            }
            Text(status(for: entry, amount: amount))
                .font(.subheadline)
                .foregroundStyle(Color.kadoForegroundSecondary)
            if amount > 0 {
                switch review.habit.type {
                case .counter(let target):
                    Text("\(amount.formatted()) of \(target.formatted())")
                        .font(.subheadline)
                case .timer(let targetSeconds):
                    Text("\(timerDuration(amount)) of \(timerDuration(targetSeconds))")
                        .font(.subheadline)
                case .binary, .negative:
                    EmptyView()
                }
            }
            ForEach(records) { completion in
                if let note = completion.note, !note.isEmpty {
                    Text(note).font(.subheadline)
                }
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private func status(for entry: WeeklyReview.DayEntry, amount: Double) -> LocalizedStringKey {
        let isNegative = review.habit.type == .negative
        switch entry.status {
        case .met: return isNegative ? "No slip recorded" : "Target met"
        case .partial: return "Partially met"
        case .missed: return isNegative ? "Slip recorded" : "Missed"
        case .open: return "In progress"
        case .notLogged: return entry.completions.contains { $0.note?.isEmpty == false } ? "Note only" : "No entry"
        case .offSchedule:
            if amount == 0 { return "Off-schedule note" }
            return isNegative ? "Off-schedule slip" : "Off-schedule activity"
        case .outsideTracking: return "Outside tracking dates"
        }
    }

    private func timerDuration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: seconds) ?? seconds.formatted()
    }
}

private struct WeeklyTrackerReviewContent<Content: View>: View {
    let tracker: TimeSinceTracker
    let week: DateInterval
    let dayBoundary: DayBoundary
    @ViewBuilder let content: (WeeklyReview.TrackerReview) -> Content
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if scenePhase == .active {
            TimelineView(.everyMinute) { _ in
                content(summary)
            }
        } else {
            content(summary)
        }
    }

    private var summary: WeeklyReview.TrackerReview {
        WeeklyReview.TrackerReview(tracker: tracker, week: week, now: .now, dayBoundary: dayBoundary)
    }
}

private struct WeeklyTrackerReviewDetail: View {
    let review: WeeklyReview.TrackerReview
    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section("Elapsed time") {
                if review.status.isScheduled {
                    LabeledContent("Scheduled start") {
                        Text(review.tracker.startedAt, format: .dateTime.month().day().hour().minute())
                    }
                } else {
                    LabeledContent("Current", value: weeklyDuration(review.status.duration, locale: locale))
                }
                if let best = review.previousBest, let end = review.previousBestEnd {
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent("Previous best", value: weeklyDuration(best, locale: locale))
                        Text("Ended \(end.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote)
                            .foregroundStyle(Color.kadoForegroundSecondary)
                    }
                } else {
                    Text("No previous best yet")
                        .foregroundStyle(Color.kadoForegroundSecondary)
                }
            }
            .listRowBackground(Color.kadoBackgroundSecondary)

            Section("Resets this week") {
                if review.resetsThisWeek.isEmpty {
                    Text("No resets recorded this week.")
                        .foregroundStyle(Color.kadoForegroundSecondary)
                }
                ForEach(review.resetsThisWeek.reversed()) { reset in
                    Text(reset.date, format: .dateTime.weekday(.wide).month(.abbreviated).day().hour().minute())
                }
            }
            .listRowBackground(Color.kadoBackgroundSecondary)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.kadoBackground.ignoresSafeArea())
        .navigationTitle(review.tracker.name)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("weeklyReview.trackerDetail")
    }
}

private func weeklyDuration(_ elapsed: ElapsedDuration, locale: Locale) -> String {
    guard elapsed.totalSeconds >= 60 else { return String(localized: "Less than a minute") }
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    calendar.timeZone = .gmt
    let formatter = DateComponentsFormatter()
    formatter.calendar = calendar
    formatter.allowedUnits = [.day, .hour, .minute]
    formatter.unitsStyle = .abbreviated
    return formatter.string(from: TimeInterval(elapsed.totalSeconds)) ?? String(elapsed.totalSeconds)
}
