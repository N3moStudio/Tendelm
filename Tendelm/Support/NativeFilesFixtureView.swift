#if DEBUG
import SwiftUI
import TendelmCore
import UIKit

/// Exports disposable test fixtures through Files without changing the app's import path.
struct NativeFilesFixtureView: View {
    private struct Export: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @State private var export: Export?
    @State private var stagingDirectory: URL?
    @State private var savedFilename: String?
    @State private var stagingError: String?

    var body: some View {
        VStack(spacing: 24) {
            Button("Export backup fixture") { stage("backup", data: backup) }
                .accessibilityIdentifier("nativeFiles.export.backup")
            Button("Export malformed fixture") {
                stage("malformed") { Data("{\"formatVersion\":".utf8) }
            }
            .accessibilityIdentifier("nativeFiles.export.malformed")
            Button("Export history fixture") {
                stage("history") {
                    Data("habit,date,status,note\nFiles history,2025-01-01,completed,From Files".utf8)
                }
            }
            .accessibilityIdentifier("nativeFiles.export.history")
            Button("Export oversized history fixture") {
                stage("oversized") { Data(repeating: 65, count: ExternalHabitCSV.maximumBytes + 1) }
            }
            .accessibilityIdentifier("nativeFiles.export.oversized")
            if let savedFilename {
                Text(savedFilename).accessibilityIdentifier("nativeFiles.exported")
            }
            if let stagingError {
                Text(stagingError)
            }
        }
        .sheet(item: $export, onDismiss: removeStagingDirectory) { item in
            FixtureExportPicker(url: item.url) { savedURL in
                savedFilename = savedURL?.lastPathComponent
                export = nil
            }
            .ignoresSafeArea()
        }
    }

    private func stage(_ name: String, data: () throws -> Data) {
        let suffix = String(UUID().uuidString.prefix(8))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeFiles-\(UUID())", isDirectory: true)
        let url = directory.appendingPathComponent("QA-\(name)-\(suffix)")
        savedFilename = nil
        stagingError = nil
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try data().write(to: url, options: .atomic)
            stagingDirectory = directory
            export = Export(url: url)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            stagingError = error.localizedDescription
        }
    }

    private func backup() throws -> Data {
        let date = Date(timeIntervalSince1970: 1_735_689_600)
        let tracker = TimeSinceTracker(name: "Files backup tracker", startedAt: date)
        let document = BackupDocument(exportedAt: date, appVersion: "1.0.0", habits: [], timeSinceTrackers: [tracker])
        return try DefaultBackupExporter().encode(document)
    }

    private func removeStagingDirectory() {
        if let stagingDirectory {
            try? FileManager.default.removeItem(at: stagingDirectory)
        }
        stagingDirectory = nil
    }
}

private struct FixtureExportPicker: UIViewControllerRepresentable {
    let url: URL
    let onFinish: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onFinish: (URL?) -> Void

        init(onFinish: @escaping (URL?) -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onFinish(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish(nil)
        }
    }
}
#endif
