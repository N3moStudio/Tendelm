import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct NativeFilesPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let registered = ["json", "csv", "txt"].flatMap {
            UTType.types(tag: $0, tagClass: .filenameExtension, conformingTo: nil)
        }
        var seen = Set<String>()
        let types = (registered + [.json, .commaSeparatedText, .plainText, .data, .item])
            .filter { seen.insert($0.identifier).inserted }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var parent: NativeFilesPicker
        init(parent: NativeFilesPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { parent.onPick(url) } else { parent.onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { parent.onCancel() }
    }
}

enum ImportFileReader {
    nonisolated static let backupMaximumBytes = 32 * 1_024 * 1_024

    @concurrent
    nonisolated static func read(_ url: URL, maximumBytes: Int) async throws -> Data {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        precondition(maximumBytes > 0 && maximumBytes < Int.max)
        try Task.checkCancellation()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator()
        return try await withTaskCancellationHandler {
            var coordinationError: NSError?
            var result: Result<Data, Error>?
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
                result = Result {
                    try Task.checkCancellation()
                    let info = try readableURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard info.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
                    if let size = info.fileSize, size > maximumBytes { throw CocoaError(.fileReadTooLarge) }
                    let file = try FileHandle(forReadingFrom: readableURL)
                    defer { try? file.close() }
                    var data = Data()
                    while true {
                        try Task.checkCancellation()
                        let remaining = maximumBytes - data.count
                        guard let chunk = try file.read(upToCount: min(64 * 1024, remaining + 1)),
                              !chunk.isEmpty else { break }
                        guard chunk.count <= remaining else { throw CocoaError(.fileReadTooLarge) }
                        data.append(chunk)
                    }
                    return data
                }
            }
            try Task.checkCancellation()
            if let coordinationError { throw coordinationError }
            guard let result else { throw CocoaError(.fileReadUnknown) }
            return try result.get()
        } onCancel: { coordinator.cancel() }
    }
}
