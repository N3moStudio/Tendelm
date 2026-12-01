import Foundation
import Testing
@testable import Tendelm

@MainActor
struct NativeFilesSelectionTests {
    private let fixture = URL(fileURLWithPath: "/tmp/extensionless-backup")

    @Test("A selected file can arrive before the sheet dismisses")
    func selectionBeforeDismissal() {
        var selection = NativeFilesSelection()
        let id = selection.begin()
        let picked = selection.select(fixture, request: id)
        #expect(picked)
        let early = selection.takeSelection()
        #expect(early == nil)

        selection.didDismiss()
        let completed = selection.takeSelection()
        #expect(completed == fixture)
        let duplicate = selection.takeSelection()
        #expect(duplicate == nil)
    }

    @Test("A selected file can arrive after the sheet dismisses")
    func selectionAfterDismissal() {
        var selection = NativeFilesSelection()
        let id = selection.begin()
        selection.didDismiss()
        let picked = selection.select(fixture, request: id)
        #expect(picked)
        let completed = selection.takeSelection()
        #expect(completed == fixture)
    }

    @Test("Cancelled or superseded requests cannot deliver files")
    func staleSelection() {
        var selection = NativeFilesSelection()
        let cancelled = selection.begin()
        let didCancel = selection.cancel(request: cancelled)
        #expect(didCancel)
        let selectedAfterCancel = selection.select(fixture, request: cancelled)
        #expect(!selectedAfterCancel)
        let old = selection.begin()
        let current = selection.begin()
        let selectedOld = selection.select(fixture, request: old)
        #expect(!selectedOld)
        let selectedCurrent = selection.select(fixture, request: current)
        #expect(selectedCurrent)
    }
}
