import Foundation
import TendelmCore

enum ExternalImportFileReader {
    @concurrent
    nonisolated static func read(_ url: URL) async throws -> Data {
        do {
            return try await ImportFileReader.read(url, maximumBytes: ExternalHabitCSV.maximumBytes)
        } catch let error as CocoaError where error.code == .fileReadTooLarge {
            throw ExternalImportError.invalidFile("Choose a history file up to 8 MB.")
        }
    }

    @concurrent
    nonisolated static func parse(_ data: Data, dateOrder: ImportDateOrder, calendar: Calendar) async throws -> ExternalHabitImport {
        try Task.checkCancellation()
        let value = try ExternalHabitText.parse(data, calendar: calendar, dateOrder: dateOrder)
        try Task.checkCancellation()
        return value
    }
}
