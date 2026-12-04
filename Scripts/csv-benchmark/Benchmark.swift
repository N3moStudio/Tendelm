import Foundation
import SwiftData

private typealias RowParser = (String) throws -> [[String]]

private func collectRows(
    _ context: UnsafeMutableRawPointer?,
    _ byteBase: UnsafePointer<UInt8>?, _ byteCount: Int,
    _ fieldBase: UnsafePointer<Int>?, _ fieldCount: Int,
    _ rowBase: UnsafePointer<Int>?, _ rowCount: Int
) {
    let bytes = UnsafeBufferPointer(start: byteBase, count: byteCount)
    let fieldEnds = UnsafeBufferPointer(start: fieldBase, count: fieldCount)
    let rowEnds = UnsafeBufferPointer(start: rowBase, count: rowCount)
    var rows: [[String]] = []
    rows.reserveCapacity(rowCount)
    var fieldStart = 0
    var byteStart = 0
    for rowEnd in rowEnds {
        var row: [String] = []
        row.reserveCapacity(rowEnd - fieldStart)
        for fieldEnd in fieldEnds[fieldStart..<rowEnd] {
            let fieldBytes = UnsafeBufferPointer(rebasing: bytes[byteStart..<fieldEnd])
            row.append(String(decoding: fieldBytes, as: UTF8.self))
            byteStart = fieldEnd
        }
        rows.append(row)
        fieldStart = rowEnd
    }
    context!.assumingMemoryBound(to: [[String]].self).pointee = rows
}

private func parseRust(_ input: String) throws -> [[String]] {
    var input = input
    var rows: [[String]] = []
    let errorLine = withUnsafeMutablePointer(to: &rows) { result in
        input.withUTF8 { bytes in
            benchmark_rust_csv(bytes.baseAddress, bytes.count, UnsafeMutableRawPointer(result), collectRows)
        }
    }
    if errorLine != 0 { throw CSVParseError.unterminatedQuote(line: errorLine) }
    return rows
}

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}()
private let now = Date(timeIntervalSince1970: 1_893_456_000) // 2030-01-01 UTC

private struct Fixture {
    let name: String
    let source: ExternalHabitSource
    let habits: Int
    let days: Int
    let separator: String
    var hasBOM = false
    var longNotes = false
    var duplicates = false

    var rowCount: Int { habits * days }

    func makeData() -> Data {
        let start = calendar.date(from: DateComponents(year: 2021, month: 1, day: 1))!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = source == .streaks ? "yyyyMMdd" : "yyyy-MM-dd"
        let dates = (0..<days).map {
            formatter.string(from: calendar.date(byAdding: .day, value: $0, to: start)!)
        }
        let names = ["Read", "Marche, détente", "筋トレ 🏋🏽", "Café et lecture",
                     "Yoga «matin»", "Water", "Escribir", "Run \"easy\""]
        let notes = ["", "", "", "", "", "Before breakfast", "Cafe\u{0301}, déjà vu",
                     "First set\r\nSecond set 🤸🏽‍♀️", "Read \"The Trial\", chapter 3",
                     "Rentrée — 走った、30分", "Morning walk\nWeather turned cold"]
        let longNote = String(repeating: "Journal, café 🧘🏽 — 「朝」; notes from the \"early\" session. ", count: 7)
        let header: [String]
        switch source {
        case .streaks:
            header = ["task_id", "title", "entry_type", "entry_date", "quantity", "unit", "notes"]
        case .habitify:
            header = ["Habit ID", "Habit", "Date", "Status", "Total log", "Unit", "Notes"]
        case .simpleCSV:
            header = ["habit", "date", "status", "note", "habit_id"]
        }
        var data = Data(hasBOM ? [0xEF, 0xBB, 0xBF] : [])
        func append(_ row: [String]) {
            data.append(contentsOf: CSVWriter.write([row]).dropLast().utf8)
            data.append(contentsOf: separator.utf8)
        }
        append(header)
        for day in 0..<days {
            for habit in 0..<habits {
                let pattern = day * habits + habit
                let name = "\(names[habit % names.count]) \(habit + 1)"
                let id = "task-\(habit + 1)"
                let skipped = pattern % 11 == 0
                let failed = pattern % 7 == 0
                let note = (longNotes ? longNote : "") + notes[pattern % notes.count]
                let quantity = pattern % 5 == 0 ? String(5 + pattern % 50) : ""
                let unit = quantity.isEmpty ? "" : "min"
                let row: [String]
                switch source {
                case .streaks:
                    let status = skipped ? "skipped_manually" : failed ? "missed_manually" : "completed_manually"
                    row = [id, name, status, dates[day], quantity, unit, note]
                case .habitify:
                    let status = skipped ? "Skipped" : failed ? "Failed" : "Completed"
                    row = [id, name, dates[day], status, quantity, unit, note]
                case .simpleCSV:
                    let status = skipped ? "skipped" : failed ? "failed" : "completed"
                    row = [name, dates[day], status, note, habit % 6 == 0 ? "" : id]
                }
                append(row)
                if duplicates && pattern % 149 == 0 { append(row) }
            }
        }
        return data
    }
}

