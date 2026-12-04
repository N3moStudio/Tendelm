import SwiftUI
import TendelmCore

/// A single row in the Today list. Three regions:
/// - **Leading**: 38pt circular badge - fills with the habit color when
///   the day's target is met; otherwise a tinted disc inside an
///   outlined ring, with a trim arc representing today's progress
///   (counter/timer only).
/// - **Center**: habit name on top; below, a "?? streak � score%"
///   caption that surfaces the per-row metrics that previously only
///   lived on Detail.
/// - **Trailing**: type-aware control. Binary, counter, and timer
///   share a 28pt-circle icon vocabulary (checkmark, `-` / `+`,
///   `+5m`). Counter and timer also carry the day's count
///   (`- 3 +`, `12m +5m`): the ring says how far toward the target,
///   the count says how many - and past the target, where the ring
///   is already full, it is the one thing a tap still moves.
///   Negative is the deliberate exception - it keeps a text
///   "Slipped" pill so a slip never reads as a "done" achievement
///   at a glance. In every case the *filled* variant is the
///   recorded state and the tinted / outlined variant is the
///   ready-to-record state.
///
/// Every habit-coloured surface here is one of `HabitColor`'s
/// derivations - `color`, `tint(_:)`, `onTint`, `onFill` - never the
/// hue at an opacity, so the row matches the handoff's tint table and
/// mixes in Oklab rather than sRGB.
struct HabitRowView: View {
    @Environment(\.habitTheme) private var habitTheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let habit: Habit
    let state: HabitRowState
    let streak: Int
    let scorePercent: Int
    var showsHistoryCalendar = false
    var timerSession: HabitTimerSession? = nil
    /// Binary / negative: fires the toggle. `nil` for counter / timer.
    let onToggle: (() -> Void)?
    /// Counter: increment / decrement today's value by 1. `nil` for
    /// other types.
    var onCounterIncrement: (() -> Void)? = nil
    var onCounterDecrement: (() -> Void)? = nil
    /// Timer: add five minutes to today's session. `nil` for other types.
    var onTimerAddFiveMinutes: (() -> Void)? = nil
    /// Accessible row actions. The card owns its single Delete context menu.
    var onLogSpecificValue: (() -> Void)? = nil
    var onOpenDetail: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onArchive: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isComplete: Bool { state.status == .complete }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            leadingBadge
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.kadoForeground)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if habit.type == .negative {
                    Text(isComplete ? "Slip recorded today" : "No slip recorded today")
                        .font(.caption).foregroundStyle(Color.kadoForegroundSecondary)
                } else {
                    metricsLine
                    if let timerStatus {
                        Text(timerStatus)
                            .font(.caption)
                            .foregroundStyle(Color.kadoForegroundSecondary)
                    }
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            trailingControl
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        // Safe here precisely because `.combine` has already collapsed
        // the subtree: the row is one element, so this lands on a leaf
        // rather than stamping over anything. Keyed by id because the
        // name is both localized and user-editable.
        .accessibilityIdentifier(AccessibilityID.Today.row(habit.id))
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint(historyCalendarHint)
        .accessibilityValue(accessibilityValueText)
        .accessibilityActions { rowAccessibilityActions }
    }

    private var historyCalendarHint: Text {
        guard showsHistoryCalendar else { return Text(verbatim: "") }
        return habit.type == .negative
            ? Text("Darker calendar squares mean a slip was recorded.")
            : Text("Darker calendar squares mean more activity was recorded.")
    }

    /// VoiceOver picks these up via the Actions rotor. The row's
    /// default activate stays "navigate to detail" (the
    /// `NavigationLink` parent supplies it); these expose the pill /
    /// stepper / chip actions that `.combine` would otherwise hide.
    @ViewBuilder
    private var rowAccessibilityActions: some View {
        if let onToggle {
            Button(
                habit.type == .negative
                    ? (isComplete ? "Remove slip" : "Log a slip")
                    : (isComplete ? String(localized: "Mark as not done") : String(localized: "Mark as done")),
                action: onToggle
            )
        }
        if let onCounterIncrement {
            Button(String(localized: "Increment"), action: onCounterIncrement)
        }
        if let onCounterDecrement, canDecrement {
            Button(String(localized: "Decrement"), action: onCounterDecrement)
        }
        if let onTimerAddFiveMinutes {
            Button(String(localized: "Add 5 minutes"), action: onTimerAddFiveMinutes)
        }
        if let onLogSpecificValue {
            Button(String(localized: "Log specific value."), action: onLogSpecificValue)
        }
        if let onEdit {
            Button(String(localized: "Edit"), action: onEdit)
        }
        if let onArchive {
            Button(String(localized: "Archive"), action: onArchive)
        }
        if let onDelete { Button("Delete", role: .destructive, action: onDelete) }
    }

    // MARK: - Leading badge

    private var leadingBadge: some View {
        ZStack {
            if isComplete {
                Circle().fill(habit.color.color(in: habitTheme))
            } else {
                Circle().fill(habit.color.tint(.mark, in: habitTheme))
                Circle()
                    .strokeBorder(habit.color.tint(.outline, in: habitTheme), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: state.progress)
                    .stroke(
                        habit.color.color(in: habitTheme),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: habit.icon)
                .font(.callout.weight(.semibold))
                .foregroundStyle(isComplete ? habit.color.onFill(in: habitTheme) : habit.color.onTint(in: habitTheme))
        }
        .animation(reduceMotion ? nil : TendelmMotion.base, value: state.progress)
        .animation(reduceMotion ? nil : TendelmMotion.base, value: isComplete)
    }

    // MARK: - Metrics line

    private var metricsLine: some View {
        MetricsChip(streak: streak, scorePercent: scorePercent)
    }

    // MARK: - Trailing control

    @ViewBuilder
    private var trailingControl: some View {
        switch habit.type {
        case .binary:
            binaryCheckButton
        case .negative:
            negativePill
        case .counter:
            counterStepper
        case .timer:
            timerAddFiveChip
        }
    }

    // MARK: - Timer chip

    /// Trailing `12m +5m`: today's minutes, then the quick-log chip.
    /// Tap adds five minutes to today's session - the fast-path
    /// power-user action. Collapses to the chip alone when the row
    /// can't host both - Dynamic Type AX sizes - since a chip that
    /// wraps to `+5 / m` is worse than a count VoiceOver still reads.
    /// The leading ring communicates progress toward the target; the
    /// full session editor (existing `TimerLogSheet`) is reachable
    /// from the row's context menu via "Log specific value.".
    @ViewBuilder
    private var timerAddFiveChip: some View {
        if let onTimerAddFiveMinutes {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    countLabel(timerCountText)
                    timerChip(action: onTimerAddFiveMinutes)
                }
                timerChip(action: onTimerAddFiveMinutes)
            }
        }
    }

    private func timerChip(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("+5m")
                .font(.callout.weight(.semibold).monospacedDigit())
                .padding(.vertical, 4)
                .padding(.horizontal, 10)
                .background(
                    Capsule().fill(habit.color.tint(.timerPill, in: habitTheme))
                )
                .foregroundStyle(habit.color.onTint(in: habitTheme))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(String(localized: "Add 5 minutes"))
    }

    @ViewBuilder
    private var binaryCheckButton: some View {
        if let onToggle {
            Button(action: onToggle) {
                checkCircle(icon: "checkmark", filled: isComplete)
            }
            .buttonStyle(.borderless)
            .sensoryFeedback(.success, trigger: state.status)
            .accessibilityLabel(
                isComplete
                    ? String(localized: "Mark as not done")
                    : String(localized: "Mark as done")
            )
        }
    }

    @ViewBuilder
    private var negativePill: some View {
        if let onToggle {
            Button(action: onToggle) {
                Text(isComplete ? "Slip recorded" : "Log a slip")
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .foregroundStyle(habit.color.onTint(in: habitTheme))
                    .background(isComplete ? habit.color.tint(.mark, in: habitTheme) : Color.clear, in: Capsule())
                    .overlay(Capsule().strokeBorder(habit.color.tint(.outline, in: habitTheme)))
            }
            .buttonStyle(.borderless)
            .sensoryFeedback(.selection, trigger: state.status)
            .accessibilityLabel(isComplete ? "Slip recorded. Remove slip" : "Log a slip")
        }
    }

    /// Shared 28pt-circle treatment for the binary trailing button.
    /// Tinted-fill background when the day isn't recorded yet; the
    /// full base with a page-coloured icon when it is. Matches the
    /// counter `+` button styling exactly so the row's trailing
    /// region reads as one cohesive icon strip.
    private func checkCircle(icon: String, filled: Bool) -> some View {
        Image(systemName: icon)
            .font(.callout.weight(.semibold))
            .frame(width: 28, height: 28)
            .background(Circle().fill(filled ? habit.color.color(in: habitTheme) : habit.color.tint(.counterPill, in: habitTheme)))
            .foregroundStyle(filled ? habit.color.onFill(in: habitTheme) : habit.color.onTint(in: habitTheme))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    // MARK: - Counter stepper

    /// Inline `- value +` stepper. Collapses to `value +` (no minus)
    /// when the row width can't host both buttons - the usual case at
    /// Dynamic Type XXL+ where the labels grow large; the count is the
    /// point, so it is the minus that gives way. Decrement is disabled
    /// at zero so "no completion" stays equivalent to "not started
    /// today" (matches CompletionLogger semantics).
    private var counterStepper: some View {
        ViewThatFits(in: .horizontal) {
            counterStepperFull
            counterStepperPlusOnly
        }
    }

    private var counterStepperFull: some View {
        HStack(spacing: 8) {
            counterMinusButton
            countLabel(counterCountText)
            counterPlusButton
        }
    }

    private var counterStepperPlusOnly: some View {
        HStack(spacing: 8) {
            countLabel(counterCountText)
            counterPlusButton
        }
    }

    private var counterMinusButton: some View {
        Button(action: { onCounterDecrement?() }) {
            Image(systemName: "minus")
                .font(.callout.weight(.semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.kadoPaper200))
                .foregroundStyle(canDecrement ? Color.kadoForeground : Color.kadoForegroundSecondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!canDecrement)
        .accessibilityLabel(String(localized: "Decrement"))
    }

    private var counterPlusButton: some View {
        Button(action: { onCounterIncrement?() }) {
            Image(systemName: "plus")
                .font(.callout.weight(.semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(habit.color.tint(.counterPill, in: habitTheme)))
                .foregroundStyle(habit.color.onTint(in: habitTheme))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(String(localized: "Increment"))
    }

    private var canDecrement: Bool {
        (state.valueToday ?? 0) > 0
    }

    // MARK: - Count label

    /// The day's recorded value, beside the stepper or chip. Plain
    /// foreground until the target is met, the habit colour after -
    /// the same rule as `CounterQuickLogView`'s big number. Digits
    /// roll on change so a tap past the target still visibly lands;
    /// Reduce Motion swaps the roll for a plain replace.
    private func countLabel(_ text: Text) -> some View {
        text
            .font(.callout.weight(.semibold).monospacedDigit())
            .foregroundStyle(isComplete ? habit.color.color(in: habitTheme) : Color.kadoForeground)
            // A count is one short token; it must never split into
            // `35 / m` across lines at large Dynamic Type.
            .fixedSize(horizontal: true, vertical: false)
            .contentTransition(.numericText(value: state.valueToday ?? 0))
            .animation(reduceMotion ? nil : TendelmMotion.fast, value: state.valueToday)
    }

    private var counterCountText: Text {
        Text(Int(state.valueToday ?? 0), format: .number)
    }

    private var timerCountText: Text {
        if todayRemainingSeconds == 0 { return Text("\(todayMinutes)m") }
        if todayMinutes == 0 { return Text("\(todayRemainingSeconds)s") }
        return Text("\(todayMinutes)m \(todayRemainingSeconds)s")
    }

    private var todaySeconds: Int {
        Int(exactly: (state.valueToday ?? 0).rounded(.towardZero)) ?? 0
    }

    private var todayMinutes: Int { todaySeconds / 60 }
    private var todayRemainingSeconds: Int { todaySeconds % 60 }

    private var timerStatus: String? {
        guard let timerSession else { return nil }
        return timerSession.end == nil ? String(localized: "Timer running") : String(localized: "Session ready to review")
    }

    // MARK: - Formatting helpers

    private func formatSeconds(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let minutes = total / 60
        let remaining = total % 60
        return String(format: "%d:%02d", minutes, remaining)
    }

    // MARK: - Accessibility

    private var accessibilityLabelText: String {
        switch habit.type {
        case .negative:
            return "\(habit.name), \(isComplete ? "Slip recorded" : "No slip recorded")"
        case .binary:
            let stateText = isComplete
                ? String(localized: "done")
                : String(localized: "not done")
            return String(localized: "\(habit.name), \(stateText)")
        case .counter(let target):
            return String(localized: "\(habit.name), counter, target \(Int(target))")
        case .timer(let targetSeconds):
            let label = String(localized: "\(habit.name), timer, target \(formatSeconds(targetSeconds))")
            if let timerStatus { return String(localized: "\(label), \(timerStatus)") }
            return label
        }
    }

    /// Value-only progress phrase for counter / timer rows. Empty for
    /// binary / negative (their state lives in `accessibilityLabel`).
    /// The row shows the value but not the target - the ring carries
    /// that - so VoiceOver gets both numbers here.
    private var accessibilityProgressText: String {
        switch habit.type {
        case .binary, .negative:
            return ""
        case .counter(let target):
            let v = Int(state.valueToday ?? 0)
            return String(localized: "\(v) of \(Int(target))")
        case .timer(let targetSeconds):
            let t = Int(targetSeconds / 60)
            if todayRemainingSeconds == 0 {
                return String(localized: "\(todayMinutes) of \(t) minutes")
            }
            if todayMinutes == 0 {
                return String(localized: "\(todayRemainingSeconds) seconds of \(t) minutes")
            }
            return String(localized: "\(todayMinutes) minutes \(todayRemainingSeconds) seconds of \(t) minutes")
        }
    }

    private var accessibilityValueText: String {
        let progress = accessibilityProgressText
        if progress.isEmpty {
            if streak > 0 {
                return String(localized: "Streak \(streak), score \(scorePercent) percent")
            }
            return String(localized: "Score \(scorePercent) percent")
        }
        if streak > 0 {
            return String(localized: "\(progress), streak \(streak), score \(scorePercent) percent")
        }
        return String(localized: "\(progress), score \(scorePercent) percent")
    }
}

// MARK: - Previews

private extension HabitRowView {
    static func previewState(for type: HabitType, value: Double? = nil) -> HabitRowState {
        switch type {
        case .binary, .negative:
            return value == nil
                ? HabitRowState(status: .none, progress: 0, valueToday: nil)
                : HabitRowState(status: .complete, progress: 1, valueToday: 1)
        case .counter(let target):
            guard let value else { return HabitRowState(status: .none, progress: 0, valueToday: nil) }
            let progress = min(value / target, 1)
            return HabitRowState(
                status: value >= target ? .complete : .partial,
                progress: progress,
                valueToday: value
            )
        case .timer(let targetSeconds):
            guard let value else { return HabitRowState(status: .none, progress: 0, valueToday: nil) }
            let progress = min(value / targetSeconds, 1)
            return HabitRowState(
                status: value >= targetSeconds ? .complete : .partial,
                progress: progress,
                valueToday: value
            )
        }
    }
}

#Preview("All types - not done") {
    let binary = Habit(name: "Morning meditation", frequency: .daily, type: .binary, createdAt: .now, color: .purple, icon: "figure.mind.and.body")
    let counter = Habit(name: "Drink water", frequency: .daily, type: .counter(target: 8), createdAt: .now, color: .blue, icon: "drop.fill")
    let timer = Habit(name: "Read", frequency: .daily, type: .timer(targetSeconds: 1800), createdAt: .now, color: .mint, icon: "book.fill")
    let negative = Habit(name: "No social media", frequency: .daily, type: .negative, createdAt: .now, color: .red, icon: "flame.fill")
    return List {
        HabitRowView(habit: binary, state: HabitRowView.previewState(for: binary.type), streak: 5, scorePercent: 72, onToggle: {})
        HabitRowView(habit: counter, state: HabitRowView.previewState(for: counter.type), streak: 0, scorePercent: 41, onToggle: nil)
        HabitRowView(habit: timer, state: HabitRowView.previewState(for: timer.type), streak: 12, scorePercent: 87, onToggle: nil)
        HabitRowView(habit: negative, state: HabitRowView.previewState(for: negative.type), streak: 3, scorePercent: 64, onToggle: {})
    }
}

#Preview("All types - complete") {
    let binary = Habit(name: "Morning meditation", frequency: .daily, type: .binary, createdAt: .now, color: .purple, icon: "figure.mind.and.body")
    let counter = Habit(name: "Drink water", frequency: .daily, type: .counter(target: 8), createdAt: .now, color: .blue, icon: "drop.fill")
    let timer = Habit(name: "Read", frequency: .daily, type: .timer(targetSeconds: 1800), createdAt: .now, color: .mint, icon: "book.fill")
    let negative = Habit(name: "No social media", frequency: .daily, type: .negative, createdAt: .now, color: .red, icon: "flame.fill")
    return List {
        HabitRowView(habit: binary, state: HabitRowView.previewState(for: binary.type, value: 1), streak: 6, scorePercent: 78, onToggle: {})
        HabitRowView(habit: counter, state: HabitRowView.previewState(for: counter.type, value: 8), streak: 4, scorePercent: 90, onToggle: nil)
        HabitRowView(habit: timer, state: HabitRowView.previewState(for: timer.type, value: 1800), streak: 14, scorePercent: 95, onToggle: nil)
        HabitRowView(habit: negative, state: HabitRowView.previewState(for: negative.type, value: 1), streak: 0, scorePercent: 30, onToggle: {})
    }
}

#Preview("Counter - partial / overshoot") {
    let counter = Habit(name: "Drink water", frequency: .daily, type: .counter(target: 8), createdAt: .now, color: .blue, icon: "drop.fill")
    let timer = Habit(name: "Read", frequency: .daily, type: .timer(targetSeconds: 1800), createdAt: .now, color: .mint, icon: "book.fill")
    return List {
        HabitRowView(habit: counter, state: HabitRowView.previewState(for: counter.type, value: 3), streak: 2, scorePercent: 55, onToggle: nil)
        HabitRowView(habit: counter, state: HabitRowView.previewState(for: counter.type, value: 12), streak: 7, scorePercent: 92, onToggle: nil)
        HabitRowView(habit: timer, state: HabitRowView.previewState(for: timer.type, value: 750), streak: 3, scorePercent: 60, onToggle: nil)
        HabitRowView(habit: timer, state: HabitRowView.previewState(for: timer.type, value: 2100), streak: 9, scorePercent: 88, onToggle: nil)
    }
}

