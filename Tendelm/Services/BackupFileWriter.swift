import Foundation
import TendelmCore

/// Encoding and temporary-file IO happen away from the main actor.
enum BackupFileWriter {
    @concurrent
    nonisolated static func write(_ document: BackupDocument, format: BackupFormat, filename: String) async throws -> URL {
        try Task.checkCancellation()
        let data: Data
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            data = try encoder.encode(document)
        case .csv:
            data = CSVBackupCoder().encode(document)
        }
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            try Task.checkCancellation()
            return url
        } catch {
            removeTemporaryBackup(at: url)
            throw error
        }
    }

    /// Removes the private directory created by `write` for this export.
    nonisolated static func removeTemporaryBackup(at url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