private let fixtures = [
    Fixture(name: "streaks-typical", source: .streaks, habits: 12, days: 120, separator: "\n"),
    Fixture(name: "habitify-multiyear", source: .habitify, habits: 28, days: 730, separator: "\r\n", hasBOM: true),
    Fixture(name: "simple-spreadsheet", source: .simpleCSV, habits: 20, days: 45, separator: "\r", duplicates: true),
    Fixture(name: "streaks-50k", source: .streaks, habits: 40, days: 1_250, separator: "\r\n"),
    Fixture(name: "habitify-long-notes", source: .habitify, habits: 16, days: 730, separator: "\r\n", longNotes: true),
]

private func matchesBytes(_ left: [[String]], _ right: [[String]]) -> Bool {
    left.count == right.count && zip(left, right).allSatisfy { a, b in
        a.count == b.count && zip(a, b).allSatisfy { first, second in
            first.utf8.elementsEqual(second.utf8)
        }
    }
}

private func parseOutcome(_ text: String, with parse: RowParser) -> Result<[[String]], CSVParseError> {
    do { return .success(try parse(text)) }
    catch let error as CSVParseError { return .failure(error) }
    catch { preconditionFailure("Unexpected parser error: \(error)") }
}

private func verifyParsers() throws {
    let golden: [(String, [[String]])] = [
        ("", []), ("\r\n\r\n", []), ("\"\"\r,,\n", [[""], ["", "", ""]]),
        ("a,\u{0301}e\u{0301}\r\nb,c", [["a", "\u{0301}e\u{0301}"], ["b", "c"]]),
        ("\"é, 日本語\", \"hi \"\"🏃🏽\"\"\"\r\n\"a\r\nb\nc\rd\",x",
         [["é, 日本語", " hi \"🏃🏽\""], ["a\r\nb\nc\rd", "x"]]),
        ("x\"y,z\"w,tail", [["xy,zw", "tail"]]),
    ]
    for (text, expected) in golden {
        let swiftRows = try CSVReader.parse(text)
        let rustRows = try parseRust(text)
        precondition(matchesBytes(swiftRows, expected) && matchesBytes(rustRows, expected),
                     "Golden mismatch for \(text.debugDescription)")
    }
    precondition(parseOutcome("a,b\r\nx,\"unfinished\r\nnote", with: parseRust)
                 == .failure(.unterminatedQuote(line: 2)))

    // Deterministic punctuation-heavy samples exercise permissive quoting and
    // exact error-line reporting with combinations unlikely in real exports.
    var seed: UInt64 = 0x7A1D_3E4F_9072_2C31
    let tokens = [",", "\"", "\r", "\n", "\r\n", "a", "é", "\u{0301}", "🧗🏽", "\0"]
    for _ in 0..<2_000 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        let length = Int(seed >> 32) % 50
        var text = ""
        for _ in 0..<length {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            text += tokens[Int(seed >> 32) % tokens.count]
        }
        let swift = parseOutcome(text, with: CSVReader.parse)
        let rust = parseOutcome(text, with: parseRust)
        switch (swift, rust) {
        case let (.success(a), .success(b)):
            precondition(matchesBytes(a, b), "CSV field mismatch for \(text.debugDescription)")
        case let (.failure(a), .failure(b)):
            precondition(a == b, "CSV error mismatch for \(text.debugDescription)")
        default:
            preconditionFailure("CSV success/error mismatch for \(text.debugDescription)")
        }
    }
}

private func checkImport(_ baseline: ExternalHabitImport, _ candidate: ExternalHabitImport) {
    precondition(baseline.source == candidate.source && baseline.habits == candidate.habits
        && baseline.skippedDays == candidate.skippedDays && baseline.quantityDays == candidate.quantityDays
        && baseline.usesNamesAsIdentity == candidate.usesNamesAsIdentity, "Import documents differ")
}

