#if DEBUG && targetEnvironment(simulator)
import Foundation
import TendelmCore

/// Writes fixtures to the Debug simulator app's Files-visible Documents folder.
enum NativeFilesFixtures {
    @MainActor
    static func stageIfRequested() {
        guard UITestSupport.isRunningUITests,
              let folder = ProcessInfo.processInfo.environment["TENDELM_UI_TEST_FILES_FOLDER"],
              folder.hasPrefix("QA-Files-"),
              !folder.contains("/") else { return }

        let suffix = folder.suffix(8)
        do {
            let documents = try FileManager.default.url(
                for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            let fixtures = documents.appendingPathComponent(folder, isDirectory: true)
            try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: false)
            try backup().write(to: fixtures.appendingPathComponent("QA-backup-\(suffix)"), options: .atomic)
            try Data("{\"formatVersion\":".utf8)
                .write(to: fixtures.appendingPathComponent("QA-malformed-\(suffix)"), options: .atomic)
            try Data("habit,date,status,note\nFiles history,2025-01-01,completed,From Files".utf8)
                .write(to: fixtures.appendingPathComponent("QA-history-\(suffix)"), options: .atomic)
            try Data(repeating: 65, count: ExternalHabitCSV.maximumBytes + 1)
                .write(to: fixtures.appendingPathComponent("QA-oversized-\(suffix)"), options: .atomic)
        } catch {
            assertionFailure("Couldn't stage native Files fixtures: \(error)")
        }
    }

    @MainActor
    private static func backup() throws -> Data {
        let date = Date(timeIntervalSince1970: 1_735_689_600)
        let tracker = TimeSinceTracker(name: "Files backup tracker", startedAt: date)
        let document = BackupDocument(exportedAt: date, appVersion: "1.0.0", habits: [], timeSinceTrackers: [tracker])
        return try DefaultBackupExporter().encode(document)
    }
}
#endif
