# Tendelm CSV import benchmark

Run from a Tendelm checkout on macOS 15 or later with Xcode 26, Rust 1.82 or newer, and Python 3.9 or newer. Use the same selected Xcode and CPU architecture for both builds. The v1.0.14 tag is the baseline. When the harness lives in a separate directory, use --repo to point it at the checkout.

    python3 Scripts/csv-benchmark/run.py --repo /path/to/Tendelm --iterations 9
    python3 Scripts/csv-benchmark/run.py --repo /path/to/Tendelm --iterations 3 --fixture streaks-typical

The parse phase starts from a decoded Swift string and ends with a complete Swift array of rows and fields. The Rust time includes borrowing Swift's UTF-8 bytes, scanning in Rust, crossing the C ABI, materializing each Swift string, and freeing the Rust buffers. The preview phase starts from in-memory file bytes and runs the production CSV entry points, date/status validation, SHA-256 identities, grouping and the real SwiftData preview summary. The seeded SwiftData context holds one fifth of the days for half of the fixture's habits. Setup runs outside the timings. The harness works with temporary copies of production sources and does not change the checkout.

Fixtures model Streaks, Habitify, and simple CSV exports with status and optional quantity columns, empty fields, multilingual names and notes, mixed quoted punctuation, multiline notes, LF/CRLF/CR, and a UTF-8 BOM. They include a 50,000-row export and a note-heavy export. Before timing, the harness compares the parsers on deterministic generated inputs, requires byte-exact fixture rows, and checks that the preview documents and summaries agree. Each phase warms both paths once, alternates their timing order, and reports median milliseconds plus individual observations.

The measured scope is the external-history raw CSV path on macOS, with a warm in-memory store. It excludes file-picker and file-read time, UI rendering, the Tendelm-native backup decoder, pasted JSON, and committing the import. The numbers provide an estimate for this workload. iPhone profiling would be needed to measure device latency and memory before replacing the shipping parser.
