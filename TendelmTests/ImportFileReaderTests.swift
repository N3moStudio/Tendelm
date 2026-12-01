import Foundation
import Testing
@testable import Tendelm

@Suite("Coordinated import file reading")
struct ImportFileReaderTests {
    @Test("An extensionless file can be read up to the exact byte limit")
    func exactLimit() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = Data(repeating: 65, count: 64 * 1_024 + 1)
        try data.write(to: url)

        let read = try await ImportFileReader.read(url, maximumBytes: data.count)

        #expect(read == data)
    }

    @Test("A file one byte larger than the limit is rejected")
    func overLimit() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = Data(repeating: 65, count: 1_025)
        try data.write(to: url)

        do {
            _ = try await ImportFileReader.read(url, maximumBytes: data.count - 1)
            Issue.record("The reader accepted a file above its byte limit")
        } catch {
            #expect((error as? CocoaError)?.code == .fileReadTooLarge)
        }
    }

    @Test("A directory cannot be imported")
    func directory() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: url) }

        await #expect(throws: (any Error).self) {
            try await ImportFileReader.read(url, maximumBytes: 1_024)
        }
    }
}