@MainActor private func makeStore(overlappingWith document: ExternalHabitImport) throws -> ModelContainer {
    let container = try ModelContainer(
        for: HabitRecord.self, CompletionRecord.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    let context = container.mainContext
    context.autosaveEnabled = false
    for (index, habit) in document.habits.prefix(max(1, document.habits.count / 2)).enumerated() {
        let record = HabitRecord(id: habit.id, name: habit.name, createdAt: habit.createdAt, sortOrder: index)
        context.insert(record)
        for completion in habit.completions.prefix(habit.completions.count / 5) {
            context.insert(CompletionRecord(id: completion.id, date: completion.date, value: completion.value,
                                            note: completion.note, habit: record))
        }
    }
    try context.save()
    return container
}

@MainActor @inline(never)
private func timed<Result>(_ operation: () throws -> Result) rethrows -> (Result, Double) {
    let clock = ContinuousClock()
    let start = clock.now
    let result = try operation()
    let elapsed = start.duration(to: clock.now).components
    return (result, Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
}

private func median(_ samples: [Double]) -> Double {
    let sorted = samples.sorted()
    let left = (sorted.count - 1) / 2
    return (sorted[left] + sorted[sorted.count / 2]) / 2
}

@MainActor
private func compare<Result>(
    fixture: String, phase: String, iterations: Int,
    baseline: () throws -> Result, candidate: () throws -> Result, verify: (Result) -> Void
) rethrows {
    verify(try baseline()) // Untimed warm-up.
    verify(try candidate())
    var swift: [Double] = []
    var rust: [Double] = []
    for index in 0..<iterations {
        let baselineFirst = index.isMultiple(of: 2)
        let first = try timed(baselineFirst ? baseline : candidate)
        verify(first.0)
        let second = try timed(baselineFirst ? candidate : baseline)
        verify(second.0)
        swift.append(baselineFirst ? first.1 : second.1)
        rust.append(baselineFirst ? second.1 : first.1)
    }
    let swiftMedian = median(swift)
    let rustMedian = median(rust)
    print([fixture, phase, String(iterations), String(format: "%.3f", swiftMedian),
           String(format: "%.3f", rustMedian), String(format: "%.2f", swiftMedian / rustMedian)]
        .joined(separator: ","))
    print("# samples \(fixture) \(phase) swift_ms=\(swift) rust_ms=\(rust)")
}

@main
private struct Benchmark {
    @MainActor static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let iterations = arguments.first.flatMap(Int.init) ?? 9
        precondition((1...100).contains(iterations), "Pass 1–100 iterations")
        let selection = fixtures.filter { arguments.count < 2 || $0.name == arguments[1] }
        precondition(!selection.isEmpty, "Unknown fixture")
        try verifyParsers()
        print("# parity: six byte-exact goldens and 2,000 deterministic generated cases")
        print("fixture,phase,iterations,swift_median_ms,rust_median_ms,swift_over_rust")

        for fixture in selection {
            let data = fixture.makeData()
            precondition(data.count <= ExternalHabitCSV.maximumBytes)
            var text = String(data: data, encoding: .utf8)!
            if text.first == "\u{FEFF}" { text.removeFirst() }
            let expectedRows = try CSVReader.parse(text)
            let rustRows = try parseRust(text)
            precondition(matchesBytes(expectedRows, rustRows), "Byte mismatch for \(fixture.name)")

            // This includes the production raw CSV/JSON dispatch and SwiftData
            // preview planner for both candidates. Setup is outside timings.
            let expected = try ExternalHabitText.parse(data, calendar: calendar, now: now)
            let rust = try ExternalHabitText.parse(data, calendar: calendar, now: now, parseRows: parseRust)
            checkImport(expected, rust)
            precondition(expected.source == fixture.source && expected.totalDays == fixture.rowCount)
            let store = try makeStore(overlappingWith: expected)
            let importer = ExternalHabitImporter()
            let context = store.mainContext
            let summary = try importer.summary(for: expected, in: context, calendar: calendar)
            precondition(summary.newDays + summary.existingDays == fixture.rowCount && summary.existingDays > 0)
            print("# \(fixture.name): \(data.count) bytes, \(expectedRows.count - 1) records, "
                + "\(expected.habits.count) habits, \(summary.existingDays) existing days")

            try compare(fixture: fixture.name, phase: "parse", iterations: iterations,
                        baseline: { try CSVReader.parse(text) }, candidate: { try parseRust(text) },
                        verify: { precondition($0.count == expectedRows.count) })
            try compare(fixture: fixture.name, phase: "preview", iterations: iterations, baseline: {
                let document = try ExternalHabitText.parse(data, calendar: calendar, now: now)
                return try importer.summary(for: document, in: context, calendar: calendar)
            }, candidate: {
                let document = try ExternalHabitText.parse(data, calendar: calendar, now: now, parseRows: parseRust)
                return try importer.summary(for: document, in: context, calendar: calendar)
            }, verify: { precondition($0 == summary) })
            precondition(!context.hasChanges, "Preview mutated the benchmark store")
        }
    }
}
