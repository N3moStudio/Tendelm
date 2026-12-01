import Foundation

/// Failures raised while parsing CSV text.
///
/// Deliberately separate from `BackupError`: these primitives know
/// nothing about backups, and the coder layer maps them onto its own
/// error surface.
nonisolated public enum CSVParseError: Error, Equatable, Sendable {
    /// A quoted field was opened and never closed. The associated value
    /// is the 1-based line on which the quote *started*, which is what
    /// a user needs in order to find it — not the line where the file
    /// happened to run out.
    case unterminatedQuote(line: Int)
}

/// Parses RFC 4180 CSV text into rows of fields.
///
/// This is a Unicode scalar state machine rather than a
/// `split(separator:)` pass, because a quoted field may legitimately
/// contain the delimiter *and* line breaks. Tendelm completion notes are
/// free text, so multi-line fields are a real case here, not a
/// theoretical one.
///
/// Accepts `\n`, `\r\n`, and lone `\r` line endings. Entirely blank
/// lines are skipped.
nonisolated public enum CSVReader {
    public static func parse(_ text: String) throws -> [[String]] {
        var rows: [[String]] = []
        var fields: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var rowIsEmpty = true
        var line = 1
        var quoteStartLine = 1

        func endField() {
            fields.append(String(field))
            field = String.UnicodeScalarView()
        }

        func endRow() {
            guard !rowIsEmpty else {
                fields = []
                field = String.UnicodeScalarView()
                return
            }
            endField()
            rows.append(fields)
            fields = []
            rowIsEmpty = true
        }

        // CSV punctuation is ASCII syntax, even when the next scalar
        // would attach to it as part of a Swift Character.
        let scalars = text.unicodeScalars
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            let next = scalars.index(after: index)

            switch scalar {
            case "\r", "\n":
                let isCRLF = scalar == "\r" && next < scalars.endIndex && scalars[next] == "\n"
                line += 1
                if inQuotes {
                    field.append(scalar)
                    if isCRLF { field.append("\n") }
                } else {
                    endRow()
                }
                index = isCRLF ? scalars.index(after: next) : next
                continue
            case "\"" where inQuotes && next < scalars.endIndex && scalars[next] == "\"":
                field.append("\"")
                index = scalars.index(after: next)
                continue
            case "\"":
                inQuotes.toggle()
                if inQuotes {
                    rowIsEmpty = false
                    quoteStartLine = line
                }
            case CSVWriter.delimiterScalar where !inQuotes:
                rowIsEmpty = false
                endField()
            default:
                rowIsEmpty = false
                field.append(scalar)
            }

            index = next
        }

        if inQuotes {
            throw CSVParseError.unterminatedQuote(line: quoteStartLine)
        }

        // A final row not terminated by a newline still counts.
        endRow()

        return rows
    }
}
