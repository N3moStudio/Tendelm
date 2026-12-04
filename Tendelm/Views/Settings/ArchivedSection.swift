import SwiftData
import SwiftUI
import TendelmCore

/// Settings entry point for the Archived habits list. Always present,
/// even with nothing archived: the user who wrote in about issue #99
/// could not tell whether an archive *existed*, and a row that only
/// appears once something is in it would not have told them either.
/// The badge carries the count, so the answer is there without a push.
struct ArchivedSection: View {
    @Query(filter: #Predicate<HabitRecord> { $0.archivedAt != nil })
    private var archivedHabits: [HabitRecord]

    var body: some View {
        Section {
            NavigationLink(value: ArchivedHabitsRoute.list) {
                Label("Archived habits", systemImage: "archivebox")
                    .badge(archivedHabits.count)
            }
            .accessibilityIdentifier(AccessibilityID.Settings.archivedRow)
            .listRowBackground(Color.kadoBackgroundSecondary)
        } header: {
            Text("Habits")
                .foregroundStyle(Color.kadoForegroundSecondary)
        }
    }
}

private struct ArchivedSectionPreview: View {
    var body: some View {
        NavigationStack {
            Form {
                ArchivedSection()
            }
            .navigationDestination(for: ArchivedHabitsRoute.self) { $0.destination }
        }
    }
}

#Preview("With archived habits") {
    ArchivedSectionPreview()
    .modelContainer(PreviewContainer.withArchivedHabits())
}

#Preview("None archived") {
    ArchivedSectionPreview()
    .modelContainer(PreviewContainer.shared)
}

#Preview("Dark") {
    ArchivedSectionPreview()
    .modelContainer(PreviewContainer.withArchivedHabits())
    .preferredColorScheme(.dark)
}