// The timer row is here on purpose: at AX sizes its count and chip
// once wrapped to `35 / m` `+5 / m`, and this preview held no timer to
// show it. Keep every trailing control represented.
#Preview("Dynamic Type XXXL") {
    let binary = Habit(name: "Morning meditation", frequency: .daily, type: .binary, createdAt: .now)
    let counter = Habit(name: "Drink water", frequency: .daily, type: .counter(target: 8), createdAt: .now)
    let timer = Habit(name: "Read", frequency: .daily, type: .timer(targetSeconds: 1800), createdAt: .now)
    return List {
        HabitRowView(habit: binary, state: HabitRowView.previewState(for: binary.type, value: 1), streak: 6, scorePercent: 78, onToggle: {})
        HabitRowView(habit: counter, state: HabitRowView.previewState(for: counter.type, value: 3), streak: 2, scorePercent: 55, onToggle: nil)
        HabitRowView(habit: timer, state: HabitRowView.previewState(for: timer.type, value: 2100), streak: 9, scorePercent: 88, onToggle: nil)
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Dark") {
    let binary = Habit(name: "Morning meditation", frequency: .daily, type: .binary, createdAt: .now)
    let counter = Habit(name: "Drink water", frequency: .daily, type: .counter(target: 8), createdAt: .now)
    let timer = Habit(name: "Read", frequency: .daily, type: .timer(targetSeconds: 1800), createdAt: .now)
    let negative = Habit(name: "No social media", frequency: .daily, type: .negative, createdAt: .now)
    return List {
        HabitRowView(habit: binary, state: HabitRowView.previewState(for: binary.type, value: 1), streak: 6, scorePercent: 78, onToggle: {})
        HabitRowView(habit: counter, state: HabitRowView.previewState(for: counter.type, value: 3), streak: 2, scorePercent: 55, onToggle: nil)
        HabitRowView(habit: timer, state: HabitRowView.previewState(for: timer.type, value: 1800), streak: 14, scorePercent: 95, onToggle: nil)
        HabitRowView(habit: negative, state: HabitRowView.previewState(for: negative.type, value: 1), streak: 0, scorePercent: 30, onToggle: {})
    }
    .preferredColorScheme(.dark)
}
